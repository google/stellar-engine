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

"""The two Cloud KMS calls the client needs, behind a small interface.

Tests replace KeyEncapsulationService with an in-memory fake, so no test
reaches the network.

The generated google.cloud.kms_v1 transports log every request and response
payload at DEBUG level, and a DecapsulateResponse payload carries the shared
secret. CloudKms therefore refuses to start when GOOGLE_SDK_PYTHON_LOGGING_SCOPE
turns that logging on, and holds the google.cloud.kms_v1 loggers at WARNING
with a filter that drops anything quieter.
"""

import logging
import os
from typing import Any, Protocol

from google.cloud import kms
import google_crc32c

from pqc_kem_envelope import profiles
from pqc_kem_envelope.profiles import Profile

KMS_LOGGER = "google.cloud.kms_v1"
LOGGING_SCOPE_ENV = "GOOGLE_SDK_PYTHON_LOGGING_SCOPE"


class KmsIntegrityError(Exception):
    """A Cloud KMS response failed its CRC32C integrity check."""


class UnsafeLoggingError(Exception):
    """Client library logging would write Cloud KMS payloads."""


class AlgorithmMismatchError(ValueError):
    """The key version does not use the algorithm of the expected profile."""


class _DropBelowWarning(logging.Filter):
    """Drops DEBUG and INFO records, which can carry RPC payloads."""

    def filter(self, record: logging.LogRecord) -> bool:
        return record.levelno >= logging.WARNING


_FILTER = _DropBelowWarning()


def _scope_covers_kms(scope: str) -> bool:
    """Reports whether a logger name is an ancestor or child of kms_v1."""
    scope = scope.strip()
    if not scope:
        return False
    return (
        scope == KMS_LOGGER
        or KMS_LOGGER.startswith(scope + ".")
        or scope.startswith(KMS_LOGGER + ".")
    )


def check_logging_scope(environ: Any = None) -> None:
    """Refuses a GOOGLE_SDK_PYTHON_LOGGING_SCOPE that covers kms_v1.

    google-api-core reads the variable when the first client is created and
    sets the named logger to DEBUG with its own handler, which would print
    the shared secret of every decapsulate call.

    Raises:
      UnsafeLoggingError: The scope names google, google.cloud,
        google.cloud.kms_v1 or a logger below it.
    """
    environ = os.environ if environ is None else environ
    value = environ.get(LOGGING_SCOPE_ENV, "")
    if any(_scope_covers_kms(scope) for scope in value.split(",")):
        raise UnsafeLoggingError(
            f"{LOGGING_SCOPE_ENV}={value!r} enables payload logging for "
            f"{KMS_LOGGER}, which would log decapsulated shared secrets; "
            "unset it or narrow it to another library"
        )


def quiet_kms_loggers() -> None:
    """Holds every google.cloud.kms_v1 logger at WARNING or above.

    Raising the level stops the transports from building payload log
    records. The filter drops quieter records even if other code lowers the
    level later.
    """
    names = [KMS_LOGGER] + [
        name
        for name in list(logging.Logger.manager.loggerDict)
        if name.startswith(KMS_LOGGER + ".")
    ]
    for name in names:
        logger = logging.getLogger(name)
        if logger.level < logging.WARNING:
            logger.setLevel(logging.WARNING)
        if _FILTER not in logger.filters:
            logger.addFilter(_FILTER)


class KeyEncapsulationService(Protocol):
    """Fetches KEM public keys and decapsulates ciphertexts."""

    def get_public_key(self, key_version: str, profile: Profile) -> bytes:
        """Returns the raw public key of a crypto key version.

        Raises:
          AlgorithmMismatchError: The key version does not use the
            profile's Cloud KMS algorithm.
        """
        ...

    def decapsulate(self, key_version: str, ciphertext: bytes) -> bytes:
        """Returns the shared secret that a ciphertext encapsulates."""
        ...


def _crc32c(data: bytes) -> int:
    return google_crc32c.value(data)


def _check_name(
    returned: str, requested: str, *, may_be_empty: bool = False
) -> None:
    """Checks that Cloud KMS answered for the key version it was asked for.

    Cloud KMS leaves ``name`` empty in DecapsulateResponse (measured
    2026-12-07 over REST and gRPC), so decapsulate passes may_be_empty; a
    non-empty name must still match.
    """
    if may_be_empty and not returned:
        return
    if returned != requested:
        raise ValueError(
            f"Cloud KMS answered for {returned!r}, not the requested "
            f"key version {requested}"
        )


class CloudKms:
    """KeyEncapsulationService backed by the Cloud KMS API.

    Every request and response carries a CRC32C checksum, as the Cloud KMS
    data integrity guidelines recommend.
    """

    def __init__(self, client: Any = None):
        """Creates the service.

        Args:
          client: A google.cloud.kms.KeyManagementServiceClient. Defaults to
            a client that uses Application Default Credentials.
        """
        check_logging_scope()
        quiet_kms_loggers()
        self._client = client or kms.KeyManagementServiceClient()
        # Creating the first client runs google-api-core logging setup, so
        # check the loggers again afterwards.
        quiet_kms_loggers()

    def get_public_key(self, key_version: str, profile: Profile) -> bytes:
        """Returns the raw public key of a key version of the profile.

        The request asks for the profile's raw format: NIST_PQC, the
        1568-byte FIPS 203 encapsulation key, for ML_KEM_1024, and
        XWING_RAW_BYTES, 1216 bytes, for KEM_XWING. The response's algorithm
        must be the profile's.

        Raises:
          AlgorithmMismatchError: Cloud KMS reports another algorithm.
        """
        response = self._client.get_public_key(
            request={
                "name": key_version,
                "public_key_format": kms.PublicKey.PublicKeyFormat[
                    profile.kms_public_key_format
                ],
            }
        )
        _check_name(response.name, key_version)
        algorithm = kms.CryptoKeyVersion.CryptoKeyVersionAlgorithm
        if response.algorithm != algorithm[profile.kms_algorithm]:
            raise AlgorithmMismatchError(
                f"{key_version} uses {response.algorithm.name}, not "
                f"{profile.kms_algorithm} that profile {profile.name} needs"
            )
        data = bytes(response.public_key.data)
        if _crc32c(data) != response.public_key.crc32c_checksum:
            raise KmsIntegrityError("public key failed its CRC32C check")
        if len(data) != profile.public_key_size:
            raise ValueError(
                f"{key_version} returned a {len(data)}-byte public key"
            )
        return data

    def decapsulate(self, key_version: str, ciphertext: bytes) -> bytes:
        """Asks Cloud KMS to decapsulate a ciphertext."""
        quiet_kms_loggers()
        response = self._client.decapsulate(
            request={
                "name": key_version,
                "ciphertext": ciphertext,
                "ciphertext_crc32c": _crc32c(ciphertext),
            }
        )
        _check_name(response.name, key_version, may_be_empty=True)
        if not response.verified_ciphertext_crc32c:
            raise KmsIntegrityError("ciphertext CRC32C was not verified")
        shared_secret = bytes(response.shared_secret)
        if _crc32c(shared_secret) != response.shared_secret_crc32c:
            raise KmsIntegrityError("shared secret failed its CRC32C check")
        if len(shared_secret) != profiles.SHARED_SECRET_SIZE:
            raise ValueError("Cloud KMS returned a shared secret of bad size")
        return shared_secret
