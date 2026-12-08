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

"""Checks Stage 0 folder org policy attachment."""

import pathlib
import re
import unittest

import yaml

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_BOOTSTRAP_DIR = _REPO_ROOT / "fast/stages-aw/0-bootstrap"
_ORG_TF = _BOOTSTRAP_DIR / "organization.tf"
_AW_POLICIES_DIR = _BOOTSTRAP_DIR / "data/assured-workloads"
_UPGRADING_MD = _REPO_ROOT / "docs/upgrades/upgrade-v7.md"
_PLACEHOLDER_RE = re.compile(r"\$\{[^}]+\}")
_AW_IL5_POLICIES = (
    "compute.disableGlobalCloudArmorPolicy",
    "compute.disableGlobalLoadBalancing",
    "compute.setNewProjectDefaultToZonalDNSOnly",
    "compute.skipDefaultNetworkCreation",
    "gcp.resourceLocations",
    "gcp.restrictCmekCryptoKeyProjects",
    "gcp.restrictNonCmekServices",
    "gcp.restrictServiceUsage",
    "gcp.restrictTLSVersion",
    "iam.automaticIamGrantsForDefaultServiceAccounts",
    "iam.disableServiceAccountKeyCreation",
    "storage.publicAccessPrevention",
)
_AW_DEFAULT_POLICIES = (
    "gcp.resourceLocations",
    "gcp.restrictServiceUsage",
    "gcp.restrictTLSVersion",
)
_AW_FEDRAMP_MODERATE_POLICIES = (
    "compute.requireOsLogin",
    "gcp.resourceLocations",
    "gcp.restrictServiceUsage",
    "gcp.restrictTLSVersion",
)
_AW_FEDRAMP_HIGH_POLICIES = (
    "compute.disableGlobalCloudArmorPolicy",
    "compute.disableGlobalLoadBalancing",
    "compute.requireOsLogin",
    "gcp.resourceLocations",
    "gcp.restrictServiceUsage",
    "gcp.restrictTLSVersion",
)
_AW_IL4_POLICIES = (
    "compute.disableGlobalCloudArmorPolicy",
    "compute.disableGlobalLoadBalancing",
    "gcp.resourceLocations",
    "gcp.restrictServiceUsage",
    "gcp.restrictTLSVersion",
)
# Assured Workloads sets cloudkms.allowedProtectionLevels on IL4 and IL5
# folders; it is not part of the historical v7.x upgrade guide list above.
_AW_KMS_PROTECTION_LEVELS = "cloudkms.allowedProtectionLevels"
_AW_REGIME_EXPECTED = {
    "_default": _AW_DEFAULT_POLICIES,
    "fedramp_high": _AW_FEDRAMP_HIGH_POLICIES,
    "fedramp_moderate": _AW_FEDRAMP_MODERATE_POLICIES,
    "il2": _AW_FEDRAMP_HIGH_POLICIES,
    "il4": (_AW_KMS_PROTECTION_LEVELS, *_AW_IL4_POLICIES),
    "il5": (_AW_KMS_PROTECTION_LEVELS, *_AW_IL5_POLICIES),
}


def _block(text, header):
    pattern = re.compile(
        r"^" + re.escape(header) + r"\s*\{.*?^\}", re.MULTILINE | re.DOTALL
    )
    match = pattern.search(text)
    if match is None:
        raise AssertionError(f"Block not found: {header}")
    return match.group(0)


