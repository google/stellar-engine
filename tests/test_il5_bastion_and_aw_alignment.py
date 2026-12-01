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

"""Verifies DoD IL5 bastion defaults and AW operations scope alignment."""

import os
import pathlib
import re
import unittest

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_BASTION_DIR = _REPO_ROOT / "blueprints/il5/bastion-pattern"
_FEDRAMP_BASTION_LINK = _REPO_ROOT / "blueprints/fedramp-high/bastion-pattern"
_AW_OPS_DOC = _REPO_ROOT / "docs/assured-workloads-operations.md"
_PREREQS_DOC = _REPO_ROOT / "docs/prerequisites.md"

_DOC_FILES = [
    _BASTION_DIR / "README.md",
    _AW_OPS_DOC,
]

_BOLD_COLON_BULLET_RE = re.compile(r"^\s*[-*]\s+\*\*[^*]+:\*\*")
_HEADING_RE = re.compile(r"^#{1,6}\s+(.*)$")
_INLINE_CODE_RE = re.compile(r"`[^`]+`")
_PROSE_DOUBLE_DASH_RE = re.compile(r"(?:^|\s)--(?:\s|$)")
_FIRST_PERSON_RE = re.compile(r"\b(?:I|we|my|our)\b", re.IGNORECASE)


def _strip_fenced_code_blocks(text):
    """Returns lines outside triple-backtick fenced blocks."""
    in_fence = False
    prose_lines = []
    for line in text.splitlines():
        if line.strip().startswith("```"):
            in_fence = not in_fence
            continue
        if not in_fence:
            prose_lines.append(line)
    return prose_lines


class TestIl5BastionAndAwAlignment(unittest.TestCase):
    def test_fedramp_bastion_symlink_intact(self):
        self.assertTrue(_FEDRAMP_BASTION_LINK.is_symlink())
        self.assertEqual(
            os.readlink(_FEDRAMP_BASTION_LINK), "../il5/bastion-pattern"
        )

    def test_bastion_access_mode_defaults_to_bcap(self):
        variables_tf = (_BASTION_DIR / "variables.tf").read_text(
            encoding="utf-8"
        )
        match = re.search(
            r'variable "access_mode"\s*\{[\s\S]*?\n\}', variables_tf
        )
        self.assertIsNotNone(match, "access_mode variable block missing.")
        block = match.group(0)
        self.assertRegex(block, r'default\s*=\s*"bcap"')
        self.assertIn('contains(["bcap", "iap"], var.access_mode)', block)

        sample = (_BASTION_DIR / "terraform.tfvars.sample").read_text(
            encoding="utf-8"
        )
        self.assertRegex(sample, r'access_mode\s*=\s*"bcap"')
        self.assertNotIn("35.235.240.0/20", sample)

        readme = (_BASTION_DIR / "README.md").read_text(encoding="utf-8")
        self.assertIn('access_mode = "bcap"', readme)
        self.assertIn('access_mode = "iap"', readme)
        self.assertIn(
            "not compliant with Assured Workloads Data Boundary", readme
        )

    def test_aw_operations_documents_il5_scope_and_vertex_footgun(self):
        text = _AW_OPS_DOC.read_text(encoding="utf-8")
        self.assertIn("IL5 administrative access and service scope", text)
        self.assertIn("Identity-Aware Proxy for TCP forwarding", text)
        self.assertIn("Cloud Shell", text)
        self.assertIn("Cloud IDS", text)
        self.assertIn("Firewall Insights", text)
        self.assertIn("metadataStores/default", text)
        self.assertIn("us-central1", text)
        self.assertIn("gcp.restrictNonCmekServices", text)
        self.assertIn("google_vertex_ai_metadata_store", text)
        self.assertIn("Service and sub-feature caveats", text)
        self.assertIn("Native backup alternatives", text)
        self.assertIn("google_compute_resource_policy", text)
        self.assertIn("backupdr.googleapis.com", text)
        self.assertIn("gkebackup.googleapis.com", text)
        self.assertIn("CP-9", text)

    def test_prerequisites_documents_tls_proxy_and_ca_guidance(self):
        text = _PREREQS_DOC.read_text(encoding="utf-8")
        section = "## Corporate proxy and custom CA"
        self.assertIn(section, text)
        self.assertIn("CLOUDSDK_CORE_CUSTOM_CA_CERTS_FILE", text)
        self.assertIn("SSL_CERT_FILE", text)
        self.assertIn("REQUESTS_CA_BUNDLE", text)
        self.assertIn("VERIFY_X509_STRICT", text)
        self.assertIn("Authority Key Identifier", text)
        self.assertIn("disable_ssl_validation", text)

        added = text[text.index(section) :]
        for idx, line in enumerate(_strip_fenced_code_blocks(added), start=1):
            self.assertNotIn("\u2014", line, f"Em-dash at line {idx}.")
            self.assertNotIn("...", line, f"Ellipsis at line {idx}.")
            self.assertIsNone(
                _BOLD_COLON_BULLET_RE.match(line),
                f"Bold colon bullet at line {idx}: {line}",
            )
            heading = _HEADING_RE.match(line)
            if heading:
                heading_text = heading.group(1)
                self.assertNotIn("`", heading_text)
                self.assertNotIn("&", heading_text)
            prose_no_code = _INLINE_CODE_RE.sub("", line)
            self.assertIsNone(
                _PROSE_DOUBLE_DASH_RE.search(prose_no_code),
                f"Prose double-dash at line {idx}: {line}",
            )
            self.assertIsNone(
                _FIRST_PERSON_RE.search(prose_no_code),
                f"First-person pronoun at line {idx}: {line}",
            )

    def test_touched_docs_follow_prose_hygiene(self):
        for path in _DOC_FILES:
            rel = path.relative_to(_REPO_ROOT)
            prose_lines = _strip_fenced_code_blocks(
                path.read_text(encoding="utf-8")
            )
            for idx, line in enumerate(prose_lines, start=1):
                self.assertNotIn(
                    "\u2014", line, f"Em-dash found in {rel} line {idx}."
                )
                self.assertNotIn(
                    "...", line, f"Ellipsis found in {rel} line {idx}."
                )
                self.assertIsNone(
                    _BOLD_COLON_BULLET_RE.match(line),
                    f"Bold colon bullet in {rel} line {idx}: {line}",
                )
                heading = _HEADING_RE.match(line)
                if heading:
                    heading_text = heading.group(1)
                    self.assertNotIn(
                        "`", heading_text, f"Backtick in heading in {rel}."
                    )
                    self.assertNotIn(
                        "&", heading_text, f"Ampersand in heading in {rel}."
                    )
                prose_no_code = _INLINE_CODE_RE.sub("", line)
                self.assertIsNone(
                    _PROSE_DOUBLE_DASH_RE.search(prose_no_code),
                    f"Prose double-dash in {rel} line {idx}: {line}",
                )
                self.assertIsNone(
                    _FIRST_PERSON_RE.search(prose_no_code),
                    f"First-person pronoun in {rel} line {idx}: {line}",
                )


if __name__ == "__main__":
    unittest.main()
