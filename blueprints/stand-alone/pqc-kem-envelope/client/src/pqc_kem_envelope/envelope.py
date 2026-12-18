# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""The sealed-object format of both profiles.

A sealed object is an 18-byte header, the AES-256-GCM ciphertext and the
16-byte tag:

  magic (4) | epoch (1) | flags (1) | nonce (12) | ciphertext | tag (16)

The magic names the profile: "PCV2" for cnsa2 and "PCV1" for xwing. Each
object key comes from HKDF over the epoch master key, with the profile's
hash (SHA-384 for cnsa2, SHA-256 for xwing), a fixed salt and an info string
that names the epoch and the object identity. The associated data binds the
magic, epoch, flags and object identity, so a sealed object copied to another
location, or relabelled as the other profile, does not open. See README.md
for the exact byte strings.
"""

from collections.abc import Mapping
import dataclasses
import os
import re

from cryptography import exceptions
from cryptography.hazmat.primitives.ciphers import aead
from cryptography.hazmat.primitives.kdf import hkdf

from pqc_kem_envelope import profiles
from pqc_kem_envelope.profiles import Profile

NONCE_SIZE = 12
TAG_SIZE = 16
HEADER_SIZE = profiles.MAGIC_SIZE + 1 + 1 + NONCE_SIZE
OVERHEAD = HEADER_SIZE + TAG_SIZE
KEY_SIZE = 32
MIN_EPOCH = 1
MAX_EPOCH = 255
# No flag is defined yet. Readers refuse any other value so that a future
# flag cannot be silently ignored.
FLAGS_NONE = 0
LABEL_PATTERN = re.compile(r"[\x20-\x7e]{1,128}", re.ASCII)


class EnvelopeError(Exception):
    """Base class for errors that this module raises."""


class FormatError(EnvelopeError):
    """The data is not a well-formed sealed object."""


class MissingEpochError(EnvelopeError):
    """The sealed object names an epoch whose master key is not loaded."""

    def __init__(self, epoch: int):
        """Records the missing epoch in the message and on the exception."""
        super().__init__(
            f"no master key loaded for epoch {epoch}; load the vault for "
            f"epoch {epoch} instead of retrying with another epoch"
        )
        self.epoch = epoch


class AuthenticationError(EnvelopeError):
    """Decryption failed: wrong key, wrong object identity or tampering."""


class ProfileMismatchError(EnvelopeError):
    """The sealed object and the epoch master key use different profiles."""


@dataclasses.dataclass(frozen=True)
class MasterKey:
    """An epoch master key and the profile it was derived under."""

    profile: Profile
    # repr=False keeps the key out of tracebacks and debug output.
    key: bytes = dataclasses.field(repr=False)

    def __post_init__(self):
        """Checks the key size so that a bad key fails when it is made."""
        _check_key(self.key)


@dataclasses.dataclass(frozen=True)
class Header:
    """The key-free fields of a sealed object."""

    profile: Profile
    epoch: int
    flags: int
    nonce: bytes
    plaintext_length: int


def _check_epoch(epoch: int) -> None:
    if not MIN_EPOCH <= epoch <= MAX_EPOCH:
        raise ValueError(
            f"epoch must be between {MIN_EPOCH} and {MAX_EPOCH}, got {epoch}"
        )


def _check_key(key: bytes) -> None:
    if len(key) != KEY_SIZE:
        raise ValueError(f"master key must be {KEY_SIZE} bytes")


def encode_object_id(object_id: str) -> bytes:
    """Returns the UTF-8 bytes of a non-empty object identity."""
    if not object_id:
        raise ValueError("object identity must not be empty")
    return object_id.encode("utf-8")


def check_label(label: str) -> None:
    """Checks that a derivation label is 1 to 128 printable ASCII characters.

    The label never contains 0x00, so it can end a field in the master key
    info string and the vault fingerprint without a length prefix.
    """
    if not LABEL_PATTERN.fullmatch(label):
        raise ValueError(
            "derivation label must be 1 to 128 printable ASCII characters"
        )


def master_info(
    profile: Profile, label: str, epoch: int, kms_key_version: str
) -> bytes:
    """Returns the HKDF info of an epoch master key.

    For cnsa2 it is label || 0x00 || epoch || kms_key_version || 0x00 ||
    "cnsa2" || 0x00 || "ML_KEM_1024". For xwing it is the original
    label || 0x00 || epoch || kms_key_version; the xwing salt, which no other
    profile uses, binds that profile and KEM_XWING. The label is printable
    ASCII and the key version is a Cloud KMS resource name, so neither
    contains 0x00 and the encoding is unambiguous.
    """
    check_label(label)
    _check_epoch(epoch)
    if (
        not kms_key_version
        or not kms_key_version.isascii()
        or "\x00" in kms_key_version
    ):
        raise ValueError("kms_key_version must be an ASCII resource name")
    info = (
        label.encode("ascii")
        + b"\x00"
        + bytes([epoch])
        + kms_key_version.encode("ascii")
    )
    if profile.binds_suite:
        info += b"\x00" + profile.suite_id()
    return info


def derive_master(
    profile: Profile,
    shared_secret: bytes,
    label: str,
    epoch: int,
    kms_key_version: str,
) -> MasterKey:
    """Derives an epoch master key from a KEM shared secret.

    The HKDF info binds the label, the epoch and the Cloud KMS key version,
    and for cnsa2 also the profile and algorithm, so a vault whose fields are
    edited yields another key.

    Args:
      profile: The profile that the vault records.
      shared_secret: The 32-byte shared secret of the epoch vault.
      label: The derivation label that the vault records.
      epoch: The epoch that the vault records.
      kms_key_version: The crypto key version that the vault records.
    """
    if len(shared_secret) != KEY_SIZE:
        raise ValueError(f"shared secret must be {KEY_SIZE} bytes")
    key = hkdf.HKDF(
        algorithm=profile.hkdf_hash(),
        length=KEY_SIZE,
        salt=profile.master_key_salt,
        info=master_info(profile, label, epoch, kms_key_version),
    ).derive(shared_secret)
    return MasterKey(profile, key)


def derive_object_key(master: MasterKey, epoch: int, object_id: str) -> bytes:
    """Derives the AES-256-GCM key of one object.

    The HKDF info is the profile's object key info || 0x00 || epoch ||
    object_id, with the profile's hash and object key salt.
    """
    _check_epoch(epoch)
    profile = master.profile
    info = profile.object_key_info + b"\x00" + bytes([epoch])
    return hkdf.HKDF(
        algorithm=profile.hkdf_hash(),
        length=KEY_SIZE,
        salt=profile.object_key_salt,
        info=info + encode_object_id(object_id),
    ).derive(master.key)


def associated_data(
    profile: Profile, epoch: int, flags: int, object_id: str
) -> bytes:
    """Returns magic || epoch || flags || object_id."""
    return profile.magic + bytes([epoch, flags]) + encode_object_id(object_id)


def seal(
    plaintext: bytes,
    master: MasterKey,
    epoch: int,
    object_id: str,
    *,
    nonce: bytes | None = None,
) -> bytes:
    """Seals plaintext for one object identity under an epoch master key.

    The master key's profile decides the magic and the derivations.

    Args:
      plaintext: The object content.
      master: The master key of the epoch.
      epoch: The epoch of the master key, 1 to 255.
      object_id: The full storage location of the sealed object, for example
        gs://my-bucket/path/to/object.
      nonce: Test hook that fixes the 12-byte nonce. Never set it in
        production: reusing a nonce under one object key breaks GCM.

    Returns:
      The sealed object, exactly OVERHEAD bytes longer than the plaintext.
    """
    _check_epoch(epoch)
    if nonce is None:
        nonce = os.urandom(NONCE_SIZE)
    elif len(nonce) != NONCE_SIZE:
        raise ValueError(f"nonce must be {NONCE_SIZE} bytes")
    profile = master.profile
    key = derive_object_key(master, epoch, object_id)
    sealed = aead.AESGCM(key).encrypt(
        nonce,
        plaintext,
        associated_data(profile, epoch, FLAGS_NONE, object_id),
    )
    return profile.magic + bytes([epoch, FLAGS_NONE]) + nonce + sealed


def is_sealed(blob: bytes) -> bool:
    """Reports, without a key, whether data looks like a sealed object."""
    return (
        len(blob) >= OVERHEAD
        and bytes(blob[: profiles.MAGIC_SIZE]) in profiles.BY_MAGIC
    )


def parse_header(blob: bytes) -> Header:
    """Parses and checks the header of a sealed object without a key.

    Raises:
      FormatError: The data is too short, has an unknown magic, or uses a
        reserved epoch or flags value.
    """
    if len(blob) < OVERHEAD:
        raise FormatError(
            f"sealed object is {len(blob)} bytes, shorter than the "
            f"{OVERHEAD}-byte minimum"
        )
    profile = profiles.BY_MAGIC.get(bytes(blob[: profiles.MAGIC_SIZE]))
    if profile is None:
        raise FormatError(
            "data does not start with a known magic: PCV2 (cnsa2) or "
            "PCV1 (xwing)"
        )
    epoch = blob[4]
    flags = blob[5]
    if epoch < MIN_EPOCH:
        raise FormatError(f"epoch {epoch} is reserved")
    if flags != FLAGS_NONE:
        raise FormatError(f"unsupported flags value 0x{flags:02x}")
    return Header(
        profile=profile,
        epoch=epoch,
        flags=flags,
        nonce=bytes(blob[6:HEADER_SIZE]),
        plaintext_length=len(blob) - OVERHEAD,
    )


def check_profile(header: Header, profile: Profile) -> None:
    """Checks that a sealed object uses the profile of its epoch's key.

    Raises:
      ProfileMismatchError: The object's magic names another profile.
    """
    if header.profile != profile:
        raise ProfileMismatchError(
            f"sealed object uses profile {header.profile.name} but the "
            f"master key of epoch {header.epoch} is {profile.name}; a "
            "sealed object never opens under another profile"
        )


# Named after seal(); callers use envelope.open(), and this module never
# needs the builtin open().
def open(
    blob: bytes,
    masters: Mapping[int, MasterKey],
    object_id: str,
) -> bytes:
    """Opens a sealed object with the master key of its own epoch.

    The reader takes the profile and epoch from the object, never from the
    writer's current epoch, and never falls back to another epoch or
    profile.

    Args:
      blob: The sealed object.
      masters: The loaded master keys, by epoch.
      object_id: The full storage location the object was read from.

    Returns:
      The plaintext.

    Raises:
      FormatError: The data is not a well-formed sealed object.
      MissingEpochError: No master key is loaded for the object's epoch.
      ProfileMismatchError: The object and the master key use different
        profiles.
      AuthenticationError: The tag does not verify.
    """
    header = parse_header(blob)
    master = masters.get(header.epoch)
    if master is None:
        raise MissingEpochError(header.epoch)
    check_profile(header, master.profile)
    key = derive_object_key(master, header.epoch, object_id)
    try:
        return aead.AESGCM(key).decrypt(
            header.nonce,
            bytes(blob[HEADER_SIZE:]),
            associated_data(
                header.profile, header.epoch, header.flags, object_id
            ),
        )
    except exceptions.InvalidTag:
        raise AuthenticationError(
            f"sealed object does not authenticate for {object_id!r} at epoch "
            f"{header.epoch}: wrong master key, wrong object identity, or "
            "modified data"
        ) from None
