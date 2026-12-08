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

"""Vault creation, verify-before-write, pinning, strict parsing, loading."""

import base64
import hashlib
import json

import pytest

import fakes
from pqc_kem_envelope import envelope
from pqc_kem_envelope import kms
from pqc_kem_envelope import mlkem1024
from pqc_kem_envelope import profiles
from pqc_kem_envelope import vault
from pqc_kem_envelope import xwing

CNSA2 = profiles.CNSA2
XWING = profiles.XWING
CIPHERTEXT = bytes(range(256)) * 4 + bytes(96)
CNSA2_CIPHERTEXT = bytes(range(256)) * 6 + bytes(32)
CIPHERTEXTS = {"xwing": CIPHERTEXT, "cnsa2": CNSA2_CIPHERTEXT}
# Pinned fingerprints of Vault(1, KEY_VERSION, CIPHERTEXTS[profile],
# profile, profile.default_label). A change here changes what operators
# pinned, so it needs a new domain string, not an updated constant.
FINGERPRINT_VECTORS = {
    "xwing": "de5a9288f9bd0e074330796e3726c8d09a27c63054bc3ebea6e04d96c69882f6",
    "cnsa2": (
        "a8194243a29f6c3f1b190d4f9854b7ca74b32541a0b835da"
        "4c3f3eab6efbc68728fae9a15c6459c2e92867a9f156d164"
    ),
}


@pytest.fixture(params=[CNSA2, XWING], ids=lambda p: p.name)
def profile(request):
    return request.param


@pytest.fixture
def kem(profile):
    """A fake Cloud KMS key with the profile's algorithm."""
    return fakes.FakeKms(profile=profile)


def _vault(epoch=1, key_version=fakes.KEY_VERSION, ciphertext=None, **kw):
    profile = kw.pop("profile", XWING)
    if ciphertext is None:
        ciphertext = CIPHERTEXTS[profile.name]
    label = kw.pop("label", profile.default_label)
    assert not kw
    return vault.Vault(epoch, key_version, ciphertext, profile, label)


def _pin(item):
    return vault.Pin.for_vault(item)


def test_create_verifies_and_loads(profile, kem):
    item, master = vault.create(kem, fakes.KEY_VERSION, 2, profile=profile)
    assert item.epoch == 2
    assert item.profile == profile
    assert item.algorithm == profile.kms_algorithm
    assert item.label == profile.default_label
    assert len(item.ciphertext) == profile.ciphertext_size
    assert kem.decapsulate_calls == 1
    assert vault.load_master(item, kem, _pin(item)) == master
    assert master.profile == profile
    assert len(master.key) == envelope.KEY_SIZE


def test_cnsa2_sizes():
    assert CNSA2.ciphertext_size == mlkem1024.CIPHERTEXT_SIZE == 1568
    assert CNSA2.public_key_size == 1568
    assert XWING.ciphertext_size == xwing.CIPHERTEXT_SIZE == 1120


def test_create_derives_master_from_the_shared_secret(profile):
    fixed_ct = bytes(profile.ciphertext_size)
    fixed_ss = bytes(range(32))

    class EchoKms(fakes.FakeKms):
        def decapsulate(self, key_version, ciphertext):
            assert ciphertext == fixed_ct
            return fixed_ss

    item, master = vault.create(
        EchoKms(profile=profile),
        fakes.KEY_VERSION,
        1,
        profile=profile,
        encapsulate=lambda pk: (fixed_ct, fixed_ss),
    )
    assert item.ciphertext == fixed_ct
    assert master == envelope.derive_master(
        profile, fixed_ss, profile.default_label, 1, fakes.KEY_VERSION
    )


