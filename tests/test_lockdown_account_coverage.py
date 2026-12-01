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

"""Checks that sa_lockdown.sh reaches every Stage 0 and Stage 1 account.

sa_lockdown.sh disables the accounts that the 0-bootstrap and 1-resman stages
write under "service_accounts" in their tfvars files. An account that a stage
creates and does not write there stays enabled after the lockdown.
"""

import pathlib
import re
import unittest

_STAGES_DIR = pathlib.Path(__file__).resolve().parents[1] / "fast/stages-aw"
_BOOTSTRAP_DIR = _STAGES_DIR / "0-bootstrap"
_RESMAN_DIR = _STAGES_DIR / "1-resman"
_SECURITY_DIR = _STAGES_DIR / "3-security"

# Only tenant-self-iac-sa is excluded from sa_lockdown.sh: it lives in the
# tenant-managed IaC project (<prefix>-<env>-<tenant>-iac-core-0) for Day-2
# tenant autonomy as documented in fast/stages-aw/3-security/README.md, whereas
# tenant-core-sa in branch-tenants.tf must be exported and locked down.
_EXCLUDED_BRANCH_ACCOUNT_MODULES = frozenset({"tenant-self-iac-sa"})

_MODULE_BLOCK = re.compile(
    r'^module "(?P<name>[^"]+)" \{\n(?P<body>.*?)^\}', re.MULTILINE | re.DOTALL
)
_STATIC_KEY = re.compile(r"^\s+(?P<key>[a-z0-9-]+)\s+=", re.MULTILINE)


def _read(path):
    return path.read_text(encoding="utf-8")


def _resman_service_accounts_block():
    """Returns the local.service_accounts expression of the 1-resman stage."""
    match = re.search(
        r"^  service_accounts = merge\(\n(?P<body>.*?)^  \)$",
        _read(_RESMAN_DIR / "outputs.tf"),
        re.MULTILINE | re.DOTALL,
    )
    if match is None:
        raise AssertionError("local.service_accounts not found in 1-resman.")
    return match.group("body")


def _resman_static_keys():
    """Returns the static keys of local.service_accounts in 1-resman."""
    static_map = _resman_service_accounts_block().split("},", 1)[0]
    return set(_STATIC_KEY.findall(static_map))


def _bootstrap_service_accounts_block():
    """Returns the automation.service_accounts expression of 0-bootstrap."""
    match = re.search(
        r"^    automation = \{\n.*?^      service_accounts = merge\(\n"
        r"(?P<body>.*?)^      \)$",
        _read(_BOOTSTRAP_DIR / "outputs.tf"),
        re.MULTILINE | re.DOTALL,
    )
    if match is None:
        raise AssertionError("service_accounts not found in 0-bootstrap.")
    return match.group("body")


def _bootstrap_static_keys():
    """Returns the service_accounts keys in the 0-bootstrap tfvars file."""
    return set(_STATIC_KEY.findall(_bootstrap_service_accounts_block()))


def _lockdown_names():
    """Returns the VALID_NAMES entries of sa_lockdown.sh."""
    match = re.search(
        r"^VALID_NAMES=\(\n(?P<body>.*?)^\)$",
        _read(_SECURITY_DIR / "sa_lockdown.sh"),
        re.MULTILINE | re.DOTALL,
    )
    if match is None:
        raise AssertionError("VALID_NAMES not found in sa_lockdown.sh.")
    return re.findall(r'"([^"]+)"', match.group("body"))


def _resman_branch_accounts():
    """Returns module name to body for the 1-resman branch accounts."""
    accounts = {}
    for path in sorted(_RESMAN_DIR.glob("branch-*.tf")):
        for match in _MODULE_BLOCK.finditer(_read(path)):
            name = match.group("name")
            if name in _EXCLUDED_BRANCH_ACCOUNT_MODULES:
                continue
            if 'modules/iam-service-account"' in match.group("body"):
                accounts[name] = match.group("body")
    return accounts


