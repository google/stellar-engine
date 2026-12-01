# Copyright 2026 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     https://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""Verifies allow_bq retirement, KMS rotation CEL guardrails, and WIF docs."""

import json
import pathlib
import re
import unittest

import jsonschema
import yaml

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_SCRIPTS_DIR = _REPO_ROOT / "scripts"
_BOOTSTRAP_DIR = _REPO_ROOT / "fast/stages-aw/0-bootstrap"
_CUSTOM_CONSTRAINT_SCHEMA = (
    _REPO_ROOT
    / "modules/organization-se/schemas/org-policy-custom-constraint.schema.json"
)


class TestAllowBqRetirement(unittest.TestCase):
    def test_allow_bq_script_is_removed(self):
        self.assertFalse((_SCRIPTS_DIR / "allow_bq.sh").exists())

    def test_deploy_script_does_not_mutate_org_policies_or_call_allow_bq(self):
        deploy_sh = (_SCRIPTS_DIR / "deploy.sh").read_text(encoding="utf-8")
        self.assertNotIn("allow_bq.sh", deploy_sh)
        self.assertNotIn("org-policies set-policy", deploy_sh)
        self.assertIn("docs/assured-workloads-operations.md", deploy_sh)

    def test_scripts_readme_does_not_document_allow_bq(self):
        readme = (_SCRIPTS_DIR / "README.md").read_text(encoding="utf-8")
        self.assertNotIn("allow_bq.sh", readme)


class TestKmsRotationCustomConstraints(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.constraints = yaml.safe_load(
            (
                _BOOTSTRAP_DIR / "data/custom-constraint-policies/cloudkms.yaml"
            ).read_text(encoding="utf-8")
        )
        cls.policies = yaml.safe_load(
            (
                _BOOTSTRAP_DIR / "data/org-policies/cloudkms_policy.yaml"
            ).read_text(encoding="utf-8")
        )
        cls.schema = json.loads(
            _CUSTOM_CONSTRAINT_SCHEMA.read_text(encoding="utf-8")
        )

    def test_kms_rotation_enforces_90_day_cap_and_preserves_destroy(self):
        constraint = self.constraints["custom.kmsRotation"]
        self.assertEqual(constraint["action_type"], "DENY")
        self.assertEqual(
            constraint["resource_types"],
            ["cloudkms.googleapis.com/CryptoKey"],
        )
        self.assertEqual(constraint["method_types"], ["CREATE", "UPDATE"])
        condition = constraint["condition"]
        self.assertIn("has(resource.rotationPeriod)", condition)
        self.assertIn("duration('7776000s')", condition)
        self.assertNotIn("!has(resource.rotationPeriod)", condition)

    def test_kms_rotation_required_blocks_missing_rotation_on_create(self):
        constraint = self.constraints["custom.kmsRotationRequired"]
        jsonschema.validate(
            {"custom.kmsRotationRequired": constraint},
            self.schema,
        )
        self.assertEqual(constraint["action_type"], "DENY")
        self.assertEqual(
            constraint["resource_types"],
            ["cloudkms.googleapis.com/CryptoKey"],
        )
        self.assertEqual(constraint["method_types"], ["CREATE"])
        condition = constraint["condition"]
        self.assertIn("resource.purpose == 'ENCRYPT_DECRYPT'", condition)
        self.assertIn("!has(resource.rotationPeriod)", condition)
        self.assertIn("resource.importOnly", condition)
        self.assertIn("resource.versionTemplate.protectionLevel", condition)
        self.assertIn("'EXTERNAL'", condition)
        self.assertIn("'EXTERNAL_VPC'", condition)

    def test_cloudkms_policy_enforces_both_custom_constraints(self):
        for name in ("custom.kmsRotation", "custom.kmsRotationRequired"):
            self.assertIn(name, self.policies)
            self.assertEqual(
                self.policies[name].get("rules"),
                [{"enforce": True}],
            )

    def test_stage0_organization_filters_custom_constraints_generically(self):
        org_tf = (_BOOTSTRAP_DIR / "organization.tf").read_text(
            encoding="utf-8"
        )
        self.assertIn(
            '!startswith(trimprefix(k, "dry_run:"), "custom.")',
            org_tf,
        )


class TestCicdPlanSaDoc(unittest.TestCase):
    def test_doc_reflects_fail_closed_wif_branch_behavior(self):
        doc = (_REPO_ROOT / "fast/docs/0-cicd-plan-sa.md").read_text(
            encoding="utf-8"
        )
        self.assertNotIn(
            "allowing exchange and impersonation of the `apply`-enabled "
            "service account from any branch",
            doc,
        )
        self.assertNotIn(
            "if a branch is not set the current behaviour will be kept",
            doc,
        )
        self.assertIn(
            "no Workload Identity Federation impersonation binding is created",
            doc,
        )
        self.assertIn("fail closed", doc)


class TestBootstrapOrgPolicyPlaceholders(unittest.TestCase):
    _DOMAIN_RE = re.compile(r"@(?!example\.com\b)[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}")

    def test_bootstrap_policy_data_uses_only_placeholder_domains(self):
        for subdir in ("data/org-policies", "data/custom-org-policies"):
            for path in sorted((_BOOTSTRAP_DIR / subdir).glob("*.yaml")):
                with self.subTest(file=str(path.relative_to(_REPO_ROOT))):
                    text = path.read_text(encoding="utf-8")
                    self.assertIsNone(
                        self._DOMAIN_RE.search(text),
                        f"Non-placeholder domain found in {path.name}",
                    )
                    if (
                        subdir == "data/custom-org-policies"
                        and path.name == "platform_policy.yaml"
                    ):
                        self.assertIn("@example.com", text)


if __name__ == "__main__":
    unittest.main()