def test_cnsa2_fixed_secret_vector():
    # The ML-KEM-1024 hook fixes the shared secret and ciphertext, so the
    # vault, its fingerprint and the master key are fully determined.
    ss = bytes([0xAB]) * 32

    class EchoKms(fakes.FakeKms):
        def decapsulate(self, key_version, ciphertext):
            return ss

    def encapsulate(public_key):
        return mlkem1024.encapsulate(
            public_key, mlkem_encapsulate=lambda pk: (ss, CNSA2_CIPHERTEXT)
        )

    item, master = vault.create(
        EchoKms(profile=CNSA2),
        fakes.KEY_VERSION,
        1,
        profile=CNSA2,
        encapsulate=encapsulate,
    )
    assert item.fingerprint() == FINGERPRINT_VECTORS["cnsa2"]
    assert (
        master.key
        == envelope.derive_master(
            CNSA2, ss, CNSA2.default_label, 1, fakes.KEY_VERSION
        ).key
    )


def test_create_refuses_when_kms_disagrees(profile):
    # Public key from one seed, decapsulation with another: the situation
    # where a vault would encrypt but never decrypt.
    class MismatchedKms(fakes.FakeKms):
        def get_public_key(self, key_version, profile):
            other = bytes(len(fakes.SEEDS[profile.name]))
            return fakes.public_key_from_seed(profile, other)

    with pytest.raises(vault.VerificationError, match="nothing was written"):
        vault.create(
            MismatchedKms(profile=profile),
            fakes.KEY_VERSION,
            2,
            profile=profile,
        )


@pytest.mark.parametrize(
    ("key_profile", "vault_profile"), [(XWING, CNSA2), (CNSA2, XWING)]
)
def test_create_refuses_a_key_of_the_other_algorithm(
    key_profile, vault_profile
):
    service = fakes.FakeKms(profile=key_profile)
    with pytest.raises(kms.AlgorithmMismatchError, match=vault_profile.name):
        vault.create(service, fakes.KEY_VERSION, 1, profile=vault_profile)
    assert service.decapsulate_calls == 0


def test_create_checks_key_version_before_kms(kem, profile):
    with pytest.raises(vault.VaultError, match="full Cloud KMS"):
        vault.create(kem, "projects/p/keys/k", 1, profile=profile)
    assert kem.decapsulate_calls == 0
    assert kem.public_key_calls == 0


def test_json_round_trip_and_field_names(kem, profile):
    item, _ = vault.create(
        kem, fakes.KEY_VERSION, 3, profile=profile, label="custom"
    )
    document = json.loads(item.to_json())
    assert document == {
        "format": "pqc-kem-envelope-vault",
        "format_version": 1,
        "profile": profile.name,
        "epoch": 3,
        "algorithm": profile.kms_algorithm,
        "kms_key_version": fakes.KEY_VERSION,
        "derivation_label": "custom",
        "ciphertext": base64.b64encode(item.ciphertext).decode(),
    }
    assert vault.Vault.from_json(item.to_json()) == item


def _fields(**changes):
    document = {
        "format": "pqc-kem-envelope-vault",
        "format_version": 1,
        "profile": "xwing",
        "epoch": 1,
        "algorithm": "KEM_XWING",
        "kms_key_version": fakes.KEY_VERSION,
        "derivation_label": XWING.default_label,
        "ciphertext": base64.b64encode(bytes(1120)).decode(),
    }
    document.update(changes)
    return document


def _document(**changes):
    return json.dumps(_fields(**changes)).encode()


