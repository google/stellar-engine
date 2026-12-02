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

"""Guardrail tests for cross-stage Terraform state bucket IAM lockdown."""

import pathlib
import re
import unittest

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_BOOTSTRAP_DIR = _REPO_ROOT / "fast/stages-aw/0-bootstrap"
_RESMAN_DIR = _REPO_ROOT / "fast/stages-aw/1-resman"
_STAGE2B_DIR = _REPO_ROOT / "fast/stages-aw/2-networking-b-il5-ngfw"

_MODULE_BLOCK_RE = re.compile(
    r'module\s+"([^"]+)"\s*\{[\s\S]*?\n\}', re.MULTILINE
)


def _extract_module_block(text: str, module_name: str) -> str:
    pattern = re.compile(
        rf'module\s+"{re.escape(module_name)}"\s*\{{[\s\S]*?\n\}}',
        re.MULTILINE,
    )
    match = pattern.search(text)
    if match is None:
        raise AssertionError(f'Module block "{module_name}" not found')
    return match.group(0)


def _extract_assignment_block(text: str, attr_name: str) -> str:
    start = re.search(
        rf"^\s+{re.escape(attr_name)}\s*=\s*(?:merge\s*)?([{{(])",
        text,
        re.M,
    )
    if start is None:
        raise AssertionError(f'Assignment "{attr_name} = {{" not found')
    open_ch = start.group(1)
    close_ch = "}" if open_ch == "{" else ")"
    depth = 0
    pos = start.end() - 1
    while pos < len(text):
        char = text[pos]
        if char == open_ch:
            depth += 1
        elif char == close_ch:
            depth -= 1
            if depth == 0:
                return text[start.start() : pos + 1]
        pos += 1
    raise AssertionError(f'Unclosed block for "{attr_name}"')


def _count_cel_logical_ops(expr: str) -> int:
    # Count &&, ||, and unary ! (excluding !=) toward IAM's 12-operator cap.
    return len(re.findall(r"&&|\|\||!(?!=)", expr))


