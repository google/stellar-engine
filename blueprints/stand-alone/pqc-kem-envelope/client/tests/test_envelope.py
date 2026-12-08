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

"""Both sealed-object profiles: pinned vectors, round trips, failures."""

import hashlib
import hmac

from cryptography.hazmat.primitives.ciphers import aead
import pytest

from pqc_kem_envelope import envelope
from pqc_kem_envelope import profiles

CNSA2 = profiles.CNSA2
XWING = profiles.XWING
MASTER = bytes(range(32))
OTHER_MASTER = bytes(range(1, 33))
OBJECT_ID = "gs://test-bucket/path/to/object.bin"
NONCE = bytes(range(100, 112))
PLAINTEXT = b"hello, X-Wing"
CNSA2_PLAINTEXT = b"hello, ML-KEM-1024"

# Pinned outputs. A change here changes the stored format, so it needs a new
# magic value, not an updated constant.
VECTORS = [
    (
        XWING,
        2,
        PLAINTEXT,
        "5043563102006465666768696a6b6c6d6e6f"
        "e33b048b7049ddf522d8f30db2"
        "23b62b013e4915f0b5c9ff230d43c774",
    ),
    (
        XWING,
        1,
        b"",
        "5043563101006465666768696a6b6c6d6e6f4de8d983b1f5492daca858ef62553643",
    ),
    (
        CNSA2,
        2,
        CNSA2_PLAINTEXT,
        "5043563202006465666768696a6b6c6d6e6f"
        "7a5cbd69a69e5c7b783e211d85b1d24de13e"
        "fd940d768c9529e8616bb9441746bb69",
    ),
    (
        CNSA2,
        1,
        b"",
        "5043563201006465666768696a6b6c6d6e6f072bd0f03e2166405a1d06a1a556d6f5",
    ),
]
KEY_VERSION = (
    "projects/my-project/locations/us-central1/keyRings/test-ring/"
    "cryptoKeys/test-key/cryptoKeyVersions/1"
)
SHARED_SECRET = bytes([0xAB]) * 32
MASTER_VECTORS = {
    "xwing": "489dd92f7195691f46153619190ec7148cddf0bf5fe106b1c4d7b14fd190aa18",
    "cnsa2": "0771dc622210b4f874250ff5fb544ca1f9b1681a9a01e1cf7c10d2c731f5aa24",
}
# The README byte strings, written out rather than read from the profiles.
SPEC = {
    "xwing": {
        "magic": b"PCV1",
        "hash": hashlib.sha256,
        "master_salt": b"pqc-xwing-envelope master key salt v1",
        "master_suffix": b"",
        "object_salt": b"pqc-xwing-envelope object key salt v1",
        "object_info": b"pqc-xwing-envelope object key v1",
        "label": "pqc-xwing-envelope master key v1",
    },
    "cnsa2": {
        "magic": b"PCV2",
        "hash": hashlib.sha384,
        "master_salt": b"pqc-kem-envelope cnsa2 master key salt v1",
        "master_suffix": b"\x00cnsa2\x00ML_KEM_1024",
        "object_salt": b"pqc-kem-envelope cnsa2 object key salt v1",
        "object_info": b"pqc-kem-envelope cnsa2 object key v1",
        "label": "pqc-kem-envelope cnsa2 master key v1",
    },
}


@pytest.fixture(params=[CNSA2, XWING], ids=lambda p: p.name)
def profile(request):
    return request.param


def _key(profile, key=MASTER):
    return envelope.MasterKey(profile, key)


def _hkdf(hash_fn, ikm: bytes, salt: bytes, info: bytes) -> bytes:
    """RFC 5869 HKDF with a 32-byte output, written from the RFC.

    Both SHA-256 and SHA-384 produce at least 32 bytes, so the output is the
    first 32 bytes of T(1).
    """
    prk = hmac.new(salt, ikm, hash_fn).digest()
    return hmac.new(prk, info + b"\x01", hash_fn).digest()[:32]