@pytest.mark.parametrize(
    ("changes", "match"),
    [
        ({"format": "other"}, "not a pqc-kem-envelope vault"),
        ({"format": "pqc-xwing-envelope-vault"}, "not a pqc-kem-envelope"),
        ({"format_version": 2}, "unsupported vault version"),
        ({"format_version": True}, "must be an integer"),
        ({"format_version": "1"}, "must be an integer"),
        ({"profile": "kyber"}, "unsupported vault profile"),
        ({"profile": "XWING"}, "unsupported vault profile"),
        ({"profile": 1}, "must be a string"),
        ({"algorithm": "ML_KEM_768"}, "needs algorithm KEM_XWING"),
        ({"algorithm": "ML_KEM_1024"}, "needs algorithm KEM_XWING"),
        (
            {"profile": "cnsa2", "algorithm": "KEM_XWING"},
            "needs algorithm ML_KEM_1024",
        ),
        (
            {
                "profile": "cnsa2",
                "algorithm": "ML_KEM_1024",
                "ciphertext": base64.b64encode(bytes(1120)).decode(),
            },
            "cnsa2 vault ciphertext must be 1568",
        ),
        (
            {"ciphertext": base64.b64encode(bytes(1568)).decode()},
            "xwing vault ciphertext must be 1120",
        ),
        ({"epoch": 0}, "out of range"),
        ({"epoch": 256}, "out of range"),
        ({"epoch": True}, "must be an integer"),
        ({"epoch": 1.0}, "must be integers"),
        ({"epoch": "1"}, "must be an integer"),
        ({"epoch": None}, "must be an integer"),
        ({"ciphertext": base64.b64encode(bytes(1088)).decode()}, "1120"),
        ({"ciphertext": "not base64!"}, "not base64"),
        ({"ciphertext": 7}, "must be a string"),
        ({"kms_key_version": "projects/p/keys/k"}, "crypto key version"),
        (
            {"kms_key_version": fakes.KEY_VERSION + "/extra"},
            "crypto key version",
        ),
        (
            {"kms_key_version": fakes.KEY_VERSION.replace("/1", "/01")},
            "crypto key version",
        ),
        ({"kms_key_version": ["x"]}, "must be a string"),
        ({"derivation_label": ""}, "label"),
        ({"derivation_label": "line\nbreak"}, "label"),
        ({"unexpected": 1}, "unknown vault fields"),
    ],
)
def test_from_json_rejects_bad_vaults(changes, match):
    with pytest.raises(vault.VaultError, match=match):
        vault.Vault.from_json(_document(**changes))


@pytest.mark.parametrize("field", ["ciphertext", "profile", "algorithm"])
def test_from_json_rejects_missing_fields(field):
    document = _fields()
    del document[field]
    with pytest.raises(vault.VaultError, match="missing vault fields"):
        vault.Vault.from_json(json.dumps(document).encode())


def test_from_json_rejects_duplicate_fields():
    text = _document().decode()
    duplicated = text[:-1] + ', "epoch": 2}'
    with pytest.raises(vault.VaultError, match="duplicate vault field"):
        vault.Vault.from_json(duplicated.encode())


@pytest.mark.parametrize(
    "data",
    [b"[]", b'"vault"', b"{", b"\xff", b'{"epoch": NaN}', b'{"epoch": 1e0}'],
)
def test_from_json_rejects_non_vault_json(data):
    with pytest.raises(vault.VaultError):
        vault.Vault.from_json(data)


def test_from_json_rejects_non_canonical_base64():
    encoded = base64.b64encode(bytes(1120)).decode()
    # 1120 bytes end in one byte plus "==", so the last character before
    # the padding carries four unused bits. Setting one keeps the decoded
    # bytes but changes the text.
    assert encoded.endswith("A==")
    with pytest.raises(vault.VaultError, match="not canonical"):
        vault.Vault.from_json(_document(ciphertext=encoded[:-3] + "B=="))


def _spec_fingerprint(profile, epoch, key_version, label, ciphertext):
    """Builds the fingerprint from the README byte strings alone."""
    if profile == CNSA2:
        return hashlib.sha384(
            b"pqc-kem-envelope cnsa2 vault fingerprint v1\x00"
            + b"cnsa2\x00ML_KEM_1024\x00"
            + bytes([epoch])
            + key_version.encode()
            + b"\x00"
            + label.encode()
            + b"\x00"
            + ciphertext
        ).hexdigest()
    return hashlib.sha256(
        b"pqc-xwing-envelope vault fingerprint v1\x00"
        + bytes([epoch])
        + key_version.encode()
        + b"\x00"
        + label.encode()
        + b"\x00"
        + ciphertext
    ).hexdigest()


