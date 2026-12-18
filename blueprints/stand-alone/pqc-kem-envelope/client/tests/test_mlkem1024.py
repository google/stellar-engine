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

"""ML-KEM-1024 encapsulation against NIST ACVP vectors and fixed inputs."""

import pytest

import fakes
from pqc_kem_envelope import mlkem1024

VECTORS = fakes.acvp_vectors()
SS = bytes([0x5A]) * 32
CT = bytes(range(256)) * 6 + bytes(32)


def test_sizes_match_cloud_kms():
    assert mlkem1024.PUBLIC_KEY_SIZE == 1568
    assert mlkem1024.CIPHERTEXT_SIZE == 1568
    assert mlkem1024.SHARED_SECRET_SIZE == 32
    assert len(CT) == mlkem1024.CIPHERTEXT_SIZE


@pytest.mark.parametrize(
    "vector", VECTORS["keyGen"], ids=lambda v: f"tcId-{v['tcId']}"
)
def test_acvp_key_generation(vector):
    # FIPS 203 ML-KEM.KeyGen_internal(d, z): the seed is d || z, and the
    # public key must equal the published encapsulation key byte for byte,
    # which is the layout Cloud KMS returns in the NIST_PQC format.
    public_key = mlkem1024.public_key_from_seed(vector["d"] + vector["z"])
    assert public_key == vector["ek"]
    result = mlkem1024.encapsulate(public_key)
    assert len(result.ciphertext) == 1568
    assert (
        mlkem1024.decapsulate_with_seed(
            vector["d"] + vector["z"], result.ciphertext
        )
        == result.shared_secret
    )


@pytest.mark.parametrize(
    "vector",
    VECTORS["encapsulationKeyCheck"],
    ids=lambda v: f"tcId-{v['tcId']}",
)
def test_acvp_encapsulation_key_check(vector):
    # FIPS 203 section 7.2 input checking: a public key with coefficients
    # that are not reduced modulo q is refused before any encapsulation.
    if vector["testPassed"]:
        assert len(mlkem1024.encapsulate(vector["ek"]).ciphertext) == 1568
    else:
        with pytest.raises(ValueError):
            mlkem1024.encapsulate(vector["ek"])


def test_injected_encapsulation_is_returned_in_vault_order():
    public_key = mlkem1024.public_key_from_seed(fakes.MLKEM1024_SEED)
    seen = []

    def fixed(pk):
        seen.append(pk)
        return SS, CT

    result = mlkem1024.encapsulate(public_key, mlkem_encapsulate=fixed)
    assert result == mlkem1024.Encapsulation(ciphertext=CT, shared_secret=SS)
    assert seen == [public_key]


def test_round_trip_with_seed():
    public_key = mlkem1024.public_key_from_seed(fakes.MLKEM1024_SEED)
    first = mlkem1024.encapsulate(public_key)
    second = mlkem1024.encapsulate(public_key)
    assert first.ciphertext != second.ciphertext
    for result in (first, second):
        assert (
            mlkem1024.decapsulate_with_seed(
                fakes.MLKEM1024_SEED, result.ciphertext
            )
            == result.shared_secret
        )


@pytest.mark.parametrize("size", [0, 1184, 1216, 1567, 1569])
def test_rejects_wrong_public_key_size(size):
    with pytest.raises(ValueError, match="1568 bytes"):
        mlkem1024.encapsulate(bytes(size))


def test_rejects_wrong_injected_sizes():
    public_key = mlkem1024.public_key_from_seed(fakes.MLKEM1024_SEED)
    with pytest.raises(ValueError, match="ciphertext"):
        mlkem1024.encapsulate(
            public_key, mlkem_encapsulate=lambda pk: (SS, CT[:1120])
        )
    with pytest.raises(ValueError, match="shared secret"):
        mlkem1024.encapsulate(
            public_key, mlkem_encapsulate=lambda pk: (SS[:16], CT)
        )


def test_seed_and_ciphertext_sizes_are_checked():
    with pytest.raises(ValueError, match="64 bytes"):
        mlkem1024.public_key_from_seed(bytes(32))
    with pytest.raises(ValueError, match="1568 bytes"):
        mlkem1024.decapsulate_with_seed(fakes.MLKEM1024_SEED, bytes(1120))
