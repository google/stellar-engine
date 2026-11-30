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

import pathlib
import re
import unittest

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_SECURITY_DIR = _REPO_ROOT / "fast/stages-aw/3-security"


class TestStage3Security(unittest.TestCase):
    def test_tfvars_local_file_is_owner_only(self):
        """Verify only the owner can read the Stage 3 tfvars output file."""
        outputs_tf = (_SECURITY_DIR / "outputs.tf").read_text(encoding="utf-8")
        block = re.search(
            r'resource "local_file" "tfvars" \{\n(.*?)\n\}',
            outputs_tf,
            re.DOTALL,
        )
        self.assertIsNotNone(block)
        permissions = re.findall(
            r'^\s*file_permission\s*=\s*"([^"]*)"', block.group(1), re.MULTILINE
        )
        self.assertEqual(permissions, ["0600"])

    def test_tfvars_sample_leaves_kms_version_template_unset(self):
        """Verify Stage 3 sample tfvars leaves version_template unset."""
        sample = (_SECURITY_DIR / "terraform.tfvars.sample").read_text(
            encoding="utf-8"
        )
        uncommented = "\n".join(
            re.sub(r'#(?=(?:[^"]*"[^"]*")*[^"]*$).*$', "", line)
            for line in sample.splitlines()
        )
        self.assertRegex(uncommented, r"\bkms_keys\s*=\s*\{")
        self.assertRegex(uncommented, r"\bdefault\s*=\s*\{")
        self.assertNotRegex(uncommented, r"\bversion_template\b")
        self.assertNotRegex(uncommented, r"\bprotection_level\b")
        self.assertRegex(sample, r"(?m)^\s*#\s*version_template\s*=\s*\{")


if __name__ == "__main__":
    unittest.main()
