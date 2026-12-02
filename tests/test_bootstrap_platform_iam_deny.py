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

"""Checks Stage 0 platform Secure Tags, IAM Deny guardrails, and org roles."""

import pathlib
import re
import unittest

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_BOOTSTRAP_DIR = _REPO_ROOT / "fast/stages-aw/0-bootstrap"
_RESMAN_DIR = _REPO_ROOT / "fast/stages-aw/1-resman"

# Verified against https://cloud.google.com/iam/docs/deny-permissions-support.
_VERIFIED_STAGE0_DENY_PERMISSIONS = frozenset(
    {
        # Cloud Logging sink, bucket, exclusion, link, view, and log
        # deletion/tampering protections (15, NIST SP 800-53 AU-9).
        "logging.googleapis.com/buckets.createTagBinding",
        "logging.googleapis.com/buckets.delete",
        "logging.googleapis.com/buckets.deleteTagBinding",
        "logging.googleapis.com/buckets.update",
        "logging.googleapis.com/exclusions.create",
        "logging.googleapis.com/exclusions.delete",
        "logging.googleapis.com/exclusions.update",
        "logging.googleapis.com/links.delete",
        "logging.googleapis.com/logs.delete",
        "logging.googleapis.com/sinks.create",
        "logging.googleapis.com/sinks.delete",
        "logging.googleapis.com/sinks.update",
        "logging.googleapis.com/views.delete",
        "logging.googleapis.com/views.setIamPolicy",
        "logging.googleapis.com/views.update",
        # Pub/Sub SIEM topic and subscription protections (12).
        "pubsub.googleapis.com/subscriptions.createTagBinding",
        "pubsub.googleapis.com/subscriptions.delete",
        "pubsub.googleapis.com/subscriptions.deleteTagBinding",
        "pubsub.googleapis.com/subscriptions.setIamPolicy",
        "pubsub.googleapis.com/subscriptions.update",
        "pubsub.googleapis.com/topics.attachSubscription",
        "pubsub.googleapis.com/topics.createTagBinding",
        "pubsub.googleapis.com/topics.delete",
        "pubsub.googleapis.com/topics.deleteTagBinding",
        "pubsub.googleapis.com/topics.detachSubscription",
        "pubsub.googleapis.com/topics.setIamPolicy",
        "pubsub.googleapis.com/topics.update",
        # Secret Manager secret, version, IAM, tag, and payload protections
        # (10).
        "secretmanager.googleapis.com/secrets.createTagBinding",
        "secretmanager.googleapis.com/secrets.delete",
        "secretmanager.googleapis.com/secrets.deleteTagBinding",
        "secretmanager.googleapis.com/secrets.setIamPolicy",
        "secretmanager.googleapis.com/secrets.update",
        "secretmanager.googleapis.com/versions.access",
        "secretmanager.googleapis.com/versions.add",
        "secretmanager.googleapis.com/versions.destroy",
        "secretmanager.googleapis.com/versions.disable",
        "secretmanager.googleapis.com/versions.enable",
        # Cloud Storage state/output bucket read, write, delete, IAM, and tag
        # protections (34).
        "storage.googleapis.com/buckets.createTagBinding",
        "storage.googleapis.com/buckets.delete",
        "storage.googleapis.com/buckets.deleteTagBinding",
        "storage.googleapis.com/buckets.enableObjectRetention",
        "storage.googleapis.com/buckets.get",
        "storage.googleapis.com/buckets.getIamPolicy",
        "storage.googleapis.com/buckets.relocate",
        "storage.googleapis.com/buckets.restore",
        "storage.googleapis.com/buckets.setIamPolicy",
        "storage.googleapis.com/buckets.setIpFilter",
        "storage.googleapis.com/buckets.update",
        "storage.googleapis.com/folders.create",
        "storage.googleapis.com/folders.delete",
        "storage.googleapis.com/folders.rename",
        "storage.googleapis.com/managedFolders.create",
        "storage.googleapis.com/managedFolders.delete",
        "storage.googleapis.com/managedFolders.setIamPolicy",
        "storage.googleapis.com/managedFolders.update",
        "storage.googleapis.com/multipartUploads.abort",
        "storage.googleapis.com/multipartUploads.create",
        "storage.googleapis.com/objects.create",
        "storage.googleapis.com/objects.createContext",
        "storage.googleapis.com/objects.delete",
        "storage.googleapis.com/objects.deleteContext",
        "storage.googleapis.com/objects.get",
        "storage.googleapis.com/objects.getIamPolicy",
        "storage.googleapis.com/objects.list",
        "storage.googleapis.com/objects.move",
        "storage.googleapis.com/objects.overrideUnlockedRetention",
        "storage.googleapis.com/objects.restore",
        "storage.googleapis.com/objects.setIamPolicy",
        "storage.googleapis.com/objects.setRetention",
        "storage.googleapis.com/objects.update",
        "storage.googleapis.com/objects.updateContext",
        # IAM service account impersonation, actAs, keys, and IAM (8).
        "iam.googleapis.com/serviceAccountKeys.create",
        "iam.googleapis.com/serviceAccounts.actAs",
        "iam.googleapis.com/serviceAccounts.getAccessToken",
        "iam.googleapis.com/serviceAccounts.getOpenIdToken",
        "iam.googleapis.com/serviceAccounts.implicitDelegation",
        "iam.googleapis.com/serviceAccounts.setIamPolicy",
        "iam.googleapis.com/serviceAccounts.signBlob",
        "iam.googleapis.com/serviceAccounts.signJwt",
    }
)