class TestLockdownAccountCoverage(unittest.TestCase):
    def test_envs_account_is_written_to_tfvars(self):
        self.assertRegex(
            _resman_service_accounts_block(),
            r"(?m)^\s+envs\s+= "
            r"try\(module\.branch-envs-sa\[0\]\.email, null\)$",
        )

    def test_envs_account_matches_expected_module(self):
        body = _resman_branch_accounts()["branch-envs-sa"]
        self.assertRegex(body, r'(?m)^\s+name\s+= "prod-resman-envs-0"$')
        self.assertRegex(
            body, r"(?m)^\s+count\s+= var\.fast_features\.envs \? 1 : 0$"
        )

    def test_every_branch_account_is_written_to_tfvars(self):
        block = _resman_service_accounts_block()
        accounts = _resman_branch_accounts()
        self.assertGreaterEqual(len(accounts), 25)
        missing = [
            name
            for name in accounts
            if not re.search(
                r"module\." + re.escape(name) + r"\b[^\n]*\bemail\b", block
            )
        ]
        self.assertEqual(
            [],
            missing,
            "1-resman creates these accounts and does not write them to "
            "service_accounts, so sa_lockdown.sh cannot disable them.",
        )

    def test_lockdown_names_match_stage_keys(self):
        names = _lockdown_names()
        self.assertEqual(len(names), len(set(names)))
        self.assertEqual(
            _bootstrap_static_keys() | _resman_static_keys(), set(names)
        )

    def test_lockdown_names_include_envs(self):
        self.assertIn("envs", _lockdown_names())
        self.assertIn("envs", _resman_static_keys())

    def test_cicd_accounts_stay_out_of_tfvars(self):
        # The 3-security README.md file documents that the "-1" and "-1r"
        # CI/CD accounts stay enabled. Update that section when this changes.
        self.assertNotIn("-cicd", _resman_service_accounts_block())
        self.assertEqual(
            {
                "bootstrap",
                "bootstrap-r",
                "resman",
                "resman-r",
                "policy",
                "policy-r",
            },
            _bootstrap_static_keys(),
        )
        self.assertNotIn("-cicd", _bootstrap_service_accounts_block())
        for name in _lockdown_names():
            self.assertNotRegex(name, r"-1r?$")

    def test_guardrail_pipeline_accounts_are_written_only_when_enabled(self):
        # The policy-0 and policy-0r guardrail pipeline accounts reach the
        # tfvars file, and so sa_lockdown.sh, only when the pipeline is on.
        block = _bootstrap_service_accounts_block()
        self.assertRegex(
            block,
            r"(?ms)^\s+!var\.guardrail_pipeline\.enabled \? \{\} : \{\n"
            r"\s+policy\s+= module\.automation-tf-policy-sa\[0\]\.email\n"
            r"\s+policy-r\s+= module\.automation-tf-policy-r-sa\[0\]\.email\n",
        )
        self.assertIn("policy", _lockdown_names())
        self.assertIn("policy-r", _lockdown_names())

    def test_validation_checks_envs_account(self):
        self.assertIn(
            "prod-resman-envs-0", _read(_SECURITY_DIR / "validation.sh")
        )

    def test_tenant_core_account_is_written_to_tfvars(self):
        self.assertRegex(
            _resman_service_accounts_block(),
            r"for k, v in module\.tenant-core-sa : "
            r'"tenant-core-\$\{lower\(k\)\}" => v\.email',
        )

    def test_tenant_core_account_matches_expected_module(self):
        body = _resman_branch_accounts()["tenant-core-sa"]
        self.assertRegex(
            body,
            r'(?m)^\s+name\s+= lower\("tn-\$\{each\.key\}-prod-0"\)$',
        )

    def test_lockdown_and_validation_cover_tenant_core_accounts(self):
        sa_lockdown = _read(_SECURITY_DIR / "sa_lockdown.sh")
        validation = _read(_SECURITY_DIR / "validation.sh")
        self.assertIn('TENANT_CORE_PREFIX="tenant-core-"', sa_lockdown)
        self.assertIn('TENANT_CORE_PREFIX="tenant-core-"', validation)
        self.assertIn("tn-[^@]+-prod-0", validation)

    def test_tenant_self_iac_exception_documented_and_excluded(self):
        self.assertIn(
            'module "tenant-self-iac-sa"',
            _read(_RESMAN_DIR / "branch-tenants.tf"),
        )
        self.assertNotIn("tenant-self-iac-sa", _resman_branch_accounts())
        self.assertNotIn("tenant-self-iac-sa", _resman_service_accounts_block())
        readme = _read(_SECURITY_DIR / "README.md")
        self.assertIn("<env>-<tenant>-iac-0", readme)
        self.assertIn("gcloud iam service-accounts disable", readme)


if __name__ == "__main__":
    unittest.main()