def _seal_from_spec(profile, plaintext: bytes, epoch: int) -> bytes:
    """Builds a sealed object from the README byte strings alone."""
    spec = SPEC[profile.name]
    oid = OBJECT_ID.encode()
    key = _hkdf(
        spec["hash"],
        MASTER,
        spec["object_salt"],
        spec["object_info"] + b"\x00" + bytes([epoch]) + oid,
    )
    header = spec["magic"] + bytes([epoch, 0])
    return (
        header
        + NONCE
        + aead.AESGCM(key).encrypt(NONCE, plaintext, header + oid)
    )


def _seal(
    plaintext=PLAINTEXT,
    epoch=2,
    master=MASTER,
    object_id=OBJECT_ID,
    profile=XWING,
):
    return envelope.seal(plaintext, _key(profile, master), epoch, object_id)


@pytest.mark.parametrize(
    ("profile", "epoch", "plaintext", "expected"),
    VECTORS,
    ids=["xwing-2", "xwing-1-empty", "cnsa2-2", "cnsa2-1-empty"],
)
def test_pinned_vectors(profile, epoch, plaintext, expected):
    master = _key(profile)
    blob = envelope.seal(plaintext, master, epoch, OBJECT_ID, nonce=NONCE)
    assert blob.hex() == expected
    assert blob == _seal_from_spec(profile, plaintext, epoch)
    assert envelope.open(blob, {epoch: master}, OBJECT_ID) == plaintext


def test_pinned_master_derivation(profile):
    spec = SPEC[profile.name]
    master = envelope.derive_master(
        profile, SHARED_SECRET, spec["label"], 2, KEY_VERSION
    )
    assert master.profile == profile
    assert master.key.hex() == MASTER_VECTORS[profile.name]
    assert master.key == _hkdf(
        spec["hash"],
        SHARED_SECRET,
        spec["master_salt"],
        spec["label"].encode()
        + b"\x00\x02"
        + KEY_VERSION.encode()
        + spec["master_suffix"],
    )
    assert profile.default_label == spec["label"]


def test_master_binds_label_epoch_key_version_and_profile():
    label = "pqc-kem-envelope master key"
    other_version = KEY_VERSION[:-1] + "2"
    masters = {
        envelope.derive_master(p, SHARED_SECRET, label, 2, KEY_VERSION).key
        for p in (CNSA2, XWING)
    }
    for p in (CNSA2, XWING):
        masters |= {
            envelope.derive_master(p, SHARED_SECRET, label, 3, KEY_VERSION).key,
            envelope.derive_master(
                p, SHARED_SECRET, label, 2, other_version
            ).key,
            envelope.derive_master(
                p, SHARED_SECRET, label + "x", 2, KEY_VERSION
            ).key,
        }
    assert len(masters) == 8


def test_cnsa2_master_info_names_profile_and_algorithm():
    info = envelope.master_info(CNSA2, "label", 2, KEY_VERSION)
    assert info == (
        b"label\x00\x02" + KEY_VERSION.encode() + b"\x00cnsa2\x00ML_KEM_1024"
    )
    assert envelope.master_info(XWING, "label", 2, KEY_VERSION) == (
        b"label\x00\x02" + KEY_VERSION.encode()
    )


@pytest.mark.parametrize("label", ["", "a\x00b", "tab\there", "é", "x" * 129])
def test_master_rejects_bad_labels(profile, label):
    with pytest.raises(ValueError, match="printable ASCII"):
        envelope.derive_master(profile, SHARED_SECRET, label, 2, KEY_VERSION)


@pytest.mark.parametrize("length", [0, 1, 15, 16, 17, 1000, 65536])
def test_round_trip_and_overhead(profile, length):
    plaintext = bytes(i % 251 for i in range(length))
    blob = _seal(plaintext, profile=profile)
    assert len(blob) == length + envelope.OVERHEAD == length + 34
    assert envelope.open(blob, {2: _key(profile)}, OBJECT_ID) == plaintext


