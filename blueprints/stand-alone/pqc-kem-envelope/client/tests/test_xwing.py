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

"""X-Wing combiner and encapsulation against fixed and published vectors."""

import hashlib

from cryptography.hazmat.primitives.asymmetric import mlkem
from cryptography.hazmat.primitives.asymmetric import x25519
import pytest

import fakes
from pqc_kem_envelope import xwing

VECTORS = fakes.draft_vectors()

SS_M = bytes([0x11]) * 32
SS_X = bytes([0x22]) * 32
CT_X = bytes([0x33]) * 32
PK_X = bytes([0x44]) * 32
# SHA3-256(SS_M || SS_X || CT_X || PK_X || 5c2e2f2f5e5c), the order that
# Cloud KMS KEM_XWING decapsulation was measured to use.
COMBINED = "40ad7dbc0dd87305287bd9a9104f5dc064db038a8ac3da443fe3a090a272e2d5"


def test_sizes_match_cloud_kms():
    assert xwing.PUBLIC_KEY_SIZE == 1216
    assert xwing.CIPHERTEXT_SIZE == 1120
    assert xwing.SHARED_SECRET_SIZE == 32
    assert xwing.XWING_LABEL == b"\\./" + b"/^\\"


def test_combiner_fixed_inputs():
    expected = hashlib.sha3_256(
        SS_M + SS_X + CT_X + PK_X + bytes.fromhex("5c2e2f2f5e5c")
    ).hexdigest()
    assert xwing.combiner(SS_M, SS_X, CT_X, PK_X).hex() == expected
    assert expected == COMBINED


def test_combiner_puts_label_last():
    label_first = hashlib.sha3_256(
        xwing.XWING_LABEL + SS_M + SS_X + CT_X + PK_X
    ).digest()
    assert xwing.combiner(SS_M, SS_X, CT_X, PK_X) != label_first


@pytest.mark.parametrize("position", range(4))
def test_combiner_rejects_wrong_length(position):
    inputs = [SS_M, SS_X, CT_X, PK_X]
    inputs[position] = inputs[position][:31]
    with pytest.raises(ValueError, match="32 bytes"):
        xwing.combiner(*inputs)


@pytest.mark.parametrize("vector", VECTORS, ids=["v1", "v2", "v3"])
def test_draft_vector_keys_and_decapsulation(vector):
    assert xwing.public_key_from_seed(vector["sk"]) == vector["pk"]
    assert (
        xwing.decapsulate_with_seed(vector["sk"], vector["ct"])
        == (vector["ss"])
    )


@pytest.mark.parametrize("vector", VECTORS, ids=["v1", "v2", "v3"])
def test_draft_vector_encapsulation(vector):
    # cryptography has no derandomized ML-KEM encapsulation, so the stub
    # returns the ML-KEM half of the published ciphertext and its secret.
    # Everything else, X25519 included, runs for real from eseed.
    pk, ct = vector["pk"], vector["ct"]
    expanded = hashlib.shake_256(vector["sk"]).digest(96)
    ct_m = ct[: xwing.MLKEM768_CIPHERTEXT_SIZE]
    ss_m = mlkem.MLKEM768PrivateKey.from_seed_bytes(expanded[:64]).decapsulate(
        ct_m
    )

    def mlkem_stub(pk_m):
        assert pk_m == pk[: xwing.MLKEM768_PUBLIC_KEY_SIZE]
        return ss_m, ct_m

    result = xwing.encapsulate(
        pk,
        x25519_ephemeral=x25519.X25519PrivateKey.from_private_bytes(
            vector["eseed"][32:]
        ),
        mlkem_encapsulate=mlkem_stub,
    )
    assert result.ciphertext == ct
    assert result.shared_secret == vector["ss"]


def test_encapsulate_round_trip():
    pk = xwing.public_key_from_seed(fakes.SEED)
    ciphertext, shared_secret = xwing.encapsulate(pk)
    assert len(ciphertext) == xwing.CIPHERTEXT_SIZE
    assert len(shared_secret) == xwing.SHARED_SECRET_SIZE
    assert xwing.decapsulate_with_seed(fakes.SEED, ciphertext) == (
        shared_secret
    )


def test_encapsulate_is_randomized():
    pk = xwing.public_key_from_seed(fakes.SEED)
    first, second = xwing.encapsulate(pk), xwing.encapsulate(pk)
    assert first.ciphertext != second.ciphertext
    assert first.shared_secret != second.shared_secret


@pytest.mark.parametrize("length", [0, 1184, 1215, 1217])
def test_encapsulate_rejects_bad_public_key(length):
    with pytest.raises(ValueError, match="1216 bytes"):
        xwing.encapsulate(bytes(length))


def test_decapsulate_rejects_bad_ciphertext():
    with pytest.raises(ValueError, match="1120 bytes"):
        xwing.decapsulate_with_seed(fakes.SEED, bytes(1119))
