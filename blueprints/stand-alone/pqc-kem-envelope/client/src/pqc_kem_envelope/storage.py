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

"""Byte-exact reads and writes for local files and gs:// objects."""

from collections.abc import Callable, Mapping
import pathlib
from typing import Any

from google.cloud import storage

GCS_SCHEME = "gs://"
# Storage reports the sealed size; this records the size callers expect.
# Both profiles use this key, which keeps its original pcv1 name.
PLAINTEXT_LENGTH_METADATA = "pcv1-plaintext-length"


def parse_gcs_uri(location: str) -> tuple[str, str] | None:
    """Returns (bucket, object name) for a gs:// URI, or None for a path."""
    if not location.startswith(GCS_SCHEME):
        return None
    bucket, _, name = location[len(GCS_SCHEME) :].partition("/")
    if not bucket or not name:
        raise ValueError(f"expected gs://BUCKET/OBJECT, got {location!r}")
    return bucket, name


def _default_gcs_client() -> Any:
    return storage.Client()


class Storage:
    """Reads and writes whole objects as bytes, never as text."""

    def __init__(self, gcs_client_factory: Callable[[], Any] | None = None):
        """Creates the storage helper.

        Args:
          gcs_client_factory: Returns a google.cloud.storage.Client. Called
            once, on first gs:// access.
        """
        self._gcs_client_factory = gcs_client_factory or _default_gcs_client
        self._gcs_client = None

    def _blob(self, bucket: str, name: str) -> Any:
        if self._gcs_client is None:
            self._gcs_client = self._gcs_client_factory()
        return self._gcs_client.bucket(bucket).blob(name)

    def read(self, location: str) -> bytes:
        """Returns the content of a local file or a gs:// object."""
        gcs = parse_gcs_uri(location)
        if gcs is None:
            return pathlib.Path(location).read_bytes()
        return self._blob(*gcs).download_as_bytes()

    def read_with_metadata(
        self, location: str
    ) -> tuple[bytes, Mapping[str, str] | None]:
        """Returns the content and the custom metadata of a location.

        Local files have no custom metadata, so the second value is None.
        """
        gcs = parse_gcs_uri(location)
        if gcs is None:
            return pathlib.Path(location).read_bytes(), None
        bucket, name = gcs
        if self._gcs_client is None:
            self._gcs_client = self._gcs_client_factory()
        # get_blob fetches the metadata of one generation. The precondition
        # makes the download fail rather than read a newer generation.
        blob = self._gcs_client.bucket(bucket).get_blob(name)
        if blob is None:
            raise FileNotFoundError(f"{location} does not exist")
        data = blob.download_as_bytes(if_generation_match=blob.generation)
        return data, dict(blob.metadata or {})

    def write(
        self,
        location: str,
        data: bytes,
        *,
        metadata: Mapping[str, str] | None = None,
        create_only: bool = False,
    ) -> None:
        """Writes data to a local file or a gs:// object.

        Args:
          location: A local path or a gs:// URI.
          data: The bytes to write.
          metadata: Custom metadata for gs:// objects. Ignored for files.
          create_only: Fail instead of replacing an existing object.
        """
        gcs = parse_gcs_uri(location)
        if gcs is None:
            with pathlib.Path(location).open(
                "xb" if create_only else "wb"
            ) as f:
                f.write(data)
            return
        blob = self._blob(*gcs)
        if metadata:
            blob.metadata = dict(metadata)
        blob.upload_from_string(
            data,
            content_type="application/octet-stream",
            if_generation_match=0 if create_only else None,
        )