def test_header_layout(profile):
    blob = _seal(profile=profile)
    assert blob[:4] == profile.magic
    header = envelope.parse_header(blob)
    assert header.profile == profile
    assert header.epoch == 2
    assert header.flags == 0
    assert header.nonce == blob[6:18]
    assert header.plaintext_length == len(PLAINTEXT)
    assert envelope.HEADER_SIZE == 18
    assert envelope.TAG_SIZE == 16


def test_magic_per_profile():
    assert CNSA2.magic == b"PCV2"
    assert XWING.magic == b"PCV1"
    assert profiles.DEFAULT == CNSA2


def test_nonce_is_fresh_per_seal(profile):
    assert _seal(profile=profile)[6:18] != _seal(profile=profile)[6:18]


def test_keys_differ_per_object_epoch_and_profile():
    keys = set()
    for p in (CNSA2, XWING):
        keys |= {
            envelope.derive_object_key(_key(p), 2, OBJECT_ID),
            envelope.derive_object_key(_key(p), 2, OBJECT_ID + "x"),
            envelope.derive_object_key(_key(p), 3, OBJECT_ID),
            envelope.derive_object_key(_key(p, OTHER_MASTER), 2, OBJECT_ID),
        }
    assert len(keys) == 8


def test_every_bit_flip_is_rejected(profile):
    blob = _seal(profile=profile)
    masters = {2: _key(profile), 3: _key(profile, OTHER_MASTER)}
    for index in range(len(blob)):
        for bit in range(8):
            tampered = bytearray(blob)
            tampered[index] ^= 1 << bit
            with pytest.raises(envelope.EnvelopeError):
                envelope.open(bytes(tampered), masters, OBJECT_ID)


@pytest.mark.parametrize(
    ("region", "index", "error"),
    [
        ("magic", 0, envelope.FormatError),
        ("flags", 5, envelope.FormatError),
        ("nonce", 6, envelope.AuthenticationError),
        ("nonce", 17, envelope.AuthenticationError),
        ("ciphertext", 18, envelope.AuthenticationError),
        ("tag", -16, envelope.AuthenticationError),
        ("tag", -1, envelope.AuthenticationError),
    ],
)
def test_tamper_by_region(profile, region, index, error):
    del region
    tampered = bytearray(_seal(profile=profile))
    tampered[index] ^= 0x01
    with pytest.raises(error):
        envelope.open(bytes(tampered), {2: _key(profile)}, OBJECT_ID)


def test_epoch_byte_swapped_to_loaded_epoch_fails_authentication(profile):
    tampered = bytearray(_seal(epoch=2, profile=profile))
    tampered[4] = 3
    masters = {2: _key(profile), 3: _key(profile)}
    with pytest.raises(envelope.AuthenticationError):
        envelope.open(bytes(tampered), masters, OBJECT_ID)


def test_missing_epoch_fails_loudly_without_fallback(profile):
    blob = _seal(epoch=2, profile=profile)
    masters = {1: _key(profile), 3: _key(profile)}
    with pytest.raises(envelope.MissingEpochError, match="epoch 2") as info:
        envelope.open(blob, masters, OBJECT_ID)
    assert info.value.epoch == 2


def test_wrong_master_for_epoch(profile):
    with pytest.raises(envelope.AuthenticationError):
        envelope.open(
            _seal(profile=profile),
            {2: _key(profile, OTHER_MASTER)},
            OBJECT_ID,
        )


@pytest.mark.parametrize(
    "other_id",
    [
        "gs://test-bucket/path/to/object.bin.bak",
        "gs://other-bucket/path/to/object.bin",
        "gs://test-bucket/path/to/OBJECT.bin",
        "test-bucket/path/to/object.bin",
    ],
)
def test_wrong_object_id(profile, other_id):
    with pytest.raises(envelope.AuthenticationError):
        envelope.open(_seal(profile=profile), {2: _key(profile)}, other_id)


