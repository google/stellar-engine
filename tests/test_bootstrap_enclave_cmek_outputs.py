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

"""Verifies Stage 0 billing CMEK, enclave passthrough, parent, and outputs."""

import pathlib
import re
import unittest

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_BOOTSTRAP_DIR = _REPO_ROOT / "fast/stages-aw/0-bootstrap"


def _block(text: str, header: str) -> str:
    pattern = re.compile(re.escape(header) + r"\s*\{[\s\S]*?\n\}", re.MULTILINE)
    match = pattern.search(text)
    if match is None:
        raise AssertionError(f"Block not found: {header}")
    return match.group(0)


class TestBootstrapEnclaveCmekAndOutputs(unittest.TestCase):
    def test_billing_export_dataset_enables_cmek_and_bq_sa_grant(self):
        billing_tf = (_BOOTSTRAP_DIR / "billing.tf").read_text(encoding="utf-8")

        bq_sa = _block(
            billing_tf, 'data "google_bigquery_default_service_account" "bq"'
        )
        self.assertIn("depends_on = [module.billing-export-project]", bq_sa)

        wait = _block(
            billing_tf, 'resource "time_sleep" "billing_export_bq_sa"'
        )
        self.assertIn("data.google_bigquery_default_service_account.bq", wait)

        grant = _block(
            billing_tf,
            'resource "google_kms_crypto_key_iam_member" "billing_export_bq"',
        )
        self.assertIn("crypto_key_id = local.billing_kms_key", grant)
        self.assertIn(
            'role          = "roles/cloudkms.cryptoKeyEncrypterDecrypter"',
            grant,
        )
        self.assertIn(
            "data.google_bigquery_default_service_account.bq[0].member",
            grant,
        )
        self.assertIn("time_sleep.billing_export_bq_sa", grant)

        dataset = _block(billing_tf, 'module "billing-export-dataset"')
        self.assertIn("encryption_key = local.billing_kms_key", dataset)
        self.assertIn(
            "google_kms_crypto_key_iam_member.billing_export_bq", dataset
        )

    def test_workload_normalizes_location_and_ignores_parent_changes(self):
        org_tf = (_BOOTSTRAP_DIR / "organization.tf").read_text(
            encoding="utf-8"
        )
        workload = _block(
            org_tf, 'resource "google_assured_workloads_workload" "primary"'
        )
        self.assertIn("lower(var.assured_workloads.location)", workload)
        self.assertIn(
            "provisioned_resources_parent = local._aw_parent", workload
        )
        self.assertIn(
            "_aw_parent = var.assured_workloads.provisioned_resources_parent",
            org_tf,
        )
        match = re.search(r"ignore_changes\s*=\s*\[([^\]]*)\]", workload)
        self.assertIsNotNone(match)
        ignored = {item.strip() for item in match.group(1).split(",")}
        self.assertLessEqual(
            {
                "billing_account",
                "provisioned_resources_parent",
                "resource_settings",
            },
            ignored,
        )

        fallback = _block(org_tf, 'module "no-compliance-folder"')
        self.assertIn(
            "parent     = local._no_compliance_folder_parent", fallback
        )
        self.assertIn("_no_compliance_folder_parent = coalesce(", org_tf)
        self.assertIn(
            "var.assured_workloads.provisioned_resources_parent", org_tf
        )
        self.assertIn('"organizations/${var.organization.id}"', org_tf)

    def test_outputs_export_monitoring_siem_topics_and_existing_roles(self):
        outputs_tf = (_BOOTSTRAP_DIR / "outputs.tf").read_text(encoding="utf-8")
        tfvars_match = re.search(r"tfvars\s*=\s*\{[\s\S]*?\n  \}", outputs_tf)
        self.assertIsNotNone(tfvars_match)
        tfvars_block = tfvars_match.group(0)
        self.assertIn("siem_topics", tfvars_block)
        self.assertIn("monitoring =", tfvars_block)
        self.assertIn("lower(var.assured_workloads.location)", tfvars_block)
        self.assertIn("length(local.custom_roles) > 0", tfvars_block)
        self.assertIn('output "monitoring"', outputs_tf)


if __name__ == "__main__":
    unittest.main()
