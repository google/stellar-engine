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

"""Fail-closed redaction of credentials and, optionally, user emails.

Credential-shaped values (OAuth tokens, bearer headers, JWTs, API keys,
private keys) are always replaced, whatever `--redact` says. With
`--redact`, human email addresses are also replaced with a keyed hash,
`user-<hmac>@<domain>`. The key is random per run and never written, so a
hash cannot be reversed by hashing guessed addresses, yet one address maps
to one hash throughout a report. Service accounts and groups stay, because
reviewers need them to act on a finding.

`verify` scans the final text again and raises when anything that should
be gone is still there, so a redaction bug stops the output instead of
leaking it.
"""

import hashlib
import hmac
import re
import secrets
from typing import Any

REDACTED = "[REDACTED]"
_SECRET_KEY = re.compile(
    r"(?i)(?:^|_)(?:access_?token|refresh_?token|id_?token|token|secret|"
    r"client_?secret|password|passwd|private_?key(?:_?id)?|api_?key|"
    r"authorization|credentials?)$"
)
_SECRET_PATTERNS = (
    re.compile(
        r"-----BEGIN [A-Z ]*PRIVATE KEY-----.*?"
        r"-----END [A-Z ]*PRIVATE KEY-----",
        re.DOTALL,
    ),
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"\bya29\.[0-9A-Za-z_\-.]+"),
    re.compile(r"\b1//[0-9A-Za-z_\-]{20,}"),
    re.compile(r"\bAIza[0-9A-Za-z_\-]{35}"),
    re.compile(r"(?i)\bbearer\s+[A-Za-z0-9._\-~+/]+=*"),
    re.compile(r"\beyJ[A-Za-z0-9_\-]+\.eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+"),
)
_EMAIL = re.compile(
    r"(?P<prefix>(?:(?<![A-Za-z0-9._%+-])(?:deleted:)?group:|"
    r"(?<=principalSet://goog)/group/))?"
    r"(?P<local>[A-Za-z0-9._%+\-]+)@(?P<domain>[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)+)"
)
_HASHED_LOCAL = re.compile(r"^user-[0-9a-f]{12}$")
_KEPT_DOMAINS = (".gserviceaccount.com",)


class RedactionError(Exception):
    """Raised when redaction fails or leaves a credential or email."""


def _kept(match: re.Match[str]) -> bool:
    domain = match.group("domain").lower()
    if match.group("prefix"):
        return True
    if any(domain.endswith(suffix) for suffix in _KEPT_DOMAINS):
        return True
    return bool(_HASHED_LOCAL.fullmatch(match.group("local")))


class Redactor:
    """Replaces credentials and, when asked, human email addresses."""

    def __init__(self, emails: bool, key: bytes | None = None) -> None:
        """Initializes the redactor.

        Args:
            emails: Whether to hash human email addresses.
            key: HMAC key; random when None. Tests pass a fixed key.
        """
        self.emails = emails
        self._key = key if key is not None else secrets.token_bytes(32)

    def _hash(self, match: re.Match[str]) -> str:
        if _kept(match):
            return match.group(0)
        address = f"{match.group('local')}@{match.group('domain')}".lower()
        digest = hmac.new(self._key, address.encode(), hashlib.sha256)
        return f"user-{digest.hexdigest()[:12]}@{match.group('domain').lower()}"

    def text(self, value: str) -> str:
        """Returns `value` with credentials and, if enabled, emails hashed."""
        for pattern in _SECRET_PATTERNS:
            value = pattern.sub(REDACTED, value)
        if self.emails:
            value = _EMAIL.sub(self._hash, value)
        return value

    def apply(self, value: Any, key: str = "") -> Any:
        """Returns a redacted deep copy of a JSON-ready value.

        Args:
            value: Dicts, lists, strings, numbers, booleans, or None.
            key: Name of the field that holds `value`, which decides
                whether a string is a credential by name.

        Raises:
            RedactionError: For a value that is not JSON-ready.
        """
        if isinstance(value, dict):
            return {
                self.text(str(k)): self.apply(v, str(k))
                for k, v in value.items()
            }
        if isinstance(value, list | tuple):
            return [self.apply(item, key) for item in value]
        if isinstance(value, str):
            if value and _SECRET_KEY.search(key):
                return REDACTED
            return self.text(value)
        if value is None or isinstance(value, bool | int | float):
            return value
        raise RedactionError(
            f"Cannot redact a {type(value).__name__} value in {key or 'root'}."
        )

    def verify(self, text: str) -> None:
        """Raises `RedactionError` if `text` still holds what must be gone."""
        for pattern in _SECRET_PATTERNS:
            if pattern.search(text):
                raise RedactionError(
                    "A credential-shaped value survived redaction; refusing "
                    "to print or write the report."
                )
        if self.emails:
            for match in _EMAIL.finditer(text):
                if not _kept(match):
                    raise RedactionError(
                        "An email address survived redaction; refusing to "
                        "print or write the report."
                    )