class TestTfstateBucketLockdown(unittest.TestCase):
    def test_stage0_automation_project_closes_storage_leaks(self):
        automation_tf = (_BOOTSTRAP_DIR / "automation.tf").read_text(
            encoding="utf-8"
        )
        project_block = _extract_module_block(
            automation_tf, "automation-project"
        )
        iam_block = _extract_assignment_block(project_block, "iam")
        self.assertNotIn('"roles/storage.admin"', iam_block)
        self.assertNotIn("storage_viewer", iam_block)
        self.assertNotIn('"roles/storage.objectViewer"', iam_block)
        self.assertIn('"roles/iam.securityReviewer"', iam_block)
        self.assertIn(
            "module.automation-tf-bootstrap-r-sa.iam_email", iam_block
        )
        self.assertIn("module.automation-tf-resman-r-sa.iam_email", iam_block)

        bindings_block = _extract_assignment_block(
            project_block, "iam_bindings"
        )
        self.assertIn("storage_admin_resman = {", bindings_block)
        self.assertIn('role    = "roles/storage.admin"', bindings_block)
        self.assertIn(
            "expression  = local._resman_storage_admin_expression",
            bindings_block,
        )

        self.assertIn(
            "resource.service != 'storage.googleapis.com' ||", automation_tf
        )
        self.assertIn(
            "resource.type != 'storage.googleapis.com/Object'", automation_tf
        )
        self.assertIn("local._bootstrap_gcs_bucket", automation_tf)
        self.assertIn("local._checklist_gcs_bucket", automation_tf)

        rendered_storage_cel = (
            "resource.service != 'storage.googleapis.com' || "
            "(resource.type != 'storage.googleapis.com/Object' && "
            "!(resource.name == 'projects/_/buckets/b' || "
            "resource.name.startsWith('projects/_/buckets/b/') || "
            "resource.name == 'projects/_/buckets/c' || "
            "resource.name.startsWith('projects/_/buckets/c/')))"
        )
        self.assertLessEqual(_count_cel_logical_ops(rendered_storage_cel), 12)

    def test_stage0_devops_cel_excludes_bootstrap_resman_and_cicd_sas(self):
        automation_tf = (_BOOTSTRAP_DIR / "automation.tf").read_text(
            encoding="utf-8"
        )
        for sa_ref in (
            "module.automation-tf-bootstrap-sa.email",
            "module.automation-tf-bootstrap-r-sa.email",
            "module.automation-tf-resman-sa.email",
            "module.automation-tf-resman-r-sa.email",
            'try(module.automation-tf-cicd-sa["bootstrap"].email, null)',
            'try(module.automation-tf-cicd-r-sa["bootstrap"].email, null)',
            'try(module.automation-tf-cicd-sa["resman"].email, null)',
            'try(module.automation-tf-cicd-r-sa["resman"].email, null)',
        ):
            self.assertIn(sa_ref, automation_tf)

        project_block = _extract_module_block(
            automation_tf, "automation-project"
        )
        sa_admin = _extract_assignment_block(project_block, "sa_admin_scoped")
        sa_token = _extract_assignment_block(
            project_block, "sa_token_creator_devops"
        )
        self.assertIn("local._exclude_stage0_sa_expression", sa_admin)
        self.assertIn("local._exclude_stage0_sa_expression", sa_token)

        max_sa_cel = "!(%s)" % " || ".join(
            f"resource.name.endsWith('/serviceAccounts/sa-{i}@p.iam')"
            for i in range(8)
        )
        self.assertLessEqual(_count_cel_logical_ops(max_sa_cel), 12)

    def test_stage0_buckets_zero_legacy_object_roles_and_pin_managers(self):
        automation_tf = (_BOOTSTRAP_DIR / "automation.tf").read_text(
            encoding="utf-8"
        )
        checklist_tf = (_BOOTSTRAP_DIR / "checklist.tf").read_text(
            encoding="utf-8"
        )
        self.assertIn('"roles/storage.legacyObjectOwner"  = []', automation_tf)
        self.assertIn('"roles/storage.legacyObjectReader" = []', automation_tf)
        self.assertIn('"roles/storage.legacyBucketOwner"', automation_tf)
        self.assertIn('"roles/storage.legacyBucketReader"', automation_tf)

        for tf_text, bucket_name in (
            (automation_tf, "automation-tf-output-gcs"),
            (automation_tf, "automation-tf-bootstrap-gcs"),
            (automation_tf, "automation-tf-resman-gcs"),
            (checklist_tf, "automation-tf-checklist-gcs"),
        ):
            with self.subTest(bucket=bucket_name):
                block = _extract_module_block(tf_text, bucket_name)
                self.assertIn("local.state_bucket_legacy_object_roles", block)
                self.assertIn("local.state_bucket_managers", block)

        output_block = _extract_module_block(
            automation_tf, "automation-tf-output-gcs"
        )
        self.assertNotIn('"roles/storage.objectAdmin"', output_block)
        self.assertNotIn('"roles/storage.objectViewer"', output_block)

    def test_stage1_every_gcs_bucket_and_tenant_project_locked_down(self):
        main_tf = (_RESMAN_DIR / "main.tf").read_text(encoding="utf-8")
        self.assertIn('"roles/storage.legacyObjectOwner"  = []', main_tf)
        self.assertIn('"roles/storage.legacyObjectReader" = []', main_tf)
        self.assertIn('"roles/storage.legacyBucketOwner"', main_tf)
        self.assertIn('"roles/storage.legacyBucketReader"', main_tf)

        gcs_modules = []
        for tf_path in sorted(_RESMAN_DIR.glob("*.tf")):
            content = tf_path.read_text(encoding="utf-8")
            for match in _MODULE_BLOCK_RE.finditer(content):
                block = match.group(0)
                if '../../../modules/gcs"' not in block:
                    continue
                mod_name = match.group(1)
                gcs_modules.append(f"{tf_path.name}:{mod_name}")
                with self.subTest(module=f"{tf_path.name}:{mod_name}"):
                    self.assertIn(
                        "local.state_bucket_legacy_object_roles", block
                    )
                    self.assertIn("local.state_bucket_managers", block)
        self.assertEqual(len(gcs_modules), 16)

        tenants_tf = (_RESMAN_DIR / "branch-tenants.tf").read_text(
            encoding="utf-8"
        )
        for project_mod in (
            "tenant-self-iac-projects",
            "tenant-self-main-projects",
        ):
            with self.subTest(project=project_mod):
                block = _extract_module_block(tenants_tf, project_mod)
                iam_block = _extract_assignment_block(block, "iam")
                self.assertNotIn("storage_viewer", iam_block)
                self.assertNotIn('"roles/storage.objectViewer"', iam_block)
                self.assertIn('"roles/iam.securityReviewer"', iam_block)

        net_tf = (_RESMAN_DIR / "branch-networking.tf").read_text(
            encoding="utf-8"
        )
        self.assertIn(
            'resource "google_folder_iam_member" '
            '"branch_network_storage_object_user"',
            net_tf,
        )
        self.assertIn('"roles/storage.objectUser"', net_tf)
        self.assertIn(
            'resource "google_folder_iam_member" '
            '"branch_network_r_storage_viewer"',
            net_tf,
        )

    def test_stage2b_ngfw_bootstrap_bucket_locks_down_legacy_roles(self):
        ngfw_tf = (_STAGE2B_DIR / "ngfw.tf").read_text(encoding="utf-8")
        bucket_iam = _extract_assignment_block(
            ngfw_tf, "_ngfw_bootstrap_bucket_iam"
        )
        self.assertIn('"roles/storage.legacyObjectOwner"  = []', bucket_iam)
        self.assertIn('"roles/storage.legacyObjectReader" = []', bucket_iam)
        self.assertIn(
            '"roles/storage.legacyBucketOwner" = compact([\n'
            '        try(local.service_accounts["networking"], null)\n'
            "      ])",
            bucket_iam,
        )
        self.assertIn(
            '"roles/storage.legacyBucketReader" = compact([\n'
            '        try(local.service_accounts["networking-r"], null)\n'
            "      ])",
            bucket_iam,
        )
        self.assertIn('"roles/storage.objectAdmin"', bucket_iam)
        self.assertIn(
            'try(trimspace(local.service_accounts["networking"]), "") != ""',
            bucket_iam,
        )
        self.assertNotIn('"roles/storage.objectViewer"', bucket_iam)

        bucket_block = _extract_module_block(ngfw_tf, "ngfw-bootstrap-bucket")
        self.assertIn(
            "iam            = local._ngfw_bootstrap_bucket_iam", bucket_block
        )


if __name__ == "__main__":
    unittest.main()
