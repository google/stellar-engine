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

"""Checks third-party GitLab blueprint disk wiring."""

import pathlib
import re
import unittest

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_BLUEPRINT_DIR = _REPO_ROOT / "blueprints/third-party-solutions/gitlab"


def _block(text, header):
    """Returns the top-level block that starts with header."""
    match = re.search(re.escape(header) + r"\s*\{[\s\S]*?\n\}", text)
    if match is None:
        raise AssertionError(f"Block not found: {header}")
    return match.group(0)


class TestThirdPartyGitlab(unittest.TestCase):
    def setUp(self):
        self.gitlab_tf = (_BLUEPRINT_DIR / "gitlab.tf").read_text(
            encoding="utf-8"
        )

    def test_gitlab_instance_wires_attached_disks_from_local(self):
        locals_block = _block(self.gitlab_tf, "locals")
        self.assertRegex(
            locals_block,
            r"\bgitlab_attached_disks\s*=\s*\{[\s\S]*?"
            r"\btype\s*=\s*var\.gitlab_instance_config\.data_disk\.type\b",
        )
        instance_block = _block(self.gitlab_tf, 'module "gitlab-instance"')
        self.assertRegex(
            instance_block,
            r"\n  attached_disks\s*=\s*local\.gitlab_attached_disks\n",
        )


if __name__ == "__main__":
    unittest.main()
