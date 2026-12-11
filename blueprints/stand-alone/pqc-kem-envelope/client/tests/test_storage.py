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

"""Local and gs:// byte-exact storage."""

from google.api_core import exceptions as api_exceptions
import pytest

from pqc_kem_envelope import storage


def test_parse_gcs_uri():
    assert storage.parse_gcs_uri("gs://b/a/b/c") == ("b", "a/b/c")
    assert storage.parse_gcs_uri("/tmp/file") is None
    for bad in ("gs://", "gs://bucket", "gs://bucket/", "gs:///object"):
        with pytest.raises(ValueError, match="gs://BUCKET/OBJECT"):
            storage.parse_gcs_uri(bad)


def test_local_bytes_are_exact(store, tmp_path):
    data = bytes(range(256))
    path = str(tmp_path / "f.bin")
    store.write(path, data)
    assert store.read(path) == data
    with pytest.raises(FileExistsError):
        store.write(path, b"other", create_only=True)
    assert store.read(path) == data


def test_gcs_create_only(store, gcs):
    store.write("gs://b/o", b"one", create_only=True)
    with pytest.raises(api_exceptions.PreconditionFailed):
        store.write("gs://b/o", b"two", create_only=True)
    store.write("gs://b/o", b"three", metadata={"k": "v"})
    assert store.read("gs://b/o") == b"three"
    assert gcs.objects[("b", "o")]["metadata"] == {"k": "v"}
