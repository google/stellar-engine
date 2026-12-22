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

"""CloudKms request shapes and integrity checks, with a fake API client."""

import base64
import logging
from typing import Any

from google.cloud import kms as kms_api
from google.cloud.kms_v1.services.key_management_service.transports import (
    grpc as kms_grpc,
)
import google_crc32c
import pytest

import fakes
from pqc_kem_envelope import kms
from pqc_kem_envelope import mlkem1024
from pqc_kem_envelope import profiles
from pqc_kem_envelope import xwing

ALGORITHM = kms_api.CryptoKeyVersion.CryptoKeyVersionAlgorithm
FORMAT = kms_api.PublicKey.PublicKeyFormat
PUBLIC_KEY = xwing.public_key_from_seed(fakes.SEED)
CNSA2_PUBLIC_KEY = mlkem1024.public_key_from_seed(fakes.MLKEM1024_SEED)
XWING = profiles.XWING
CNSA2 = profiles.CNSA2
CIPHERTEXT = bytes(range(256)) * 4 + bytes(96)
SECRET = bytes(range(32))


class FakeKmsClient:
    def __init__(self, public_key=None, decapsulate=None):
        self.requests = []
        self._public_key = public_key
        self._decapsulate = decapsulate

    def get_public_key(self, request):
        self.requests.append(request)
        return self._public_key

    def decapsulate(self, request):
        self.requests.append(request)
        return self._decapsulate


def _public_key(
    data=PUBLIC_KEY,
    algorithm=ALGORITHM.KEM_XWING,
    crc=None,
    name=fakes.KEY_VERSION,
):
    return kms_api.PublicKey(
        name=name,
        algorithm=algorithm,
        public_key=kms_api.ChecksummedData(
            data=data,
            crc32c_checksum=google_crc32c.value(data) if crc is None else crc,
        ),
    )


def _decapsulated(
    secret=SECRET, verified=True, crc=None, name=fakes.KEY_VERSION
):
    return kms_api.DecapsulateResponse(
        name=name,
        shared_secret=secret,
        shared_secret_crc32c=google_crc32c.value(secret)
        if crc is None
        else crc,
        verified_ciphertext_crc32c=verified,
    )


def test_get_public_key_requests_raw_xwing_bytes():
    client = FakeKmsClient(public_key=_public_key())
    service = kms.CloudKms(client)
    assert service.get_public_key(fakes.KEY_VERSION, XWING) == PUBLIC_KEY
    assert client.requests == [
        {
            "name": fakes.KEY_VERSION,
            "public_key_format": FORMAT.XWING_RAW_BYTES,
        }
    ]


def test_get_public_key_requests_nist_pqc_for_cnsa2():
    client = FakeKmsClient(
        public_key=_public_key(
            data=CNSA2_PUBLIC_KEY, algorithm=ALGORITHM.ML_KEM_1024
        )
    )
    service = kms.CloudKms(client)
    assert service.get_public_key(fakes.KEY_VERSION, CNSA2) == CNSA2_PUBLIC_KEY
    assert client.requests == [
        {"name": fakes.KEY_VERSION, "public_key_format": FORMAT.NIST_PQC}
    ]


@pytest.mark.parametrize(
    ("profile", "algorithm"),
    [
        (XWING, ALGORITHM.ML_KEM_768),
        (XWING, ALGORITHM.ML_KEM_1024),
        (CNSA2, ALGORITHM.ML_KEM_768),
        (CNSA2, ALGORITHM.KEM_XWING),
    ],
)
def test_get_public_key_rejects_other_algorithms(profile, algorithm):
    # The right size for the profile, so only the algorithm check can fail.
    data = PUBLIC_KEY if profile == XWING else CNSA2_PUBLIC_KEY
    client = FakeKmsClient(
        public_key=_public_key(data=data, algorithm=algorithm)
    )
    with pytest.raises(
        kms.AlgorithmMismatchError, match=f"not {profile.kms_algorithm}"
    ):
        kms.CloudKms(client).get_public_key(fakes.KEY_VERSION, profile)


def test_get_public_key_checks_crc32c():
    client = FakeKmsClient(public_key=_public_key(crc=1))
    with pytest.raises(kms.KmsIntegrityError):
        kms.CloudKms(client).get_public_key(fakes.KEY_VERSION, XWING)


def test_get_public_key_checks_length():
    client = FakeKmsClient(public_key=_public_key(data=PUBLIC_KEY[:1184]))
    with pytest.raises(ValueError, match="1184-byte"):
        kms.CloudKms(client).get_public_key(fakes.KEY_VERSION, XWING)


def test_get_public_key_checks_cnsa2_length():
    client = FakeKmsClient(
        public_key=_public_key(
            data=CNSA2_PUBLIC_KEY[:1184], algorithm=ALGORITHM.ML_KEM_1024
        )
    )
    with pytest.raises(ValueError, match="1184-byte"):
        kms.CloudKms(client).get_public_key(fakes.KEY_VERSION, CNSA2)


def test_decapsulate_sends_checksum_and_returns_secret():
    client = FakeKmsClient(decapsulate=_decapsulated())
    service = kms.CloudKms(client)
    assert service.decapsulate(fakes.KEY_VERSION, CIPHERTEXT) == SECRET
    assert client.requests == [
        {
            "name": fakes.KEY_VERSION,
            "ciphertext": CIPHERTEXT,
            "ciphertext_crc32c": google_crc32c.value(CIPHERTEXT),
        }
    ]