def _render_custom_policy_template(text):
    """Simulates templatefile() rendering for custom org policy YAML."""
    rendered = re.sub(
        r"%\{\s*for\s+domain\s+in\s+allowed_domains\s*~?\s*\}\n"
        r"([\s\S]*?)"
        r"%\{\s*endfor\s*~?\s*\}\n?",
        lambda m: m.group(1).replace("${domain}", "C01234567"),
        text,
    )
    rendered = re.sub(
        r"%\{\s*for\s+producer\s+in\s+allowed_vpc_peering_producers\s*~?\s*\}\n"
        r"([\s\S]*?)"
        r"%\{\s*endfor\s*~?\s*\}\n?",
        lambda m: m.group(1).replace(
            "${producer}", "under:folders/832634261155"
        ),
        rendered,
    )
    lines = []
    in_else = False
    for line in rendered.splitlines():
        stripped = line.strip()
        if stripped.startswith("%{ if "):
            in_else = False
            continue
        if stripped.startswith("%{ else"):
            in_else = True
            continue
        if stripped.startswith("%{ endif"):
            in_else = False
            continue
        if not in_else:
            lines.append(line)
    rendered = "\n".join(lines) + "\n"
    replacements = {
        "${organization_id}": "123456789012",
        "${domain_name}": "example.com",
        "${customer_id}": "C01234567",
        "${drs_tag_name}": "123456789012/org-policies",
        "${regime}": "IL5",
    }
    for key, val in replacements.items():
        rendered = rendered.replace(key, val)
    return rendered


