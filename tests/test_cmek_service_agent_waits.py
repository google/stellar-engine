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

"""Checks CMEK service-agent propagation dependency ordering in blueprints."""

import pathlib
import re
import unittest

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_FRH_DIR = _REPO_ROOT / "blueprints/fedramp-high"


def _top_block(text, header):
    """Returns the top-level HCL block that starts with header."""
    match = re.search(re.escape(header) + r"\s*\{[\s\S]*?\n\}", text)
    if match is None:
        raise AssertionError(f"Block not found: {header}")
    return match.group(0)


class TestCmekServiceAgentWaits(unittest.TestCase):
    def test_bigtable_waits_for_service_agent_propagation_and_kms_grants(self):
        main_tf = (_FRH_DIR / "bigtable/main.tf").read_text(encoding="utf-8")
        agent = _top_block(
            main_tf, 'resource "google_project_service_identity" "bigtable_sa"'
        )
        self.assertRegex(
            agent, r"depends_on\s*=\s*\[google_project_service\.bigtable_api\]"
        )
        wait = _top_block(
            main_tf, 'resource "time_sleep" "bigtable_agent_propagation"'
        )
        self.assertRegex(
            wait,
            r"depends_on\s*=\s*\[google_project_service_identity\.bigtable_sa\]",
        )
        grant = _top_block(
            main_tf,
            'resource "google_kms_crypto_key_iam_member" '
            '"bigtable_agent_kms_access"',
        )
        self.assertRegex(
            grant,
            r"depends_on\s*=\s*\[time_sleep\.bigtable_agent_propagation\]",
        )
        instance = _top_block(main_tf, 'module "bigtable-instance"')
        self.assertIn(
            "google_kms_crypto_key_iam_member.bigtable_agent_kms_access",
            instance,
        )

    def test_cloud_run_keeps_deterministic_member_and_propagation_wait(self):
        main_tf = (_FRH_DIR / "cloud-run/main.tf").read_text(encoding="utf-8")
        grant = _top_block(
            main_tf,
            'resource "google_kms_crypto_key_iam_member" '
            '"cloud_run_service_agent_kms_permissions"',
        )
        self.assertIn(
            '"serviceAccount:service-${data.google_project.project.number}'
            '@serverless-robot-prod.iam.gserviceaccount.com"',
            grant,
        )
        self.assertRegex(
            grant,
            r"depends_on\s*=\s*\[time_sleep\.cloud_run_agent_propagation\]",
        )

    def test_dataproc_keeps_deterministic_members_and_propagation_wait(self):
        iam_tf = (_FRH_DIR / "dataproc-cluster/iam.tf").read_text(
            encoding="utf-8"
        )
        for label in (
            "dataproc_service_agent",
            "dataproc_network_user",
            "dataproc_compute_viewer",
        ):
            block = _top_block(
                iam_tf, f'resource "google_project_iam_member" "{label}"'
            )
            self.assertIn(
                '"serviceAccount:service-${data.google_project.current.number}'
                '@dataproc-accounts.iam.gserviceaccount.com"',
                block,
            )
            self.assertRegex(
                block,
                r"depends_on\s*=\s*\[time_sleep\.dataproc_agent_propagation\]",
            )
        kms = _top_block(
            iam_tf, 'resource "google_kms_crypto_key_iam_member" "dataproc_kms"'
        )
        self.assertNotIn("google_project_service_identity", kms)
        self.assertNotIn("google_storage_project_service_account", kms)
        self.assertRegex(
            kms, r"depends_on\s*=\s*\[time_sleep\.dataproc_agent_propagation\]"
        )


if __name__ == "__main__":
    unittest.main()