@pytest.mark.parametrize(
    "response",
    [_decapsulated(verified=False), _decapsulated(crc=1)],
    ids=["ciphertext-not-verified", "secret-crc-mismatch"],
)
def test_decapsulate_integrity_failures(response):
    client = FakeKmsClient(decapsulate=response)
    with pytest.raises(kms.KmsIntegrityError):
        kms.CloudKms(client).decapsulate(fakes.KEY_VERSION, CIPHERTEXT)


def test_decapsulate_rejects_short_secret():
    client = FakeKmsClient(decapsulate=_decapsulated(secret=SECRET[:16]))
    with pytest.raises(ValueError, match="bad size"):
        kms.CloudKms(client).decapsulate(fakes.KEY_VERSION, CIPHERTEXT)


OTHER_VERSION = fakes.KEY_VERSION[:-1] + "2"


@pytest.mark.parametrize("name", ["", OTHER_VERSION])
def test_get_public_key_checks_returned_name(name):
    client = FakeKmsClient(public_key=_public_key(name=name))
    with pytest.raises(ValueError, match="not the requested key version"):
        kms.CloudKms(client).get_public_key(fakes.KEY_VERSION, XWING)


def test_decapsulate_rejects_other_returned_name():
    client = FakeKmsClient(decapsulate=_decapsulated(name=OTHER_VERSION))
    with pytest.raises(ValueError, match="not the requested key version"):
        kms.CloudKms(client).decapsulate(fakes.KEY_VERSION, CIPHERTEXT)


def test_decapsulate_accepts_empty_returned_name():
    # Cloud KMS leaves DecapsulateResponse.name empty (measured 2026-12-07).
    client = FakeKmsClient(decapsulate=_decapsulated(name=""))
    assert (
        kms.CloudKms(client).decapsulate(fakes.KEY_VERSION, CIPHERTEXT)
        == SECRET
    )


@pytest.fixture
def kms_loggers():
    """Restores the kms_v1 logger levels and filters after a test."""
    names = [kms.KMS_LOGGER] + [
        name
        for name in logging.Logger.manager.loggerDict
        if name.startswith(kms.KMS_LOGGER + ".")
    ]
    saved = {
        name: (
            logging.getLogger(name).level,
            list(logging.getLogger(name).filters),
        )
        for name in names
    }
    yield
    for name, (level, filters) in saved.items():
        logger = logging.getLogger(name)
        logger.setLevel(level)
        logger.filters = filters


@pytest.mark.parametrize(
    "scope",
    [
        "google",
        "google.cloud",
        "google.cloud.kms_v1",
        "google.cloud.kms_v1.services.key_management_service.transports.grpc",
        " google.cloud ",
        "google.cloud.storage,google",
    ],
)
def test_refuses_logging_scope_that_covers_kms(monkeypatch, scope):
    monkeypatch.setenv(kms.LOGGING_SCOPE_ENV, scope)
    with pytest.raises(kms.UnsafeLoggingError, match="shared secrets"):
        kms.CloudKms(FakeKmsClient())


@pytest.mark.parametrize(
    "scope", ["", "google.cloud.storage", "google.cloud.kms", "googleapis"]
)
def test_accepts_logging_scope_elsewhere(monkeypatch, kms_loggers, scope):
    del kms_loggers
    monkeypatch.setenv(kms.LOGGING_SCOPE_ENV, scope)
    kms.CloudKms(FakeKmsClient())


class _Capture(logging.Handler):
    def __init__(self):
        super().__init__(logging.DEBUG)
        self.records = []

    def emit(self, record):
        self.records.append(record)


class _Outcome:
    def __init__(self, result):
        self._result = result

    def result(self):
        return self._result

    def trailing_metadata(self):
        return None


class _CallDetails:
    method = "/google.cloud.kms.v1.KeyManagementService/Decapsulate"
    metadata = ()


def _intercept_decapsulate():
    """Runs the generated gRPC logging interceptor on a decapsulate call."""
    request = kms_api.DecapsulateRequest(
        name=fakes.KEY_VERSION, ciphertext=CIPHERTEXT
    )
    # The generated interceptor is typed for real gRPC objects.
    interceptor: Any = kms_grpc._LoggingClientInterceptor()
    interceptor.intercept_unary_unary(
        lambda details, req: _Outcome(_decapsulated()),
        _CallDetails(),
        request,
    )


def test_debug_logging_cannot_capture_shared_secret(monkeypatch, kms_loggers):
    del kms_loggers
    monkeypatch.delenv(kms.LOGGING_SCOPE_ENV, raising=False)
    transport = logging.getLogger(kms_grpc.__name__)
    capture = _Capture()
    transport.addHandler(capture)
    try:
        # Without the client's guard, DEBUG logging writes the shared
        # secret. Earlier tests may have installed the guard already.
        transport.filters.clear()
        transport.setLevel(logging.DEBUG)
        _intercept_decapsulate()
        leaked = repr([vars(record) for record in capture.records])
        assert base64.b64encode(SECRET).decode() in leaked

        capture.records.clear()
        kms.CloudKms(FakeKmsClient())
        assert not transport.isEnabledFor(logging.DEBUG)
        _intercept_decapsulate()
        # Other code lowering the level again still logs nothing.
        transport.setLevel(logging.DEBUG)
        _intercept_decapsulate()
        assert capture.records == []
    finally:
        transport.removeHandler(capture)
