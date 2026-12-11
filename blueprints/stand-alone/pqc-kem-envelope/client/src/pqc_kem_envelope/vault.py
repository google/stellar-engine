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

"""The per-epoch vault: one KEM ciphertext that protects a master key.

A vault holds the KEM ciphertext of a random shared secret (1568 bytes of
ML-KEM-1024 for cnsa2, 1120 bytes of X-Wing for xwing) plus the profile, the
Cloud KMS algorithm, the key version and the derivation label. Only Cloud KMS
can decapsulate it, but anyone who can write the vault location could put a
vault there that encapsulates a secret they know. Readers therefore pin each
epoch to an expected key version and vault fingerprint that they get out of
band, and check both before they call Cloud KMS. Before decapsulating they
also check that Cloud KMS reports the algorithm of the vault's profile for
the key version. The master key is HKDF of the shared secret, with SHA-384
for cnsa2 and SHA-256 for xwing, and exists only in memory.
"""

import base64
from collections.abc import Callable, Iterable, Mapping
import dataclasses
import hashlib
import hmac
import json
import re
from typing import Any

from pqc_kem_envelope import envelope
from pqc_kem_envelope import kms
from pqc_kem_envelope import mlkem1024
from pqc_kem_envelope import profiles
from pqc_kem_envelope import xwing
from pqc_kem_envelope.profiles import Profile

FORMAT = "pqc-kem-envelope-vault"
FORMAT_VERSION = 1
_FIELDS = frozenset(
    {
        "format",
        "format_version",
        "profile",
        "epoch",
        "algorithm",
        "kms_key_version",
        "derivation_label",
        "ciphertext",
    }
)
# A full crypto key version resource name. The project segment also accepts
# project numbers and legacy domain-scoped IDs such as example.com:my-project.
KEY_VERSION_PATTERN = re.compile(
    r"projects/[a-z0-9][a-z0-9.:-]{0,61}[a-z0-9]"
    r"/locations/[a-z0-9-]{1,63}"
    r"/keyRings/[A-Za-z0-9_-]{1,63}"
    r"/cryptoKeys/[A-Za-z0-9_-]{1,63}"
    r"/cryptoKeyVersions/[1-9][0-9]{0,18}",
    re.ASCII,
)
# SHA-256 (64 hex digits) for xwing, SHA-384 (96 hex digits) for cnsa2.
FINGERPRINT_PATTERN = re.compile(r"[0-9a-f]{64}(?:[0-9a-f]{32})?", re.ASCII)
_PIN_FIELDS = 3
# Takes a public key, returns (ciphertext, shared_secret).
Encapsulate = Callable[[bytes], tuple[bytes, bytes]]
_ENCAPSULATE: dict[str, Encapsulate] = {
    profiles.CNSA2.name: mlkem1024.encapsulate,
    profiles.XWING.name: xwing.encapsulate,
}


class VaultError(Exception):
    """The vault is malformed or does not match its Cloud KMS key."""


class VerificationError(VaultError):
    """Local encapsulation and Cloud KMS decapsulation disagree."""


class PinError(VaultError):
    """A vault does not match the key version and fingerprint it must have."""


def check_key_version(name: str) -> str:
    """Returns name if it is a full crypto key version resource name.

    Raises:
      VaultError: The name is not projects/P/locations/L/keyRings/R/
        cryptoKeys/K/cryptoKeyVersions/V.
    """
    if not isinstance(name, str) or not KEY_VERSION_PATTERN.fullmatch(name):
        raise VaultError(
            f"{name!r} is not a full Cloud KMS crypto key version name"
        )
    return name


