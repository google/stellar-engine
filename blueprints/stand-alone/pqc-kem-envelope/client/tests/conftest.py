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

"""Shared fixtures for the client tests."""

import pytest

import fakes
from pqc_kem_envelope import storage as storage_lib


@pytest.fixture
def fake_kms() -> fakes.FakeKms:
    return fakes.FakeKms()


@pytest.fixture
def gcs() -> fakes.FakeGcsClient:
    return fakes.FakeGcsClient()


@pytest.fixture
def store(gcs: fakes.FakeGcsClient) -> storage_lib.Storage:
    return storage_lib.Storage(lambda: gcs)