@pytest.mark.parametrize("magic", [b"PCV3", b"PCV0", b"pcv1", b"\x00" * 4])
def test_wrong_magic(profile, magic):
    blob = magic + _seal(profile=profile)[4:]
    with pytest.raises(envelope.FormatError, match="magic"):
        envelope.open(blob, {2: _key(profile)}, OBJECT_ID)
    assert not envelope.is_sealed(blob)


@pytest.mark.parametrize(
    ("sealed_as", "opened_as"), [(CNSA2, XWING), (XWING, CNSA2)]
)
def test_object_never_opens_under_the_other_profile(sealed_as, opened_as):
    # The same 32 bytes as the master key of the other profile: the reader
    # refuses on the magic before it derives anything.
    blob = _seal(profile=sealed_as)
    with pytest.raises(envelope.ProfileMismatchError, match="profile"):
        envelope.open(blob, {2: _key(opened_as)}, OBJECT_ID)


@pytest.mark.parametrize(
    ("sealed_as", "relabelled_as"), [(CNSA2, XWING), (XWING, CNSA2)]
)
def test_relabelled_magic_fails_authentication(sealed_as, relabelled_as):
    # Rewriting the magic to the other profile, and offering that profile's
    # key with the same bytes, still fails: the magic is in the associated
    # data and each profile derives its object keys differently.
    blob = relabelled_as.magic + _seal(profile=sealed_as)[4:]
    assert envelope.parse_header(blob).profile == relabelled_as
    with pytest.raises(envelope.AuthenticationError):
        envelope.open(blob, {2: _key(relabelled_as)}, OBJECT_ID)


def test_every_truncation_is_rejected(profile):
    blob = _seal(profile=profile)
    for length in range(len(blob)):
        expected = (
            envelope.FormatError
            if length < envelope.OVERHEAD
            else envelope.AuthenticationError
        )
        with pytest.raises(expected):
            envelope.open(blob[:length], {2: _key(profile)}, OBJECT_ID)


def test_appended_bytes_are_rejected(profile):
    with pytest.raises(envelope.AuthenticationError):
        envelope.open(
            _seal(profile=profile) + b"\x00", {2: _key(profile)}, OBJECT_ID
        )


def test_reserved_epoch_zero_is_rejected(profile):
    tampered = bytearray(_seal(profile=profile))
    tampered[4] = 0
    with pytest.raises(envelope.FormatError, match="reserved"):
        envelope.open(bytes(tampered), {0: _key(profile)}, OBJECT_ID)


@pytest.mark.parametrize("epoch", [0, 256, -1])
def test_seal_rejects_out_of_range_epoch(profile, epoch):
    with pytest.raises(ValueError, match="epoch"):
        envelope.seal(PLAINTEXT, _key(profile), epoch, OBJECT_ID)


def test_seal_rejects_bad_inputs(profile):
    with pytest.raises(ValueError, match="object identity"):
        envelope.seal(PLAINTEXT, _key(profile), 2, "")
    with pytest.raises(ValueError, match="master key"):
        envelope.MasterKey(profile, MASTER[:31])
    with pytest.raises(ValueError, match="nonce"):
        envelope.seal(PLAINTEXT, _key(profile), 2, OBJECT_ID, nonce=bytes(11))


def test_is_sealed_is_key_free(profile):
    assert envelope.is_sealed(_seal(profile=profile))
    assert envelope.is_sealed(_seal(b"", profile=profile))
    assert not envelope.is_sealed(profile.magic + bytes(29))
    assert not envelope.is_sealed(b"plain text that is long enough to pass")


def test_errors_do_not_contain_key_material(profile):
    master = _key(profile)
    object_key = envelope.derive_object_key(master, 2, OBJECT_ID)
    tampered = bytearray(_seal(profile=profile))
    tampered[-1] ^= 1
    with pytest.raises(envelope.AuthenticationError) as info:
        envelope.open(bytes(tampered), {2: master}, OBJECT_ID)
    message = str(info.value)
    assert MASTER.hex() not in message
    assert object_key.hex() not in message
    assert MASTER.hex() not in repr(master)
    assert repr(MASTER) not in repr(master)
