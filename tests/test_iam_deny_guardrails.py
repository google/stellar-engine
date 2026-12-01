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

"""Checks opt-in IAM v2 Deny baseline guardrails across Stages 1 to 4."""

import pathlib
import re
import unittest

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_STAGE1_DIR = _REPO_ROOT / "fast/stages-aw/1-resman"
_STAGE2B_DIR = _REPO_ROOT / "fast/stages-aw/2-networking-b-il5-ngfw"
_STAGE3_DIR = _REPO_ROOT / "fast/stages-aw/3-security"
_STAGE4_DIR = _REPO_ROOT / "fast/stages-aw/4-tenant-factory"

# Verified against https://cloud.google.com/iam/docs/deny-permissions-support.
_VERIFIED_DENY_PERMISSIONS = frozenset(
    {
        # Access Context Manager mutations (19)
        "accesscontextmanager.googleapis.com/accessLevels.create",
        "accesscontextmanager.googleapis.com/accessLevels.delete",
        "accesscontextmanager.googleapis.com/accessLevels.replaceAll",
        "accesscontextmanager.googleapis.com/accessLevels.update",
        "accesscontextmanager.googleapis.com/authorizedOrgsDescs.create",
        "accesscontextmanager.googleapis.com/authorizedOrgsDescs.delete",
        "accesscontextmanager.googleapis.com/authorizedOrgsDescs.update",
        "accesscontextmanager.googleapis.com/gcpUserAccessBindings.create",
        "accesscontextmanager.googleapis.com/gcpUserAccessBindings.delete",
        "accesscontextmanager.googleapis.com/gcpUserAccessBindings.update",
        "accesscontextmanager.googleapis.com/policies.create",
        "accesscontextmanager.googleapis.com/policies.delete",
        "accesscontextmanager.googleapis.com/policies.setIamPolicy",
        "accesscontextmanager.googleapis.com/policies.update",
        "accesscontextmanager.googleapis.com/servicePerimeters.commit",
        "accesscontextmanager.googleapis.com/servicePerimeters.create",
        "accesscontextmanager.googleapis.com/servicePerimeters.delete",
        "accesscontextmanager.googleapis.com/servicePerimeters.replaceAll",
        "accesscontextmanager.googleapis.com/servicePerimeters.update",
        # Cloud KMS destruction, disabling, update, and IAM (8)
        "cloudkms.googleapis.com/cryptoKeyVersions.delete",
        "cloudkms.googleapis.com/cryptoKeyVersions.destroy",
        "cloudkms.googleapis.com/cryptoKeyVersions.update",
        "cloudkms.googleapis.com/cryptoKeys.delete",
        "cloudkms.googleapis.com/cryptoKeys.setIamPolicy",
        "cloudkms.googleapis.com/cryptoKeys.update",
        "cloudkms.googleapis.com/keyRings.delete",
        "cloudkms.googleapis.com/keyRings.setIamPolicy",
        # Resource Manager folder/project lifecycle, liens, billing (14)
        "cloudresourcemanager.googleapis.com/folders.create",
        "cloudresourcemanager.googleapis.com/folders.delete",
        "cloudresourcemanager.googleapis.com/folders.move",
        "cloudresourcemanager.googleapis.com/folders.setIamPolicy",
        "cloudresourcemanager.googleapis.com/folders.undelete",
        "cloudresourcemanager.googleapis.com/folders.update",
        "cloudresourcemanager.googleapis.com/projects.create",
        "cloudresourcemanager.googleapis.com/projects.createBillingAssignment",
        "cloudresourcemanager.googleapis.com/projects.delete",
        "cloudresourcemanager.googleapis.com/projects.deleteBillingAssignment",
        "cloudresourcemanager.googleapis.com/projects.move",
        "cloudresourcemanager.googleapis.com/projects.undelete",
        "cloudresourcemanager.googleapis.com/projects.update",
        "cloudresourcemanager.googleapis.com/projects.updateLiens",
        # GKE Hub fleet, membership, namespace, RBAC, and gateway mutations (32)
        "gkehub.googleapis.com/features.create",
        "gkehub.googleapis.com/features.delete",
        "gkehub.googleapis.com/features.setIamPolicy",
        "gkehub.googleapis.com/features.update",
        "gkehub.googleapis.com/fleet.create",
        "gkehub.googleapis.com/fleet.delete",
        "gkehub.googleapis.com/fleet.update",
        "gkehub.googleapis.com/gateway.delete",
        "gkehub.googleapis.com/gateway.patch",
        "gkehub.googleapis.com/gateway.post",
        "gkehub.googleapis.com/gateway.put",
        "gkehub.googleapis.com/membershipbindings.create",
        "gkehub.googleapis.com/membershipbindings.delete",
        "gkehub.googleapis.com/membershipbindings.update",
        "gkehub.googleapis.com/membershipfeatures.create",
        "gkehub.googleapis.com/membershipfeatures.delete",
        "gkehub.googleapis.com/membershipfeatures.update",
        "gkehub.googleapis.com/memberships.create",
        "gkehub.googleapis.com/memberships.delete",
        "gkehub.googleapis.com/memberships.generateConnectManifest",
        "gkehub.googleapis.com/memberships.setIamPolicy",
        "gkehub.googleapis.com/memberships.update",
        "gkehub.googleapis.com/namespaces.create",
        "gkehub.googleapis.com/namespaces.delete",
        "gkehub.googleapis.com/namespaces.update",
        "gkehub.googleapis.com/rbacrolebindings.create",
        "gkehub.googleapis.com/rbacrolebindings.delete",
        "gkehub.googleapis.com/rbacrolebindings.update",
        "gkehub.googleapis.com/scopes.create",
        "gkehub.googleapis.com/scopes.delete",
        "gkehub.googleapis.com/scopes.setIamPolicy",
        "gkehub.googleapis.com/scopes.update",
        # IAM service account impersonation, actAs, keys, and IAM (8)
        "iam.googleapis.com/serviceAccountKeys.create",
        "iam.googleapis.com/serviceAccounts.actAs",
        "iam.googleapis.com/serviceAccounts.getAccessToken",
        "iam.googleapis.com/serviceAccounts.getOpenIdToken",
        "iam.googleapis.com/serviceAccounts.implicitDelegation",
        "iam.googleapis.com/serviceAccounts.setIamPolicy",
        "iam.googleapis.com/serviceAccounts.signBlob",
        "iam.googleapis.com/serviceAccounts.signJwt",
        # IAM Workload Identity Pool, Provider, and Provider Key management (12)
        "iam.googleapis.com/workloadIdentityPoolProviderKeys.create",
        "iam.googleapis.com/workloadIdentityPoolProviderKeys.delete",
        "iam.googleapis.com/workloadIdentityPoolProviderKeys.undelete",
        "iam.googleapis.com/workloadIdentityPoolProviders.create",
        "iam.googleapis.com/workloadIdentityPoolProviders.delete",
        "iam.googleapis.com/workloadIdentityPoolProviders.undelete",
        "iam.googleapis.com/workloadIdentityPoolProviders.update",
        "iam.googleapis.com/workloadIdentityPools.create",
        "iam.googleapis.com/workloadIdentityPools.delete",
        "iam.googleapis.com/workloadIdentityPools.setIamPolicy",
        "iam.googleapis.com/workloadIdentityPools.undelete",
        "iam.googleapis.com/workloadIdentityPools.update",
        # Network Connectivity Center hub, spoke, and group mutations (11)
        "networkconnectivity.googleapis.com/groups.acceptSpoke",
        "networkconnectivity.googleapis.com/groups.rejectSpoke",
        "networkconnectivity.googleapis.com/groups.setIamPolicy",
        "networkconnectivity.googleapis.com/hubs.create",
        "networkconnectivity.googleapis.com/hubs.delete",
        "networkconnectivity.googleapis.com/hubs.setIamPolicy",
        "networkconnectivity.googleapis.com/hubs.update",
        "networkconnectivity.googleapis.com/spokes.create",
        "networkconnectivity.googleapis.com/spokes.delete",
        "networkconnectivity.googleapis.com/spokes.setIamPolicy",
        "networkconnectivity.googleapis.com/spokes.update",
        # Organization Policy v1 and v2 mutations (4)
        "orgpolicy.googleapis.com/policies.create",
        "orgpolicy.googleapis.com/policies.delete",
        "orgpolicy.googleapis.com/policies.update",
        "orgpolicy.googleapis.com/policy.set",
        # Service Usage API enablement, disablement, and consumer policy (3)
        "serviceusage.googleapis.com/consumerpolicy.update",
        "serviceusage.googleapis.com/services.disable",
        "serviceusage.googleapis.com/services.enable",
        # Cloud Storage read, write, folders, contexts, delete, IAM, tags (34)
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
    }
)