@dataclasses.dataclass(frozen=True)
class Vault:
    """The stored, non-secret part of one epoch."""

    epoch: int
    kms_key_version: str
    ciphertext: bytes
    profile: Profile
    label: str

    def __post_init__(self):
        """Checks the fields so that a bad vault fails at load time."""
        if type(self.epoch) is not int or not (
            envelope.MIN_EPOCH <= self.epoch <= envelope.MAX_EPOCH
        ):
            raise VaultError(f"vault epoch {self.epoch!r} is out of range")
        if self.profile not in profiles.BY_NAME.values():
            raise VaultError(f"unsupported vault profile {self.profile!r}")
        size = self.profile.ciphertext_size
        if len(self.ciphertext) != size:
            raise VaultError(
                f"{self.profile.name} vault ciphertext must be {size} bytes"
            )
        check_key_version(self.kms_key_version)
        try:
            envelope.check_label(self.label)
        except ValueError as error:
            raise VaultError(f"vault {error}") from None

    @property
    def algorithm(self) -> str:
        """Returns the Cloud KMS algorithm of the vault's profile."""
        return self.profile.kms_algorithm

    def fingerprint(self) -> str:
        """Returns the fingerprint of the vault as lowercase hex.

        For cnsa2 it is SHA-384 (96 hex digits) of the cnsa2 domain || 0x00
        || "cnsa2" || 0x00 || "ML_KEM_1024" || 0x00 || epoch || key version
        || 0x00 || label || 0x00 || ciphertext. For xwing it is the original
        SHA-256 (64 hex digits) of the xwing domain || 0x00 || epoch || key
        version || 0x00 || label || 0x00 || ciphertext; the xwing domain,
        which no other profile uses, binds that profile and KEM_XWING.
        Neither the key version nor the label contains 0x00, and the
        ciphertext has a fixed size per profile.
        """
        digest = hashlib.new(self.profile.hash_name)
        suite = (
            [self.profile.suite_id(), b"\x00"]
            if self.profile.binds_suite
            else []
        )
        for part in (
            self.profile.fingerprint_domain,
            b"\x00",
            *suite,
            bytes([self.epoch]),
            self.kms_key_version.encode("ascii"),
            b"\x00",
            self.label.encode("ascii"),
            b"\x00",
            self.ciphertext,
        ):
            digest.update(part)
        return digest.hexdigest()

    def to_json(self) -> bytes:
        """Serializes the vault as UTF-8 JSON."""
        document = {
            "format": FORMAT,
            "format_version": FORMAT_VERSION,
            "profile": self.profile.name,
            "epoch": self.epoch,
            "algorithm": self.algorithm,
            "kms_key_version": self.kms_key_version,
            "derivation_label": self.label,
            "ciphertext": base64.b64encode(self.ciphertext).decode("ascii"),
        }
        return (json.dumps(document, indent=2) + "\n").encode("utf-8")

    @classmethod
    def from_json(cls, data: bytes) -> "Vault":
        """Parses a vault that to_json wrote, and nothing looser.

        The parser rejects duplicate and unknown fields, missing fields,
        numbers that are not plain integers, non-canonical base64, unknown
        profiles, and an algorithm that is not the profile's.
        """
        try:
            document = json.loads(
                data,
                object_pairs_hook=_unique_fields,
                parse_float=_reject_number,
                parse_constant=_reject_number,
            )
        except ValueError as error:
            raise VaultError(f"malformed vault: {error}") from None
        if not isinstance(document, dict):
            raise VaultError("malformed vault: not a JSON object")
        unknown = sorted(set(document) - _FIELDS)
        if unknown:
            raise VaultError(f"unknown vault fields {unknown}")
        missing = sorted(_FIELDS - set(document))
        if missing:
            raise VaultError(f"missing vault fields {missing}")
        if _string(document, "format") != FORMAT:
            raise VaultError("not a pqc-kem-envelope vault")
        version = _integer(document, "format_version")
        if version != FORMAT_VERSION:
            raise VaultError(f"unsupported vault version {version}")
        name = _string(document, "profile")
        profile = profiles.BY_NAME.get(name)
        if profile is None:
            raise VaultError(f"unsupported vault profile {name!r}")
        algorithm = _string(document, "algorithm")
        if algorithm != profile.kms_algorithm:
            raise VaultError(
                f"vault profile {profile.name} needs algorithm "
                f"{profile.kms_algorithm}, not {algorithm!r}"
            )
        encoded = _string(document, "ciphertext")
        try:
            ciphertext = base64.b64decode(encoded, validate=True)
        except ValueError:
            raise VaultError(
                "malformed vault: ciphertext is not base64"
            ) from None
        if base64.b64encode(ciphertext).decode("ascii") != encoded:
            raise VaultError("malformed vault: ciphertext is not canonical")
        return cls(
            epoch=_integer(document, "epoch"),
            kms_key_version=_string(document, "kms_key_version"),
            ciphertext=ciphertext,
            profile=profile,
            label=_string(document, "derivation_label"),
        )