def test_pinned_fingerprint(profile):
    item = _vault(profile=profile)
    assert item.fingerprint() == FINGERPRINT_VECTORS[profile.name]
    assert item.fingerprint() == _spec_fingerprint(
        profile,
        1,
        fakes.KEY_VERSION,
        profile.default_label,
        CIPHERTEXTS[profile.name],
    )
    assert len(item.fingerprint()) == {"cnsa2": 96, "xwing": 64}[profile.name]


def test_fingerprint_covers_every_field(profile):
    base = _vault(profile=profile)
    ciphertext = CIPHERTEXTS[profile.name]
    changed = [
        _vault(2, profile=profile),
        _vault(1, fakes.KEY_VERSION[:-1] + "2", profile=profile),
        _vault(profile=profile, label="other"),
        _vault(1, ciphertext=ciphertext[:-1] + b"\x01", profile=profile),
    ]
    fingerprints = {item.fingerprint() for item in [base, *changed]}
    assert len(fingerprints) == 5


def test_fingerprint_binds_the_profile():
    # Same epoch, key version and label in both profiles: the domains, the
    # suite and the hash differ, so the fingerprints never collide.
    label = "shared label"
    cnsa2 = _vault(profile=CNSA2, label=label)
    xwing_vault = _vault(profile=XWING, label=label)
    assert cnsa2.fingerprint() != xwing_vault.fingerprint()
    assert not cnsa2.fingerprint().startswith(xwing_vault.fingerprint())


def test_pin_parse_and_print_round_trip(profile):
    item = _vault(profile=profile)
    pin = vault.Pin.for_vault(item)
    expected = FINGERPRINT_VECTORS[profile.name]
    assert str(pin) == f"1,{fakes.KEY_VERSION},{expected}"
    assert vault.Pin.parse(str(pin)) == pin
    assert vault.Pin.parse(f"  {pin}\n") == pin


@pytest.mark.parametrize(
    ("text", "match"),
    [
        ("1," + fakes.KEY_VERSION, "expected EPOCH"),
        (f"x,{fakes.KEY_VERSION},{'0' * 64}", "expected EPOCH"),
        (f"0,{fakes.KEY_VERSION},{'0' * 64}", "out of range"),
        (f"1,projects/p,{'0' * 64}", "crypto key version"),
        (f"1,{fakes.KEY_VERSION},{'0' * 63}", "96 \\(cnsa2\\) or 64"),
        (f"1,{fakes.KEY_VERSION},{'0' * 80}", "96 \\(cnsa2\\) or 64"),
        (f"1,{fakes.KEY_VERSION},{'0' * 97}", "96 \\(cnsa2\\) or 64"),
        (f"1,{fakes.KEY_VERSION},{'A' * 64}", "lowercase hex"),
        (f"1,{fakes.KEY_VERSION},{'0' * 64},extra", "expected EPOCH"),
    ],
)
def test_pin_parse_rejects(text, match):
    with pytest.raises(vault.PinError, match=match):
        vault.Pin.parse(text)


class _NoDecapsulate(fakes.FakeKms):
    def decapsulate(self, key_version, ciphertext):
        raise AssertionError("decapsulate called before the checks")


def test_substituted_vault_is_refused_before_kms(kem, profile):
    # The operator pins the real vault. Someone who can write the vault
    # location replaces it with one encapsulated to a secret they know.
    real, _ = vault.create(kem, fakes.KEY_VERSION, 1, profile=profile)
    pin = vault.Pin.for_vault(real)
    public_key = kem.get_public_key(fakes.KEY_VERSION, profile)
    attacker = fakes.encapsulate(profile, public_key)
    substitute = _vault(1, ciphertext=attacker, profile=profile)
    with pytest.raises(vault.PinError, match="fingerprint"):
        vault.load_master(substitute, _NoDecapsulate(profile=profile), pin)