class TestBootstrapFolderOrgPolicies(unittest.TestCase):
    def setUp(self):
        self.text = _ORG_TF.read_text(encoding="utf-8")
        self.root_folder = _block(self.text, 'module "root-folder-config"')

    def test_deploy_root_folder_config_includes_org_policies(self):
        self.assertRegex(
            self.text,
            r"deploy_root_folder_config\s*=\s*\([\s\S]*?"
            r"!var\.deploy_org_resources\.org_policies[\s\S]*?\)",
        )

    def test_root_folder_config_filters_org_policies_without_factory(self):
        self.assertRegex(
            self.root_folder,
            r"org_policies\s*=\s*\(\s*"
            r"var\.deploy_org_resources\.org_policies\s*\|\|\s*"
            r"var\.bootstrap_user\s*!=\s*null\s*\?\s*null\s*:\s*"
            r"local\._root_folder_org_policies\s*\)",
        )
        self.assertRegex(
            self.text,
            r"_root_folder_org_policies\s*=\s*\{\s*"
            r"for\s+k,\s*v\s+in\s+local\.org_policies\s*:\s*k\s*=>\s*v\s+"
            r"if\s*\(\s*local\.enforce_folder_custom_constraints\s*\|\|\s*"
            r'!startswith\(trimprefix\(k,\s*"dry_run:"\),\s*"custom\."\)\s*\)\s*&&\s*'
            r'!contains\(local\.org_only_policies,\s*trimprefix\(k,\s*"dry_run:"\)\)\s*&&\s*'
            r'!contains\(local\.aw_managed_policies,\s*trimprefix\(k,\s*"dry_run:"\)\)\s*'
            r"\}",
        )
        self.assertNotIn("factories_config", self.root_folder)

    def test_aw_managed_policies_protect_enclave_baseline_constraints(self):
        self.assertRegex(
            self.text,
            r"_aw_regime_key\s*=\s*trimprefix\(\s*"
            r"lower\(var\.assured_workloads\.regime\),\s*"
            r'"data_boundary_for_"\s*\)',
        )
        self.assertRegex(
            self.text,
            r"_aw_regime_file\s*=\s*format\(\s*"
            r'"%s/data/assured-workloads/%s\.yaml",\s*'
            r"path\.module,\s*"
            r"local\._aw_regime_key\s*\)",
        )
        self.assertRegex(
            self.text,
            r"aw_managed_policies\s*=\s*\(\s*"
            r"var\.assured_workloads\.regime\s*==\s*"
            r'"COMPLIANCE_REGIME_UNSPECIFIED"\s*'
            r"\?\s*\[\s*\]\s*:\s*coalesce\(\s*try\(\s*yamldecode\(file\(\s*"
            r'can\(regex\("\^\[a-z0-9\]\[a-z0-9_\]\*\$",\s*'
            r"local\._aw_regime_key\)\)\s*&&\s*"
            r"fileexists\(local\._aw_regime_file\)\s*"
            r"\?\s*local\._aw_regime_file\s*"
            r':\s*"\$\{path\.module\}/data/assured-workloads/_default\.yaml"\s*'
            r"\)\)\.managed_policies,\s*\[\s*\]\s*\),\s*\[\s*\]\s*\)\s*\)",
        )
        found_files = {p.stem for p in _AW_POLICIES_DIR.glob("*.yaml")}
        self.assertEqual(found_files, set(_AW_REGIME_EXPECTED))
        for regime, expected in _AW_REGIME_EXPECTED.items():
            with self.subTest(regime=regime):
                path = _AW_POLICIES_DIR / f"{regime}.yaml"
                data = yaml.safe_load(path.read_text(encoding="utf-8"))
                self.assertIsInstance(data, dict)
                constraints = data.get("managed_policies")
                self.assertIsInstance(constraints, list)
                self.assertEqual(len(constraints), len(set(constraints)))
                self.assertFalse(
                    any(c.startswith("constraints/") for c in constraints)
                )
                self.assertEqual(constraints, sorted(constraints))
                self.assertEqual(tuple(constraints), expected)

    def test_upgrading_guide_excludes_aw_managed_policies_from_imports(self):
        # Verifies the historical v7.x upgrade guide's 12-constraint IL5 list.
        upgrading = _UPGRADING_MD.read_text(encoding="utf-8")
        match = re.search(
            r"^- In `0-bootstrap` when "
            r"`deploy_org_resources\.org_policies = false`"
            r"[\s\S]*?(?=^- In `1-resman`)",
            upgrading,
            re.MULTILINE,
        )
        self.assertIsNotNone(match)
        section = match.group(0)
        for constraint in _AW_IL5_POLICIES:
            with self.subTest(constraint=constraint):
                self.assertIn(f"`{constraint}`", section)
        self.assertIn("Do not import those 12 constraints", section)
        self.assertIn("moved", section)
        self.assertIn("removed", section)
        imported = re.findall(
            r"import\s*\{[\s\S]*?"
            r'google_org_policy_policy\.default\["([^"]+)"\][\s\S]*?\}',
            section,
        )
        self.assertEqual(imported, ["compute.requireOsLogin"])
        for constraint in imported:
            self.assertNotIn(constraint, _AW_IL5_POLICIES)

    def test_root_folder_config_omits_scalar_context_condition_vars(self):
        self.assertNotIn("condition_vars", self.root_folder)

    def test_folder_policies_have_no_custom_or_unresolved_placeholders(self):
        merged = {}
        policy_dir = _BOOTSTRAP_DIR / "data/org-policies"
        for path in sorted(policy_dir.glob("*_policy.yaml")):
            data = yaml.safe_load(path.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                merged.update(data)
        custom_dir = _BOOTSTRAP_DIR / "data/custom-org-policies"
        for path in sorted(custom_dir.glob("*_policy.yaml")):
            rendered = _render_custom_policy_template(
                path.read_text(encoding="utf-8")
            )
            data = yaml.safe_load(rendered)
            if isinstance(data, dict):
                merged.update(data)

        org_only_policies = {"resourcemanager.accessBoundaries"}
        # Check the full non-custom, non-org-only policy set because
        # COMPLIANCE_REGIME_UNSPECIFIED still attaches all of these on
        # root-folder-config.
        folder_policies = {
            k: v
            for k, v in merged.items()
            if not k.removeprefix("dry_run:").startswith("custom.")
            and k.removeprefix("dry_run:") not in org_only_policies
        }
        self.assertTrue(folder_policies)

        dumped = yaml.safe_dump(folder_policies)
        self.assertEqual(
            _PLACEHOLDER_RE.findall(dumped),
            [],
            f"Unresolved placeholders in folder policies: {dumped}",
        )


if __name__ == "__main__":
    unittest.main()