_PERM_RE = re.compile(r'"([a-z0-9-]+\.googleapis\.com/[a-zA-Z0-9_.*]+)"')


def _extract_variable_block(var_name: str) -> str:
    text = (_BOOTSTRAP_DIR / "variables.tf").read_text(encoding="utf-8")
    match = re.search(
        rf'variable "{re.escape(var_name)}" \{{[\s\S]*?\n\}}', text
    )
    assert match is not None, f"variable {var_name} not found"
    return match.group(0)


def _extract_list_permissions(tf_text: str, local_name: str) -> list[str]:
    match = re.search(
        rf"{re.escape(local_name)}\s*=\s*\[([\s\S]*?)\]",
        tf_text,
    )
    assert match is not None, f"local {local_name} not found"
    return _PERM_RE.findall(match.group(1))


def _extract_role_list(tf_text: str, local_name: str) -> list[str]:
    match = re.search(
        rf"{re.escape(local_name)}\s*=\s*\[([\s\S]*?)\]",
        tf_text,
    )
    assert match is not None, f"local {local_name} not found"
    return re.findall(r'"(roles/[a-zA-Z0-9_.]+)"', match.group(1))


class TestBootstrapPlatformIamDeny(unittest.TestCase):
    def test_variable_defaults_are_safe_and_opt_in(self):
        block = _extract_variable_block("iam_deny_guardrails")
        self.assertRegex(block, r"\n\s*enabled\s*=\s*optional\(bool,\s*false\)")
        self.assertRegex(
            block,
            r"\n\s*provision_org_iam_roles\s*=\s*optional\(bool,\s*false\)",
        )
        self.assertRegex(
            block,
            r"\n\s*platform_sa_impersonation_lockdown\s*=\s*"
            r"optional\(bool,\s*false\)",
        )
        self.assertIn("default  = {}", block)
        self.assertIn("nullable = false", block)
        self.assertIn("roles/iam.denyAdmin", block)
        self.assertIn("roles/iam.denyReviewer", block)
        self.assertIn("organization scope", block)

    def test_all_denied_permissions_are_vendor_verified(self):
        iam_deny_tf = (_BOOTSTRAP_DIR / "iam-deny.tf").read_text(
            encoding="utf-8"
        )
        lists = [
            (
                "platform_logging",
                _extract_list_permissions(
                    iam_deny_tf, "_platform_logging_denied_permissions"
                ),
            ),
            (
                "platform_siem_pubsub",
                _extract_list_permissions(
                    iam_deny_tf, "_platform_siem_pubsub_denied_permissions"
                ),
            ),
            (
                "platform_secret",
                _extract_list_permissions(
                    iam_deny_tf, "_platform_secret_denied_permissions"
                ),
            ),
            (
                "tfstate_bucket",
                _extract_list_permissions(
                    iam_deny_tf, "_tfstate_bucket_denied_permissions"
                ),
            ),
            (
                "platform_sa_impersonation",
                _extract_list_permissions(
                    iam_deny_tf, "_platform_sa_impersonation_denied_permissions"
                ),
            ),
        ]

        seen = set()
        for rule_name, perms in lists:
            with self.subTest(rule=rule_name, count=len(perms)):
                self.assertGreater(len(perms), 0)
                self.assertEqual(len(perms), len(set(perms)))
                unknown = sorted(set(perms) - _VERIFIED_STAGE0_DENY_PERMISSIONS)
                self.assertEqual(
                    unknown,
                    [],
                    f"Unverified IAM Deny permissions in {rule_name}: "
                    f"{unknown}",
                )
                seen.update(perms)

        self.assertEqual(seen, _VERIFIED_STAGE0_DENY_PERMISSIONS)

    def test_deny_admin_and_reviewer_bound_strictly_at_org_scope(self):
        for tf_path in sorted(_BOOTSTRAP_DIR.glob("*.tf")):
            text = tf_path.read_text(encoding="utf-8")
            if tf_path.name == "organization.tf":
                # Strip the org_only_roles exclusion list before checking for
                # bindings so roles/iam.denyAdmin and roles/iam.denyReviewer
                # cannot appear anywhere else in organization.tf.
                text = re.sub(
                    r"org_only_roles\s*=\s*\[[\s\S]*?\]",
                    "",
                    text,
                    count=1,
                )
            for role in ("roles/iam.denyAdmin", "roles/iam.denyReviewer"):
                if role not in text:
                    continue
                if tf_path.name == "variables.tf":
                    continue
                self.assertEqual(
                    tf_path.name,
                    "iam-deny.tf",
                    f"{role} must only be bound in iam-deny.tf, found in "
                    f"{tf_path.name}",
                )

        iam_deny_tf = (_BOOTSTRAP_DIR / "iam-deny.tf").read_text(
            encoding="utf-8"
        )
        self.assertNotIn("google_folder_iam_", iam_deny_tf)
        self.assertNotIn("google_project_iam_", iam_deny_tf)
        self.assertIn(
            'resource "google_organization_iam_member" "deny_admin"',
            iam_deny_tf,
        )
        self.assertIn(
            'resource "google_organization_iam_member" "deny_reviewer"',
            iam_deny_tf,
        )
        self.assertIn("var.deploy_org_resources.iam", iam_deny_tf)

    def test_stage0_and_stage1_org_only_roles_are_synchronized(self):
        stage0_roles = _extract_role_list(
            (_BOOTSTRAP_DIR / "organization.tf").read_text(encoding="utf-8"),
            "org_only_roles",
        )
        stage1_roles = _extract_role_list(
            (_RESMAN_DIR / "organization-iam.tf").read_text(encoding="utf-8"),
            "org_only_roles",
        )
        self.assertEqual(
            set(stage0_roles),
            set(stage1_roles),
            "Stage 0 and Stage 1 org_only_roles must stay synchronized.",
        )
        required = {
            "roles/accesscontextmanager.policyAdmin",
            "roles/compute.osLoginExternalUser",
            "roles/iam.denyAdmin",
            "roles/iam.denyReviewer",
            "roles/orgpolicy.policyViewer",
        }
        self.assertTrue(
            required.issubset(set(stage0_roles)),
            f"Missing required org-only roles: {required - set(stage0_roles)}",
        )

    def test_exception_principals_and_denial_conditions_follow_invariants(self):
        iam_deny_tf = (_BOOTSTRAP_DIR / "iam-deny.tf").read_text(
            encoding="utf-8"
        )
        for local_name in (
            "_platform_operator_exceptions",
            "_platform_admin_exceptions",
            "_tfstate_bucket_exceptions",
            "_platform_sa_impersonation_exceptions",
        ):
            self.assertRegex(
                iam_deny_tf,
                rf"{re.escape(local_name)}\s*=\s*distinct\(concat\(",
            )
        self.assertIn("/type/ServiceAgent", iam_deny_tf)
        self.assertNotIn("/type/ServiceAccount", iam_deny_tf)
        self.assertIn("resource.matchTag(", iam_deny_tf)
        self.assertNotIn("resource.name", iam_deny_tf)
        self.assertIn(
            'resource "google_iam_deny_policy" "platform_baseline_lockdown"',
            iam_deny_tf,
        )

    def test_tags_use_location_binding_for_gcs_and_project_numbers(self):
        tags_tf = (_BOOTSTRAP_DIR / "tags.tf").read_text(encoding="utf-8")
        self.assertIn(
            'resource "google_tags_location_tag_binding" "iac_bucket_lockdown"',
            tags_tf,
        )
        self.assertIn(
            "//storage.googleapis.com/projects/_/buckets/%s",
            tags_tf,
        )
        self.assertIn("location = lower(local.locations.gcs)", tags_tf)
        self.assertIn(
            'resource "google_tags_tag_binding" "platform_scope"',
            tags_tf,
        )
        self.assertIn(
            "//cloudresourcemanager.googleapis.com/projects/%s",
            tags_tf,
        )
        self.assertIn("module.automation-project.number", tags_tf)
        self.assertIn("module.log-export-project.number", tags_tf)
        self.assertIn("module.monitoring-project[0].number", tags_tf)
        self.assertIn("module.billing-export-project[0].number", tags_tf)
        self.assertIn("replace_triggered_by = [", tags_tf)

    def test_checklist_bucket_lockdown_tag_is_conditional(self):
        tags_tf = (_BOOTSTRAP_DIR / "tags.tf").read_text(encoding="utf-8")
        self.assertRegex(
            tags_tf,
            r"!local\.uses_checklist \? \{\} : \{\s*checklist = \{\s*"
            r"id\s*=\s*module\.automation-tf-checklist-gcs\[0\]\.bucket\.id",
        )
        self.assertIn("module.automation-tf-checklist-gcs,", tags_tf)
        iam_deny_tf = (_BOOTSTRAP_DIR / "iam-deny.tf").read_text(
            encoding="utf-8"
        )
        self.assertIn(
            "google_storage_bucket_object.checklist_data,", iam_deny_tf
        )
        self.assertIn(
            "google_storage_bucket_object.checklist_org_iam,", iam_deny_tf
        )

    def test_readme_and_outputs_preserve_contracts(self):
        readme = (_BOOTSTRAP_DIR / "README.md").read_text(encoding="utf-8")
        self.assertIn("### Platform tags and IAM Deny guardrails", readme)
        self.assertIn("> [!WARNING]", readme)
        self.assertIn("principal://goog/subject/<email>", readme)
        self.assertIn("roles/iam.denyAdmin", readme)
        self.assertIn("roles/iam.denyReviewer", readme)
        self.assertIn("organization scope", readme)

        outputs_tf = (_BOOTSTRAP_DIR / "outputs.tf").read_text(encoding="utf-8")
        self.assertIn('output "platform_tags"', outputs_tf)
        tfvars_match = re.search(r"tfvars\s*=\s*\{[\s\S]*?\n  \}", outputs_tf)
        self.assertIsNotNone(tfvars_match)
        self.assertNotIn("platform_tags", tfvars_match.group(0))


if __name__ == "__main__":
    unittest.main()