def test_vault_of_the_other_profile_never_matches_a_pin():
    # A pinned cnsa2 epoch cannot be downgraded to an xwing vault with the
    # same key version, and the reverse.
    cnsa2, _ = vault.create(
        fakes.FakeKms(profile=CNSA2), fakes.KEY_VERSION, 1, profile=CNSA2
    )
    xwing_vault, _ = vault.create(
        fakes.FakeKms(profile=XWING), fakes.KEY_VERSION, 1, profile=XWING
    )
    with pytest.raises(vault.PinError, match="fingerprint"):
        vault.verify_pin(xwing_vault, _pin(cnsa2))
    with pytest.raises(vault.PinError, match="fingerprint"):
        vault.verify_pin(cnsa2, _pin(xwing_vault))


@pytest.mark.parametrize(
    ("key_profile", "vault_profile"), [(XWING, CNSA2), (CNSA2, XWING)]
)
def test_key_of_the_other_algorithm_is_refused_before_decapsulate(
    key_profile, vault_profile
):
    # The vault and its pin agree, but Cloud KMS reports another algorithm
    # for the key version, for example after the key was replaced.
    item = _vault(profile=vault_profile)
    service = _NoDecapsulate(profile=key_profile)
    with pytest.raises(
        kms.AlgorithmMismatchError, match=vault_profile.kms_algorithm
    ):
        vault.load_master(item, service, _pin(item))
    assert service.public_key_calls == 1


def test_load_master_checks_the_algorithm_once(kem, profile):
    item, master = vault.create(kem, fakes.KEY_VERSION, 1, profile=profile)
    calls = kem.public_key_calls
    assert vault.load_master(item, kem, _pin(item)) == master
    assert kem.public_key_calls == calls + 1


def test_vault_for_another_key_version_is_refused_before_kms(kem, profile):
    real, _ = vault.create(kem, fakes.KEY_VERSION, 1, profile=profile)
    pin = vault.Pin.for_vault(real)
    other = _vault(
        1, fakes.KEY_VERSION[:-1] + "2", real.ciphertext, profile=profile
    )
    with pytest.raises(vault.PinError, match="expected projects/"):
        vault.load_master(other, _NoDecapsulate(profile=profile), pin)


def test_pin_for_another_epoch_is_refused(kem, profile):
    item, _ = vault.create(kem, fakes.KEY_VERSION, 1, profile=profile)
    pin = vault.Pin(2, fakes.KEY_VERSION, item.fingerprint())
    with pytest.raises(vault.PinError, match="pin epoch 2"):
        vault.load_master(item, _NoDecapsulate(profile=profile), pin)


def test_load_masters_one_per_epoch(kem, profile):
    first, master_1 = vault.create(kem, fakes.KEY_VERSION, 1, profile=profile)
    second, master_2 = vault.create(kem, fakes.KEY_VERSION, 2, profile=profile)
    pins = vault.merge_pins([_pin(first), _pin(second)])
    masters = vault.load_masters([first, second], kem, pins)
    assert masters == {1: master_1, 2: master_2}
    assert master_1 != master_2
    with pytest.raises(vault.VaultError, match="epoch 1"):
        vault.load_masters([first, first], kem, pins)


def test_load_masters_checks_every_pin_before_kms(kem, profile):
    first, _ = vault.create(kem, fakes.KEY_VERSION, 1, profile=profile)
    second, _ = vault.create(kem, fakes.KEY_VERSION, 2, profile=profile)
    with pytest.raises(vault.PinError, match="no pin for epoch 2"):
        vault.load_masters(
            [first, second], _NoDecapsulate(profile=profile), {1: _pin(first)}
        )


def test_merge_pins_rejects_conflicts():
    pin = vault.Pin(1, fakes.KEY_VERSION, "0" * 64)
    assert vault.merge_pins([pin, pin]) == {1: pin}
    with pytest.raises(vault.PinError, match="conflicting pins for epoch 1"):
        vault.merge_pins([pin, vault.Pin(1, fakes.KEY_VERSION, "1" * 64)])