def _unique_fields(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    document: dict[str, Any] = {}
    for key, value in pairs:
        if key in document:
            raise VaultError(f"duplicate vault field {key!r}")
        document[key] = value
    return document


def _reject_number(text: str) -> Any:
    raise VaultError(f"vault numbers must be integers, got {text}")


def _integer(document: dict[str, Any], field: str) -> int:
    value = document[field]
    # bool is a subclass of int; a vault never stores true or false.
    if type(value) is not int:
        raise VaultError(f"vault field {field!r} must be an integer")
    return value


def _string(document: dict[str, Any], field: str) -> str:
    value = document[field]
    if not isinstance(value, str):
        raise VaultError(f"vault field {field!r} must be a string")
    return value


@dataclasses.dataclass(frozen=True)
class Pin:
    """The key version and vault fingerprint that one epoch must have.

    Pins come from outside the storage that holds the vaults, for example
    from the operator who ran vault-init, so a party that can write a vault
    cannot also change what readers expect.
    """

    epoch: int
    kms_key_version: str
    fingerprint: str

    def __post_init__(self):
        """Checks the fields so that a bad pin fails when it is parsed."""
        if type(self.epoch) is not int or not (
            envelope.MIN_EPOCH <= self.epoch <= envelope.MAX_EPOCH
        ):
            raise PinError(f"pin epoch {self.epoch!r} is out of range")
        try:
            check_key_version(self.kms_key_version)
        except VaultError as error:
            raise PinError(f"pin for epoch {self.epoch}: {error}") from None
        if not FINGERPRINT_PATTERN.fullmatch(self.fingerprint):
            raise PinError(
                f"pin for epoch {self.epoch}: the fingerprint must be 96 "
                "(cnsa2) or 64 (xwing) lowercase hex digits"
            )

    @classmethod
    def parse(cls, text: str) -> "Pin":
        """Parses EPOCH,KMS_KEY_VERSION,FINGERPRINT as vault-init prints it."""
        parts = text.strip().split(",")
        if len(parts) != _PIN_FIELDS or not parts[0].isdecimal():
            raise PinError(
                f"expected EPOCH,KMS_KEY_VERSION,FINGERPRINT, got {text!r}"
            )
        return cls(
            epoch=int(parts[0]),
            kms_key_version=parts[1],
            fingerprint=parts[2],
        )

    def __str__(self) -> str:
        """Returns the EPOCH,KMS_KEY_VERSION,FINGERPRINT form."""
        return f"{self.epoch},{self.kms_key_version},{self.fingerprint}"

    @classmethod
    def for_vault(cls, vault: Vault) -> "Pin":
        """Returns the pin that matches a vault, for vault-init to print."""
        return cls(vault.epoch, vault.kms_key_version, vault.fingerprint())


def verify_pin(vault: Vault, pin: Pin) -> None:
    """Checks a vault against its pin. Call it before Cloud KMS.

    Raises:
      PinError: The epoch, key version or fingerprint differs.
    """
    if vault.epoch != pin.epoch:
        raise PinError(
            f"vault epoch {vault.epoch} does not match pin epoch {pin.epoch}"
        )
    if vault.kms_key_version != pin.kms_key_version:
        raise PinError(
            f"vault for epoch {vault.epoch} names key version "
            f"{vault.kms_key_version}, expected {pin.kms_key_version}"
        )
    if not hmac.compare_digest(vault.fingerprint(), pin.fingerprint):
        raise PinError(
            f"vault for epoch {vault.epoch} has fingerprint "
            f"{vault.fingerprint()}, expected {pin.fingerprint}"
        )


def create(  # noqa: PLR0913 - the options after epoch are keyword-only.
    service: kms.KeyEncapsulationService,
    kms_key_version: str,
    epoch: int,
    *,
    profile: Profile,
    label: str | None = None,
    encapsulate: Encapsulate | None = None,
) -> tuple[Vault, envelope.MasterKey]:
    """Creates and verifies a vault for a new epoch.

    The function fetches the Cloud KMS public key, which also checks that
    the key version uses the profile's algorithm, encapsulates locally, asks
    Cloud KMS to decapsulate the result, and compares the two shared secrets
    in constant time before it returns anything to write.

    Args:
      service: The Cloud KMS interface.
      kms_key_version: The crypto key version resource name, of an
        ML_KEM_1024 key for cnsa2 or a KEM_XWING key for xwing.
      epoch: The epoch number that the vault protects, 1 to 255.
      profile: The profile of the vault.
      label: The master key derivation label. Defaults to the profile's.
      encapsulate: Test hook that replaces the profile's encapsulation and
        returns (ciphertext, shared_secret).

    Returns:
      The vault to store and the master key to keep in memory.

    Raises:
      AlgorithmMismatchError: The key version does not use the profile's
        algorithm. Nothing is encapsulated.
      VerificationError: Cloud KMS returned a different shared secret.
    """
    check_key_version(kms_key_version)
    public_key = service.get_public_key(kms_key_version, profile)
    ciphertext, shared_secret = (encapsulate or _ENCAPSULATE[profile.name])(
        public_key
    )
    vault = Vault(
        epoch=epoch,
        kms_key_version=kms_key_version,
        ciphertext=ciphertext,
        profile=profile,
        label=profile.default_label if label is None else label,
    )
    from_kms = service.decapsulate(kms_key_version, ciphertext)
    if not hmac.compare_digest(shared_secret, from_kms):
        raise VerificationError(
            "Cloud KMS decapsulation does not match the local "
            f"{profile.kms_algorithm} encapsulation; nothing was written"
        )
    return vault, _derive_master(vault, shared_secret)


def _derive_master(vault: Vault, shared_secret: bytes) -> envelope.MasterKey:
    return envelope.derive_master(
        vault.profile,
        shared_secret,
        vault.label,
        vault.epoch,
        vault.kms_key_version,
    )


def load_master(
    vault: Vault, service: kms.KeyEncapsulationService, pin: Pin
) -> envelope.MasterKey:
    """Checks a vault against its pin and its key algorithm, then decapsulates.

    Raises:
      PinError: The vault does not match the pin. Cloud KMS is not called.
      AlgorithmMismatchError: Cloud KMS reports another algorithm for the
        key version than the vault's profile uses. Decapsulate is not
        called.
    """
    verify_pin(vault, pin)
    # GetPublicKey returns the key version's algorithm, and the service
    # refuses one that is not the profile's.
    service.get_public_key(vault.kms_key_version, vault.profile)
    shared_secret = service.decapsulate(vault.kms_key_version, vault.ciphertext)
    return _derive_master(vault, shared_secret)


def load_masters(
    vaults: Iterable[Vault],
    service: kms.KeyEncapsulationService,
    pins: Mapping[int, Pin],
) -> dict[int, envelope.MasterKey]:
    """Loads one master key per epoch after every vault matches its pin.

    Raises:
      VaultError: Two vaults claim the same epoch.
      PinError: A vault has no pin or does not match it.
    """
    items = list(vaults)
    seen: set[int] = set()
    for item in items:
        if item.epoch in seen:
            raise VaultError(f"more than one vault for epoch {item.epoch}")
        seen.add(item.epoch)
        verify_pin(item, require_pin(pins, item.epoch))
    return {
        item.epoch: load_master(item, service, pins[item.epoch])
        for item in items
    }


def require_pin(pins: Mapping[int, Pin], epoch: int) -> Pin:
    """Returns the pin of an epoch.

    Raises:
      PinError: No pin was supplied for the epoch.
    """
    pin = pins.get(epoch)
    if pin is None:
        raise PinError(
            f"no pin for epoch {epoch}; pass the EPOCH,KMS_KEY_VERSION,"
            "FINGERPRINT line that vault-init printed"
        )
    return pin


def merge_pins(pins: Iterable[Pin]) -> dict[int, Pin]:
    """Indexes pins by epoch.

    Raises:
      PinError: Two different pins name the same epoch.
    """
    merged: dict[int, Pin] = {}
    for pin in pins:
        known = merged.setdefault(pin.epoch, pin)
        if known != pin:
            raise PinError(f"conflicting pins for epoch {pin.epoch}")
    return merged