_PERM_RE = re.compile(r'"([a-z0-9-]+\.googleapis\.com/[a-zA-Z0-9_.*]+)"')


def _extract_variable_block(stage_dir, var_name):
    """Returns the HCL block for a variable declaration."""
    text = (stage_dir / "variables.tf").read_text(encoding="utf-8")
    match = re.search(
        rf'variable "{re.escape(var_name)}" \{{[\s\S]*?\n\}}', text
    )
    assert match is not None, f"variable {var_name} not found in {stage_dir}"
    return match.group(0)


def _extract_list_permissions(tf_text, local_name):
    """Returns all quoted IAM v2 permission strings in a local list."""
    match = re.search(
        rf"{re.escape(local_name)}\s*=\s*\[([\s\S]*?)\]",
        tf_text,
    )
    assert match is not None, f"local {local_name} not found"
    return _PERM_RE.findall(match.group(1))


class TestIamDenyGuardrails(unittest.TestCase):
    def test_all_stages_default_enabled_to_false(self):
        for stage_dir in (_STAGE1_DIR, _STAGE2B_DIR, _STAGE3_DIR, _STAGE4_DIR):
            with self.subTest(stage=stage_dir.name):
                block = _extract_variable_block(
                    stage_dir, "iam_deny_guardrails"
                )
                self.assertRegex(
                    block,
                    r"\n\s*enabled\s*=\s*optional\(bool,\s*false\)\n",
                )
                self.assertIn("default  = {}", block)
                self.assertIn("nullable = false", block)

    def test_all_denied_permissions_are_vendor_verified(self):
        stage1_tf = (_STAGE1_DIR / "branch-tenants.tf").read_text(
            encoding="utf-8"
        )
        stage2b_tf = (_STAGE2B_DIR / "iam-deny.tf").read_text(encoding="utf-8")
        stage3_tf = (_STAGE3_DIR / "iam-deny.tf").read_text(encoding="utf-8")
        stage4_tf = (_STAGE4_DIR / "iam-deny.tf").read_text(encoding="utf-8")

        lists = [
            (
                "1-resman-gkehub",
                _extract_list_permissions(
                    stage1_tf, "_tenant_gke_fleet_denied_permissions"
                ),
            ),
            (
                "1-resman-kms-destroy",
                _extract_list_permissions(
                    stage1_tf, "_tenant_kms_destruction_denied_permissions"
                ),
            ),
            (
                "1-resman-kms-iam",
                _extract_list_permissions(
                    stage1_tf, "_tenant_kms_iam_denied_permissions"
                ),
            ),
            (
                "1-resman-sa-impersonation",
                _extract_list_permissions(
                    stage1_tf, "_tenant_sa_impersonation_denied_permissions"
                ),
            ),
            (
                "1-resman-platform-boundary",
                _extract_list_permissions(
                    stage1_tf, "_tenant_platform_boundary_denied_permissions"
                ),
            ),
            (
                "2-networking-b-il5-ngfw",
                _extract_list_permissions(
                    stage2b_tf, "_ngfw_bootstrap_denied_permissions"
                ),
            ),
            (
                "3-security",
                _extract_list_permissions(stage3_tf, "_acm_denied_permissions"),
            ),
            (
                "4-tenant-factory-gkehub",
                _extract_list_permissions(
                    stage4_tf, "_tenant_gke_fleet_denied_permissions"
                ),
            ),
            (
                "4-tenant-factory-kms-destroy",
                _extract_list_permissions(
                    stage4_tf, "_tenant_kms_destruction_denied_permissions"
                ),
            ),
            (
                "4-tenant-factory-kms-iam",
                _extract_list_permissions(
                    stage4_tf, "_tenant_kms_iam_denied_permissions"
                ),
            ),
            (
                "4-tenant-factory-sa-impersonation",
                _extract_list_permissions(
                    stage4_tf, "_tenant_sa_impersonation_denied_permissions"
                ),
            ),
            (
                "4-tenant-factory-platform-boundary",
                _extract_list_permissions(
                    stage4_tf, "_tenant_platform_boundary_denied_permissions"
                ),
            ),
        ]

        seen = set()
        for stage_name, perms in lists:
            with self.subTest(stage=stage_name, count=len(perms)):
                self.assertGreater(len(perms), 0)
                self.assertEqual(len(perms), len(set(perms)))
                unknown = sorted(set(perms) - _VERIFIED_DENY_PERMISSIONS)
                self.assertEqual(
                    unknown,
                    [],
                    f"Unverified IAM Deny permissions in {stage_name}: "
                    f"{unknown}",
                )
                seen.update(perms)

        self.assertEqual(seen, _VERIFIED_DENY_PERMISSIONS)

    def test_stage1_wires_native_folder_module_and_safe_defaults(self):
        tf_text = (_STAGE1_DIR / "branch-tenants.tf").read_text(
            encoding="utf-8"
        )
        net_tf_text = (_STAGE1_DIR / "branch-networking.tf").read_text(
            encoding="utf-8"
        )
        vars_block = _extract_variable_block(_STAGE1_DIR, "iam_deny_guardrails")

        self.assertIn(
            "iam_deny_policies = local._tenant_iam_deny_policies[each.key]",
            tf_text,
        )
        # Consolidates all enabled rules into 1 policy per (env, tenant) folder
        # and creates 0 policies when all sub-toggles are false.
        self.assertIn("tenant-baseline-lockdown = {", tf_text)
        self.assertIn("length(rules) == 0", tf_text)
        for old_policy_key in (
            "tenant-gke-fleet-registration = {",
            "kms-key-destruction = {",
            "sa-impersonation-lockdown = {",
        ):
            self.assertNotIn(old_policy_key, tf_text)
        self.assertRegex(
            vars_block,
            r"kms_iam_lockdown\s*=\s*optional\(bool,\s*true\)",
        )
        # roles/iam.denyReviewer is org-scoped only in GCP and must never be
        # bound on folders; networking-r retains folder-level tagViewer.
        self.assertNotIn('"roles/iam.denyReviewer"', tf_text)
        self.assertNotIn('"roles/iam.denyReviewer"', net_tf_text)
        self.assertIn('"roles/resourcemanager.tagViewer"', net_tf_text)
        # SA impersonation lockdown defaults to false and requires a tag scope.
        self.assertRegex(
            vars_block,
            r"sa_impersonation_lockdown\s*=\s*optional\(bool,\s*false\)",
        )
        self.assertIn(
            "var.iam_deny_guardrails.sa_impersonation_tag != null",
            vars_block,
        )
        # Folder service agents and tenant-self-iac-sa are exempted on
        # automation-facing rules (SA lockdown and KMS IAM companion rule) and
        # outer principal lists deduplicate manual ServiceAgent entries.
        self.assertIn("module.tenant-self-iac-sa[k].email", tf_text)
        self.assertIn(
            "${module.tenant-top-folders[k].id}/type/ServiceAgent",
            tf_text,
        )
        self.assertRegex(
            tf_text,
            r"_tenant_deny_automation_exceptions\s*=\s*\{\s*"
            r"for k, _ in local\.tenant_envs : k => distinct\(concat\(",
        )
        # Non-prod mapping covers Dev, Int, Test (!= "prod") vs Prod only.
        self.assertIn('lower(v.env) != "prod"', tf_text)
        self.assertIn('lower(v.env) == "prod"', tf_text)
        self.assertNotIn('lower(v.env) == "dev"', tf_text)
        # Key-disable, actAs, and expanded GKE Hub protections must be present.
        self.assertIn(
            '"cloudkms.googleapis.com/cryptoKeyVersions.update"', tf_text
        )
        self.assertIn('"iam.googleapis.com/serviceAccounts.actAs"', tf_text)
        self.assertIn(
            '"gkehub.googleapis.com/rbacrolebindings.create"', tf_text
        )
        self.assertIn('"gkehub.googleapis.com/namespaces.create"', tf_text)
        self.assertIn('"gkehub.googleapis.com/gateway.post"', tf_text)
        self.assertNotIn("attribute.repository", tf_text)

    def test_stage1_platform_boundary_defaults_and_exclusions(self):
        tf_text = (_STAGE1_DIR / "branch-tenants.tf").read_text(
            encoding="utf-8"
        )
        vars_block = _extract_variable_block(_STAGE1_DIR, "iam_deny_guardrails")
        readme = (_STAGE1_DIR / "README.md").read_text(encoding="utf-8")

        self.assertRegex(
            vars_block,
            r"tenant_platform_boundary\s*=\s*optional\(bool,\s*false\)",
        )
        self.assertRegex(
            vars_block,
            r"platform_boundary_exception_principals\s*=\s*"
            r"optional\(list\(string\),\s*\[\]\)",
        )
        self.assertIn(
            "var.iam_deny_guardrails.platform_boundary_exception_principals",
            vars_block,
        )

        perms = _extract_list_permissions(
            tf_text, "_tenant_platform_boundary_denied_permissions"
        )
        self.assertEqual(len(perms), 44)
        self.assertNotIn(
            "cloudresourcemanager.googleapis.com/projects.setIamPolicy",
            perms,
        )
        self.assertEqual(
            [p for p in perms if p.startswith("cloudbilling.googleapis.com/")],
            [],
        )

        # Platform boundary exceptions must exempt platform automation SAs,
        # deduplicate with distinct(concat()), and exclude
        # tenant-self-iac-sa and read-only plan SAs.
        static_match = re.search(
            r"_tenant_deny_platform_boundary_static_exceptions\s*=\s*\{"
            r"([\s\S]*?)\n  \}\n  _tenant_deny_platform_boundary_exceptions",
            tf_text,
        )
        self.assertIsNotNone(static_match)
        static_block = static_match.group(1)
        self.assertNotIn("tenant-self-iac-sa", static_block)
        self.assertNotIn("branch-network-r-sa", static_block)
        self.assertNotIn("branch-security-r-sa", static_block)
        self.assertNotIn("branch-pf-dev-r-sa", static_block)
        self.assertNotIn("branch-pf-prod-r-sa", static_block)
        self.assertIn("module.branch-network-sa.email", static_block)
        self.assertIn("module.branch-security-sa.email", static_block)
        self.assertIn("module.branch-pf-dev-sa[0].email", static_block)
        self.assertIn("module.branch-pf-prod-sa[0].email", static_block)
        self.assertRegex(
            tf_text,
            r"_tenant_deny_platform_boundary_exceptions\s*=\s*\{\s*"
            r"for k, _ in local\.tenant_envs : k => distinct\(concat\(",
        )

        self.assertIn("tenant_platform_boundary", readme)
        self.assertIn("platform_boundary_exception_principals", readme)
        self.assertIn("tenant-self-iac-sa", readme)
        self.assertIn("4-tenant-factory", readme)

    def test_stage2b_uses_project_module_tag_condition_and_full_verbs(self):
        iam_deny_tf = (_STAGE2B_DIR / "iam-deny.tf").read_text(encoding="utf-8")
        net_vdss_tf = (_STAGE2B_DIR / "net-vdss.tf").read_text(encoding="utf-8")
        vars_block = _extract_variable_block(
            _STAGE2B_DIR, "iam_deny_guardrails"
        )

        self.assertIn("tags = local._ngfw_bootstrap_project_tags", net_vdss_tf)
        self.assertIn(
            'source                  = "../../../modules/project"',
            iam_deny_tf,
        )
        self.assertIn(
            "iam_by_principals_additive = local._ngfw_bootstrap_readonly_iam",
            iam_deny_tf,
        )
        self.assertRegex(
            iam_deny_tf,
            r"iam_deny_policies\s*=\s*local\._ngfw_bootstrap_deny_policies",
        )
        # Denial conditions only support resource tag CEL functions.
        self.assertIn("resource.matchTag(", iam_deny_tf)
        self.assertNotIn("resource.name.startsWith", iam_deny_tf)
        # Expanded storage verbs and tag-binding removal must be denied.
        for perm in (
            "storage.googleapis.com/buckets.deleteTagBinding",
            "storage.googleapis.com/buckets.createTagBinding",
            "storage.googleapis.com/buckets.relocate",
            "storage.googleapis.com/folders.create",
            "storage.googleapis.com/multipartUploads.abort",
            "storage.googleapis.com/objects.createContext",
        ):
            self.assertIn(f'"{perm}"', iam_deny_tf)
        # Tag binding tracks bucket replacement and deny policy waits on all
        # bootstrap objects plus the bucket IAM binding.
        self.assertIn(
            'resource "terraform_data" "ngfw_bootstrap_bucket_ids"',
            iam_deny_tf,
        )
        self.assertIn("replace_triggered_by = [", iam_deny_tf)
        for dep in (
            "google_storage_bucket_iam_binding.binding",
            "google_storage_bucket_object.bootstrap_xml",
            "google_storage_bucket_object.config_folders",
            "google_storage_bucket_object.content_folders",
            "google_storage_bucket_object.init_cfg",
            "google_storage_bucket_object.license_folders",
            "google_storage_bucket_object.software_folders",
        ):
            self.assertIn(dep, iam_deny_tf)
        # roles/iam.denyReviewer is org-scoped only in GCP and must never be
        # bound on the VDSS host project; networking-r retains tagViewer.
        self.assertNotIn('"roles/iam.denyReviewer"', iam_deny_tf)
        self.assertIn('"roles/resourcemanager.tagViewer"', iam_deny_tf)
        # Exempt only specific NGFW SA and ServiceAgent set, never all SAs, and
        # deduplicate manually listed ServiceAgent entries with distinct().
        self.assertIn("module.ngfw-service-account.email", iam_deny_tf)
        self.assertIn("/type/ServiceAgent", iam_deny_tf)
        self.assertNotIn("/type/ServiceAccount", iam_deny_tf)
        self.assertRegex(
            iam_deny_tf,
            r"_ngfw_bootstrap_exception_principals\s*=\s*distinct\(concat\(",
        )
        self.assertNotIn("attribute.repository", iam_deny_tf)
        # Fail-closed validation rejects null and whitespace-only networking SA.
        self.assertIn(
            "try(length(trimspace("
            "var.service_accounts.networking)) > 0, false)",
            vars_block,
        )

    def test_stage3_enforces_acm_lockdown_and_auto_exempts_security_sa(self):
        iam_deny_tf = (_STAGE3_DIR / "iam-deny.tf").read_text(encoding="utf-8")
        vars_block = _extract_variable_block(_STAGE3_DIR, "iam_deny_guardrails")
        sa_block = _extract_variable_block(_STAGE3_DIR, "service_accounts")

        self.assertIn(
            'resource "google_iam_deny_policy" "acm_lockdown"', iam_deny_tf
        )
        self.assertIn(
            "count        = var.iam_deny_guardrails.enabled ? 1 : 0",
            iam_deny_tf,
        )
        self.assertIn(
            'urlencode(\n    "cloudresourcemanager.googleapis.com/'
            '${local._acm_deny_parent}"',
            iam_deny_tf,
        )
        self.assertIn("security             = optional(string)", sa_block)
        self.assertIn("security-r           = optional(string)", sa_block)
        self.assertIn("try(var.service_accounts.security, null)", iam_deny_tf)
        self.assertRegex(
            iam_deny_tf,
            r"_acm_exception_principals\s*=\s*distinct\(concat\(",
        )
        self.assertNotIn('"roles/iam.denyReviewer"', iam_deny_tf)
        self.assertIn(
            "try(length(trimspace(var.service_accounts.security)) > 0, false)",
            vars_block,
        )
        self.assertIn(
            "length(var.iam_deny_guardrails.exception_principals) > 0",
            vars_block,
        )
        self.assertNotIn("attribute.repository", iam_deny_tf)

    def test_stage4_enforces_tenant_lockdown_platform_boundary_and_parity(
        self,
    ):
        stage1_tf = (_STAGE1_DIR / "branch-tenants.tf").read_text(
            encoding="utf-8"
        )
        stage4_tf = (_STAGE4_DIR / "iam-deny.tf").read_text(encoding="utf-8")
        stage4_outputs = (_STAGE4_DIR / "outputs.tf").read_text(
            encoding="utf-8"
        )
        vars_block = _extract_variable_block(_STAGE4_DIR, "iam_deny_guardrails")
        readme = (_STAGE4_DIR / "README.md").read_text(encoding="utf-8")

        self.assertIn(
            'resource "google_iam_deny_policy" "tenant_baseline_lockdown"',
            stage4_tf,
        )
        self.assertIn('name         = "tenant-baseline-lockdown"', stage4_tf)
        self.assertIn(
            '"cloudresourcemanager.googleapis.com/folders/${folder_num}"',
            stage4_tf,
        )
        self.assertIn('output "iam_deny_policy_ids"', stage4_outputs)
        # roles/iam.denyAdmin and roles/iam.denyReviewer are org-scoped only.
        self.assertNotIn('"roles/iam.denyAdmin"', stage4_tf)
        self.assertNotIn('"roles/iam.denyReviewer"', stage4_tf)

        # Exact Stage 1 permission parity for all shared tenant guardrail lists.
        for local_name in (
            "_tenant_kms_destruction_denied_permissions",
            "_tenant_kms_iam_denied_permissions",
            "_tenant_gke_fleet_denied_permissions",
            "_tenant_sa_impersonation_denied_permissions",
        ):
            with self.subTest(local_name=local_name):
                self.assertEqual(
                    _extract_list_permissions(stage4_tf, local_name),
                    _extract_list_permissions(stage1_tf, local_name),
                )

        pb_perms = _extract_list_permissions(
            stage4_tf, "_tenant_platform_boundary_denied_permissions"
        )
        self.assertEqual(len(pb_perms), 44)
        self.assertEqual(
            [
                p
                for p in pb_perms
                if p.startswith("cloudbilling.googleapis.com/")
            ],
            [],
        )
        self.assertNotIn(
            "cloudresourcemanager.googleapis.com/projects.setIamPolicy",
            pb_perms,
        )

        # Safe defaults, lockout prevention, and all-rules-false rejection.
        self.assertRegex(
            vars_block,
            r"kms_key_destruction\s*=\s*optional\(bool,\s*true\)",
        )
        self.assertRegex(
            vars_block,
            r"kms_iam_lockdown\s*=\s*optional\(bool,\s*true\)",
        )
        self.assertRegex(
            vars_block,
            r"tenant_gke_fleet_registration\s*=\s*optional\(bool,\s*true\)",
        )
        self.assertRegex(
            vars_block,
            r"sa_impersonation_lockdown\s*=\s*optional\(bool,\s*false\)",
        )
        self.assertRegex(
            vars_block,
            r"tenant_platform_boundary\s*=\s*optional\(bool,\s*false\)",
        )
        self.assertIn(
            "var.iam_deny_guardrails.sa_impersonation_tag != null",
            vars_block,
        )
        self.assertIn(
            "trimspace(var.iam_deny_guardrails.stage_service_account)",
            vars_block,
        )
        self.assertIn("distinct(concat(", stage4_tf)
        self.assertIn("/type/ServiceAgent", stage4_tf)
        self.assertNotIn("attribute.repository", stage4_tf)
        self.assertIn("tenant_platform_boundary", readme)
        self.assertIn("platform_boundary_exception_principals", readme)

    def test_readmes_document_guardrails_and_deny_admin_prerequisite(self):
        for stage_dir in (_STAGE1_DIR, _STAGE2B_DIR, _STAGE3_DIR, _STAGE4_DIR):
            with self.subTest(stage=stage_dir.name):
                readme = (stage_dir / "README.md").read_text(encoding="utf-8")
                vars_block = _extract_variable_block(
                    stage_dir, "iam_deny_guardrails"
                )
                self.assertIn("### IAM Deny guardrails", readme)
                self.assertIn("iam_deny_guardrails", readme)
                self.assertIn("roles/iam.denyAdmin", readme)
                self.assertIn("roles/iam.denyReviewer", readme)
                self.assertIn("organization scope", readme)
                self.assertIn("principal://goog/subject/<email>", readme)
                self.assertIn("roles/iam.denyAdmin", vars_block)
                self.assertIn("roles/iam.denyReviewer", vars_block)
                self.assertIn("organization scope", vars_block)

        for stage_dir in (_STAGE1_DIR, _STAGE4_DIR):
            with self.subTest(quota_doc=stage_dir.name):
                stage_readme = (stage_dir / "README.md").read_text(
                    encoding="utf-8"
                )
                self.assertIn("-parallelism=1", stage_readme)
                self.assertIn("5 Read", stage_readme)


if __name__ == "__main__":
    unittest.main()
