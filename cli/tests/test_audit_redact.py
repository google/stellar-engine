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

"""Tests for fail-closed redaction of audit output."""

import pytest

from stellar_engine.audit import redact

KEY = b"k" * 32
# Built from parts so the test file holds no literal credential shapes.
TOKEN = "ya29" + ".a0AfH6SMBexample"
API_KEY = "AIza" + "S" * 35
JWT = "eyJ" + "hbGciOiJSUzI1NiJ9" + ".eyJ" + "zdWIiOiIxIn0" + ".sig_nature"
PEM = "-----BEGIN " + "PRIVATE KEY-----\nMIIEvQ\n-----END " + "PRIVATE KEY-----"


@pytest.mark.parametrize(
    "secret",
    [TOKEN, API_KEY, JWT, PEM, "Bearer abc.def", "1//" + "x" * 30],
)
def test_credentials_are_always_redacted(secret):
    redactor = redact.Redactor(emails=False, key=KEY)
    redacted = redactor.apply({"message": f"value {secret} end"})
    assert redacted == {"message": f"value {redact.REDACTED} end"}


@pytest.mark.parametrize(
    "key", ["token", "access_token", "client_secret", "private_key", "apiKey"]
)
def test_credential_fields_are_redacted_by_name(key):
    redactor = redact.Redactor(emails=False, key=KEY)
    assert redactor.apply({key: "anything"}) == {key: redact.REDACTED}


def test_ordinary_fields_are_kept():
    redactor = redact.Redactor(emails=False, key=KEY)
    document = {"tokens_used": 3, "issuer_uri": "https://issuer", "ok": True}
    assert redactor.apply(document) == document


def test_emails_are_hashed_consistently_and_kept_for_robots_and_groups():
    redactor = redact.Redactor(emails=True, key=KEY)
    text = redactor.text(
        "user:alice@example.com principal://goog/subject/Alice@Example.com "
        "group:admins@example.com principalSet://goog/group/ops@example.com "
        "ci@prj.iam.gserviceaccount.com"
    )
    hashed = [word for word in text.split() if "user-" in word]
    assert len(hashed) == 2
    assert hashed[0].removeprefix("user:") == hashed[1].rpartition("/")[2]
    assert "alice" not in text.lower()
    assert "group:admins@example.com" in text
    assert "/group/ops@example.com" in text
    assert "ci@prj.iam.gserviceaccount.com" in text
    redactor.verify(text)


def test_hash_depends_on_the_key():
    first = redact.Redactor(emails=True, key=KEY).text("a@example.com")
    second = redact.Redactor(emails=True, key=b"z" * 32).text("a@example.com")
    assert first != second
    assert first.endswith("@example.com")


def test_emails_are_kept_without_redact():
    redactor = redact.Redactor(emails=False, key=KEY)
    assert redactor.text("bob@example.com") == "bob@example.com"
    redactor.verify("bob@example.com")


def test_verify_fails_closed():
    with pytest.raises(redact.RedactionError, match="credential"):
        redact.Redactor(emails=False, key=KEY).verify(f"x {TOKEN}")
    with pytest.raises(redact.RedactionError, match="email"):
        redact.Redactor(emails=True, key=KEY).verify("bob@example.com")


def test_apply_refuses_unknown_types():
    with pytest.raises(redact.RedactionError, match="object"):
        redact.Redactor(emails=True, key=KEY).apply({"x": object()})


def test_apply_redacts_keys_and_nested_lists():
    redactor = redact.Redactor(emails=True, key=KEY)
    redacted = redactor.apply({"bob@example.com": [{"note": API_KEY}]})
    (key,) = redacted
    assert key.startswith("user-")
    assert redacted[key] == [{"note": redact.REDACTED}]


def test_group_prefix_requires_left_boundary():
    redactor = redact.Redactor(emails=True, key=KEY)
    text = redactor.text(
        "subgroup:alice@example.com foo/group/bob@example.com "
        "group:admins@example.com deleted:group:old@example.com "
        "principalSet://goog/group/ops@example.com"
    )
    assert "alice@example.com" not in text
    assert "bob@example.com" not in text
    assert "group:admins@example.com" in text
    assert "deleted:group:old@example.com" in text
    assert "principalSet://goog/group/ops@example.com" in text
    redactor.verify(text)
    with pytest.raises(redact.RedactionError, match="email"):
        redactor.verify("subgroup:alice@example.com")
    with pytest.raises(redact.RedactionError, match="email"):
        redactor.verify("foo/group/alice@example.com")
