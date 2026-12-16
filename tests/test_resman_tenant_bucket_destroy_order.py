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

"""Checks that Stage 1 can destroy the tenant self IaC buckets.

Terraform destroys a resource before the resources it depends on, so the
tenant IaC buckets must depend on the project-level teardown grant that keeps
resman's access after the bucket IAM is gone. terraform test cannot assert
depends_on, so these checks guard it in the source. The grant contents are
covered by fast/stages-aw/1-resman/tests/tfstate_lockdown.tftest.hcl.
"""

import pathlib
import re
import unittest

_STAGE_DIR = (
    pathlib.Path(__file__).resolve().parents[1] / "fast/stages-aw/1-resman"
)
_GRANT = "google_project_iam_member.tenant_self_iac_bucket_teardown"


def _module_block(text, name):
    """Returns the top-level module block with the given name."""
    match = re.search(rf'\nmodule "{re.escape(name)}" \{{[\s\S]*?\n\}}', text)
    if match is None:
        raise AssertionError(f"Module not found: {name}")
    return match.group(0)


class TestResmanTenantBucketDestroyOrder(unittest.TestCase):
    def setUp(self):
        self.tenants_tf = (_STAGE_DIR / "branch-tenants.tf").read_text(
            encoding="utf-8"
        )

    def test_tenant_iac_buckets_depend_on_teardown_grant(self):
        for name in (
            "tenant-self-iac-gcs-outputs",
            "tenant-self-iac-gcs-states",
        ):
            with self.subTest(module=name):
                block = _module_block(self.tenants_tf, name)
                match = re.search(r"depends_on\s*=\s*\[([^\]]*)\]", block)
                self.assertIsNotNone(match, f"{name} has no depends_on")
                self.assertIn(_GRANT, match.group(1))

    def test_teardown_grant_does_not_reference_the_buckets(self):
        # A reference to the bucket modules would create a dependency cycle.
        match = re.search(
            r'\nresource "google_project_iam_member" '
            r'"tenant_self_iac_bucket_teardown" \{[\s\S]*?\n\}',
            self.tenants_tf,
        )
        self.assertIsNotNone(match, "Teardown grant not found")
        self.assertNotIn("module.tenant-self-iac-gcs-", match.group(0))


if __name__ == "__main__":
    unittest.main()
