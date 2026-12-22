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

"""Offline fakes for Cloud KMS and Cloud Storage."""

import json
import pathlib

from google.api_core import exceptions as api_exceptions

from pqc_kem_envelope import kms
from pqc_kem_envelope import mlkem1024
from pqc_kem_envelope import profiles
from pqc_kem_envelope import xwing

KEY_VERSION = (
    "projects/my-project/locations/us-central1/keyRings/test-ring/"
    "cryptoKeys/test-key/cryptoKeyVersions/1"
)
SEED = bytes(range(32))
MLKEM1024_SEED = bytes(range(64))
SEEDS = {
    profiles.CNSA2.name: MLKEM1024_SEED,
    profiles.XWING.name: SEED,
}

_VECTORS = pathlib.Path(__file__).parent / "xwing_draft11_vectors.json"
_ACVP = pathlib.Path(__file__).parent / "mlkem1024_acvp_vectors.json"


def draft_vectors() -> list[dict[str, bytes]]:
    """Returns the X-Wing draft-11 Appendix C vectors as bytes."""
    document = json.loads(_VECTORS.read_text())
    return [
        {name: bytes.fromhex(value) for name, value in item.items()}
        for item in document["vectors"]
    ]


_HEX_FIELDS = frozenset({"d", "z", "ek"})


def acvp_vectors() -> dict:
    """Returns the NIST ACVP ML-KEM-1024 vectors, hex decoded."""
    document = json.loads(_ACVP.read_text())
    return {
        group: [
            {
                name: bytes.fromhex(value) if name in _HEX_FIELDS else value
                for name, value in item.items()
            }
            for item in document[group]
        ]
        for group in ("keyGen", "encapsulationKeyCheck")
    }


def public_key_from_seed(profile: profiles.Profile, seed: bytes) -> bytes:
    """Returns the public key of a test key of the profile."""
    if profile == profiles.CNSA2:
        return mlkem1024.public_key_from_seed(seed)
    return xwing.public_key_from_seed(seed)


def decapsulate_with_seed(
    profile: profiles.Profile, seed: bytes, ciphertext: bytes
) -> bytes:
    """Decapsulates with a test key of the profile."""
    if profile == profiles.CNSA2:
        return mlkem1024.decapsulate_with_seed(seed, ciphertext)
    return xwing.decapsulate_with_seed(seed, ciphertext)


def encapsulate(profile: profiles.Profile, public_key: bytes) -> bytes:
    """Encapsulates a fresh secret and returns only the ciphertext."""
    if profile == profiles.CNSA2:
        return mlkem1024.encapsulate(public_key).ciphertext
    return xwing.encapsulate(public_key).ciphertext


class FakeKms:
    """In-memory KEM key that answers like Cloud KMS.

    The key has the Cloud KMS algorithm of one profile, and get_public_key
    refuses a request for another profile the way CloudKms does.
    """

    def __init__(
        self,
        seed: bytes | None = None,
        key_version: str = KEY_VERSION,
        profile: profiles.Profile = profiles.XWING,
    ):
        self.profile = profile
        self.seed = SEEDS[profile.name] if seed is None else seed
        self.key_version = key_version
        self.decapsulate_calls = 0
        self.public_key_calls = 0

    def get_public_key(
        self, key_version: str, profile: profiles.Profile
    ) -> bytes:
        assert key_version == self.key_version
        self.public_key_calls += 1
        if profile.kms_algorithm != self.profile.kms_algorithm:
            raise kms.AlgorithmMismatchError(
                f"{key_version} uses {self.profile.kms_algorithm}, not "
                f"{profile.kms_algorithm} that profile {profile.name} needs"
            )
        return public_key_from_seed(self.profile, self.seed)

    def decapsulate(self, key_version: str, ciphertext: bytes) -> bytes:
        assert key_version == self.key_version
        self.decapsulate_calls += 1
        return decapsulate_with_seed(self.profile, self.seed, ciphertext)


class FakeBlob:
    def __init__(self, objects: dict, key: tuple[str, str]):
        self._objects = objects
        self._key = key
        self.metadata = None
        self.generation = None

    def download_as_bytes(self, if_generation_match=None) -> bytes:
        if self._key not in self._objects:
            raise api_exceptions.NotFound("no such object")
        stored = self._objects[self._key]
        if if_generation_match is not None and (
            stored.get("generation") != if_generation_match
        ):
            raise api_exceptions.PreconditionFailed("generation changed")
        return stored["data"]

    def upload_from_string(self, data, content_type, if_generation_match):
        assert isinstance(data, bytes)
        assert content_type == "application/octet-stream"
        if if_generation_match == 0 and self._key in self._objects:
            raise api_exceptions.PreconditionFailed("object exists")
        previous = self._objects.get(self._key, {}).get("generation", 0)
        self._objects[self._key] = {
            "data": data,
            "metadata": self.metadata,
            "generation": previous + 1,
        }


class FakeBucket:
    def __init__(self, objects: dict, name: str):
        self._objects = objects
        self._name = name

    def blob(self, name: str) -> FakeBlob:
        return FakeBlob(self._objects, (self._name, name))

    def get_blob(self, name: str) -> FakeBlob | None:
        key = (self._name, name)
        if key not in self._objects:
            return None
        blob = FakeBlob(self._objects, key)
        blob.metadata = self._objects[key].get("metadata")
        blob.generation = self._objects[key].get("generation")
        return blob


class FakeGcsClient:
    def __init__(self):
        self.objects: dict[tuple[str, str], dict] = {}

    def bucket(self, name: str) -> FakeBucket:
        return FakeBucket(self.objects, name)
