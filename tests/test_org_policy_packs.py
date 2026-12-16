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

"""Automated lint checks for org-policy packs and Stage 0 policy YAML files."""

import json
import pathlib
import re
import unittest

import jsonschema
import yaml

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_PACKS_DIR = _REPO_ROOT / "fast/assets/org-policy-packs"
_PACK_CONSTRAINTS_DIR = _PACKS_DIR / "custom-constraints-dry-run/constraints"
_STAGE0_ORG_POLICIES_DIR = (
    _REPO_ROOT / "fast/stages-aw/0-bootstrap/data/org-policies"
)
_STAGE0_CUSTOM_CONSTRAINTS_DIR = (
    _REPO_ROOT / "fast/stages-aw/0-bootstrap/data/custom-constraint-policies"
)
_STAGE1_DIR = _REPO_ROOT / "fast/stages-aw/1-resman"
_STAGE1_FOLDER_ORG_POLICIES_TF = _STAGE1_DIR / "folder-org-policies.tf"
_STAGE1_FOLDER_ORG_POLICY_FIXTURES = (
    _STAGE1_DIR / "tests/fixtures/folder-org-policies"
)
_SCHEMAS_DIR = _REPO_ROOT / "modules/organization-se/schemas"
_ORG_POLICIES_SCHEMA = _SCHEMAS_DIR / "org-policies.schema.json"
_CUSTOM_CONSTRAINTS_SCHEMA = (
    _SCHEMAS_DIR / "org-policy-custom-constraint.schema.json"
)

_DRY_RUN_ELIGIBLE_LEGACY_CONSTRAINTS = frozenset(
    {
        "gcp.restrictEndpointUsage",
        "gcp.restrictServiceUsage",
        "gcp.restrictTLSCipherSuites",
        "gcp.restrictTLSVersion",
    }
)

_UNGOVERNED_RESTRICT_SERVICE_USAGE_APIS = frozenset(
    {
        "billingbudgets.googleapis.com",
        "cloudasset.googleapis.com",
        "cloudbilling.googleapis.com",
        "cloudquotas.googleapis.com",
        "cloudresourcemanager.googleapis.com",
        "essentialcontacts.googleapis.com",
        "iam.googleapis.com",
        "iamcredentials.googleapis.com",
        "logging.googleapis.com",
        "monitoring.googleapis.com",
        "servicenetworking.googleapis.com",
        "serviceusage.googleapis.com",
        "stackdriver.googleapis.com",
        "storage-component.googleapis.com",
        "sts.googleapis.com",
    }
)

_DISALLOWED_NON_IL5_SERVICES = frozenset(
    {
        "bigquerydatatransfer.googleapis.com",
        "cloudfunctions.googleapis.com",
        "osconfig.googleapis.com",
    }
)

_AW_INTERNAL_REGULATORY_CONSTRAINTS = frozenset(
    {
        "compute.disableInstanceDataAccessApis",
        "pubsub.managed.disableSubscriptionMessageTransforms",
        "pubsub.managed.disableTopicMessageTransforms",
        "spanner.disableMultiRegionInstanceIfNoLocationSelected",
        "sql.restrictNoncompliantDiagnosticDataAccess",
        "sql.restrictNoncompliantResourceCreation",
    }
)

_ALLOWED_ACTION_TYPES = frozenset({"ALLOW", "DENY"})
_ALLOWED_METHOD_TYPES = frozenset({"CREATE", "UPDATE", "DELETE"})
_ALLOWED_PLACEHOLDER_IDS = frozenset({"123456789012", "987654321098"})
_ALLOWED_TICKET_PREFIXES = frozenset({"ADR", "ISSUE"})

_CONSTRAINT_KEY_RE = re.compile(
    r"^(?:dry_run:)?[a-z][a-z0-9-]*\.[a-zA-Z0-9.]+$"
)
_CUSTOM_CONSTRAINT_KEY_RE = re.compile(r"^custom\.[a-zA-Z][a-zA-Z0-9]{0,70}$")
_MANAGED_CONSTRAINT_KEY_RE = re.compile(
    r"^[a-z][a-z0-9-]*\.managed\.[a-zA-Z][a-zA-Z0-9]*$"
)
_RESOURCE_TYPE_RE = re.compile(r"^[a-z0-9.-]+\.googleapis\.com/[A-Za-z0-9]+$")
_SERVICE_API_RE = re.compile(r"^[a-z0-9][a-z0-9.-]*\.googleapis\.com$")
_TYPO_CONTRAINTS_RE = re.compile(r"contraints/", re.IGNORECASE)
_COMMENTED_PREFIXED_KEY_RE = re.compile(
    r"^\s*#\s*(?:constraints|contraints)/[^:\s]+:"
)
_TEMPLATE_EXPR_RE = re.compile(r"[\$%]\{")
_NUMERIC_ID_RE = re.compile(r"\b\d{10,13}\b")
_EMAIL_RE = re.compile(r"[\w.+-]+@([\w.-]+\.[a-zA-Z]{2,})")
_INTERNAL_DOMAIN_RE = re.compile(
    r"(?:\.(?:mil|corp\.google\.com)\b|\b(?:go|b|cl)/[a-zA-Z0-9_-]+)",
    re.IGNORECASE,
)
_TICKET_ID_RE = re.compile(r"\b([A-Z]{2,6})-\d{4,}\b")
_KMS_PQC_SOFTWARE_CONDITION_RE = re.compile(
    r"^resource\.matchTag\('<ORGANIZATION_ID>/pqc-kms', 'software-keys'\)$"
)


def is_dry_run_eligible(constraint_name):
    """Returns True when GCP Organization Policy allows dry-run."""
    return bool(
        _CUSTOM_CONSTRAINT_KEY_RE.match(constraint_name)
        or _MANAGED_CONSTRAINT_KEY_RE.match(constraint_name)
        or constraint_name in _DRY_RUN_ELIGIBLE_LEGACY_CONSTRAINTS
    )


def lint_raw_policy_text(text, rel_path):
    """Returns lint error strings found in raw YAML text and comments."""
    errors = []
    for line_no, line in enumerate(text.splitlines(), start=1):
        if _TYPO_CONTRAINTS_RE.search(line):
            errors.append(
                f"{rel_path}:{line_no}: contains 'contraints/' typo: "
                f"{line.strip()}"
            )
        if _COMMENTED_PREFIXED_KEY_RE.match(line):
            errors.append(
                f"{rel_path}:{line_no}: commented policy key uses "
                f"'constraints/' prefix instead of bare constraint name: "
                f"{line.strip()}"
            )

    bad_ids = [
        match
        for match in _NUMERIC_ID_RE.findall(text)
        if match not in _ALLOWED_PLACEHOLDER_IDS
    ]
    if bad_ids:
        errors.append(f"{rel_path}: non-placeholder numeric IDs: {bad_ids}")

    bad_emails = []
    for match in _EMAIL_RE.finditer(text):
        domain = match.group(1).lower()
        if domain != "example.com" and not (
            domain.startswith("acme-")
            and domain.endswith(".iam.gserviceaccount.com")
        ):
            bad_emails.append(match.group(0))
    if bad_emails:
        errors.append(
            f"{rel_path}: non-placeholder email addresses: {bad_emails}"
        )

    internal_hits = _INTERNAL_DOMAIN_RE.findall(text)
    if internal_hits:
        errors.append(
            f"{rel_path}: internal links or domains found: {internal_hits}"
        )

    bad_tickets = [
        match.group(0)
        for match in _TICKET_ID_RE.finditer(text)
        if match.group(1) not in _ALLOWED_TICKET_PREFIXES
    ]
    if bad_tickets:
        errors.append(
            f"{rel_path}: unexpected ticket identifiers: {bad_tickets}"
        )
    return errors


def lint_org_policy_mapping(data, rel_path, schema):
    """Validates a decoded org-policy YAML mapping and returns lint errors."""
    errors = []
    if not isinstance(data, dict):
        return [f"{rel_path}: expected YAML mapping, got {type(data).__name__}"]

    try:
        jsonschema.validate(instance=data, schema=schema)
    except jsonschema.ValidationError as exc:
        errors.append(f"{rel_path}: schema validation failed: {exc.message}")

    for raw_key, spec in data.items():
        if not isinstance(raw_key, str):
            errors.append(f"{rel_path}: non-string constraint key {raw_key!r}")
            continue
        if raw_key.startswith(("constraints/", "contraints/")):
            errors.append(
                f"{rel_path}: key {raw_key!r} must use bare constraint name "
                "without 'constraints/' prefix"
            )
            continue
        if not _CONSTRAINT_KEY_RE.match(raw_key):
            errors.append(
                f"{rel_path}: invalid constraint key syntax {raw_key!r}"
            )
            continue

        is_dry_run = raw_key.startswith("dry_run:")
        base_name = raw_key.removeprefix("dry_run:")
        if is_dry_run and not is_dry_run_eligible(base_name):
            errors.append(
                f"{rel_path}: constraint {base_name!r} does not support the "
                "'dry_run:' prefix"
            )

        if not isinstance(spec, dict):
            continue
        for rule in spec.get("rules", []):
            if not isinstance(rule, dict):
                continue
            params = rule.get("parameters")
            if params is not None:
                try:
                    json.loads(params)
                except (TypeError, json.JSONDecodeError) as exc:
                    errors.append(
                        f"{rel_path}: {raw_key} invalid JSON parameters: {exc}"
                    )
            if base_name == "gcp.restrictServiceUsage":
                errors.extend(
                    _lint_restrict_service_usage_rule(rule, raw_key, rel_path)
                )
    return errors


def _lint_restrict_service_usage_rule(rule, raw_key, rel_path):
    """Validates gcp.restrictServiceUsage allow/deny service lists."""
    errors = []
    for direction in ("allow", "deny"):
        block = rule.get(direction)
        if not isinstance(block, dict):
            continue
        values = block.get("values")
        if values is None:
            continue
        seen = set()
        for service in values:
            if not isinstance(service, str) or not _SERVICE_API_RE.match(
                service
            ):
                errors.append(
                    f"{rel_path}: {raw_key} has invalid service syntax "
                    f"{service!r}"
                )
                continue
            if service in seen:
                errors.append(
                    f"{rel_path}: {raw_key} has duplicate service {service!r}"
                )
            seen.add(service)
            if service in _DISALLOWED_NON_IL5_SERVICES:
                errors.append(
                    f"{rel_path}: {raw_key} includes disallowed non-IL5 "
                    f"service {service!r}"
                )
            if service in _UNGOVERNED_RESTRICT_SERVICE_USAGE_APIS:
                errors.append(
                    f"{rel_path}: {raw_key} includes service {service!r} not "
                    "governed by gcp.restrictServiceUsage"
                )
    return errors


def lint_hsm_only_kms_protection_levels(spec, rel_path):
    """Checks an HSM-only cloudkms.allowedProtectionLevels policy.

    Unconditional rules may allow only HSM. The single conditional rule may
    allow only SOFTWARE and only where the pqc-kms/software-keys tag is
    bound, because Cloud KMS offers post-quantum algorithms only at SOFTWARE
    protection level. Values must be the bare names: an "is:" prefixed value
    raises an Assured Workloads violation below an IL5 folder.
    """
    errors = []
    rules = spec.get("rules") if isinstance(spec, dict) else None
    if not isinstance(rules, list) or not rules:
        return [f"{rel_path}: cloudkms.allowedProtectionLevels has no rules"]
    conditional = []
    unconditional = []
    for rule in rules:
        if not isinstance(rule, dict):
            errors.append(f"{rel_path}: non-mapping rule {rule!r}")
            continue
        if "deny" in rule or "enforce" in rule:
            errors.append(f"{rel_path}: only allow rules are supported")
        allow = rule.get("allow")
        if not isinstance(allow, dict) or "all" in allow:
            errors.append(f"{rel_path}: rule must allow explicit values")
            continue
        if "condition" in rule:
            conditional.append(rule)
        else:
            unconditional.append(rule)
    if [r["allow"].get("values") for r in unconditional] != [["HSM"]]:
        errors.append(
            f"{rel_path}: exactly one unconditional rule must allow only HSM"
        )
    if len(conditional) > 1:
        errors.append(f"{rel_path}: at most one conditional rule is allowed")
    for rule in conditional:
        if rule["allow"].get("values") != ["SOFTWARE"]:
            errors.append(
                f"{rel_path}: conditional rule must allow only SOFTWARE"
            )
        condition = rule.get("condition")
        expression = (
            condition.get("expression") if isinstance(condition, dict) else None
        )
        if not isinstance(
            expression, str
        ) or not _KMS_PQC_SOFTWARE_CONDITION_RE.match(expression):
            errors.append(
                f"{rel_path}: conditional rule must match only the "
                f"pqc-kms/software-keys tag, got {expression!r}"
            )
    return errors


def lint_custom_constraint_mapping(
    data, rel_path, schema, allow_legacy_name_field=False
):
    """Validates a decoded custom-constraint YAML mapping and returns errors."""
    errors = []
    if not isinstance(data, dict) or not data:
        return [f"{rel_path}: expected non-empty YAML mapping"]

    schema_instance = data
    if allow_legacy_name_field:
        schema_instance = {
            key: (
                {k: v for k, v in val.items() if k != "name"}
                if isinstance(val, dict)
                else val
            )
            for key, val in data.items()
        }
    try:
        jsonschema.validate(instance=schema_instance, schema=schema)
    except jsonschema.ValidationError as exc:
        errors.append(f"{rel_path}: schema validation failed: {exc.message}")

    for key, definition in data.items():
        if not isinstance(key, str) or not _CUSTOM_CONSTRAINT_KEY_RE.match(key):
            errors.append(
                f"{rel_path}: custom constraint key {key!r} must start with "
                "'custom.' and use <= 70 alphanumeric characters"
            )
        if not isinstance(definition, dict):
            errors.append(f"{rel_path}: {key} must map to an object")
            continue

        action_type = definition.get("action_type")
        if action_type not in _ALLOWED_ACTION_TYPES:
            errors.append(
                f"{rel_path}: {key} invalid action_type {action_type!r}"
            )

        resource_types = definition.get("resource_types")
        if not isinstance(resource_types, list) or not resource_types:
            errors.append(f"{rel_path}: {key} must define resource_types")
        else:
            for rtype in resource_types:
                if not isinstance(rtype, str) or not _RESOURCE_TYPE_RE.match(
                    rtype
                ):
                    errors.append(
                        f"{rel_path}: {key} invalid resource_type {rtype!r}"
                    )

        method_types = definition.get("method_types")
        if not isinstance(method_types, list) or not method_types:
            errors.append(f"{rel_path}: {key} must define method_types")
        else:
            if len(method_types) != len(set(method_types)):
                errors.append(
                    f"{rel_path}: {key} has duplicate method_types: "
                    f"{method_types}"
                )
            if not set(method_types).issubset(_ALLOWED_METHOD_TYPES):
                errors.append(
                    f"{rel_path}: {key} has unsupported method_types: "
                    f"{method_types}"
                )

        for field_name, max_len in (
            ("display_name", 200),
            ("description", 2000),
            ("condition", 1000),
        ):
            value = definition.get(field_name)
            if not isinstance(value, str) or not value.strip():
                errors.append(
                    f"{rel_path}: {key} must define non-empty {field_name}"
                )
            elif len(value) > max_len:
                errors.append(
                    f"{rel_path}: {key} {field_name} exceeds {max_len} chars "
                    f"({len(value)})"
                )
        condition = definition.get("condition")
        if isinstance(condition, str) and _TEMPLATE_EXPR_RE.search(condition):
            errors.append(
                f"{rel_path}: {key} condition contains Terraform template "
                "syntax"
            )
    return errors


class TestOrgPolicyPackLint(unittest.TestCase):
    """Repository-wide lint tests for org-policy packs and Stage 0 policies."""

    @classmethod
    def setUpClass(cls):
        cls.org_policies_schema = json.loads(
            _ORG_POLICIES_SCHEMA.read_text(encoding="utf-8")
        )
        cls.custom_constraints_schema = json.loads(
            _CUSTOM_CONSTRAINTS_SCHEMA.read_text(encoding="utf-8")
        )

    def _pack_policy_files(self):
        constraints_dir = _PACK_CONSTRAINTS_DIR.resolve()
        return [
            path
            for path in sorted(_PACKS_DIR.rglob("*.yaml"))
            if constraints_dir not in path.resolve().parents
        ]

    def test_all_pack_policy_files_pass_lint(self):
        policy_files = self._pack_policy_files()
        self.assertTrue(policy_files, "No pack policy YAML files found.")
        all_errors = []
        for path in policy_files:
            rel = path.relative_to(_REPO_ROOT)
            text = path.read_text(encoding="utf-8")
            all_errors.extend(lint_raw_policy_text(text, rel))
            data = yaml.safe_load(text)
            if not data:
                all_errors.append(f"{rel}: pack policy YAML must not be empty")
                continue
            all_errors.extend(
                lint_org_policy_mapping(data, rel, self.org_policies_schema)
            )
            for key in data:
                base_name = key.removeprefix("dry_run:")
                if base_name in _AW_INTERNAL_REGULATORY_CONSTRAINTS:
                    all_errors.append(
                        f"{rel}: must not configure Assured Workloads internal "
                        f"constraint {base_name!r}"
                    )
        self.assertEqual(all_errors, [], "\n".join(all_errors))

    def test_all_stage0_org_policy_files_pass_lint(self):
        stage0_files = sorted(_STAGE0_ORG_POLICIES_DIR.glob("*.yaml"))
        self.assertTrue(stage0_files, "No Stage 0 org-policy YAML files found.")
        all_errors = []
        for path in stage0_files:
            rel = path.relative_to(_REPO_ROOT)
            text = path.read_text(encoding="utf-8")
            all_errors.extend(lint_raw_policy_text(text, rel))
            data = yaml.safe_load(text)
            if data is None:
                # Comment-only Stage 0 placeholder files decode to None.
                continue
            all_errors.extend(
                lint_org_policy_mapping(data, rel, self.org_policies_schema)
            )
        self.assertEqual(all_errors, [], "\n".join(all_errors))

    def test_all_custom_constraint_files_pass_lint(self):
        pack_files = sorted(_PACK_CONSTRAINTS_DIR.glob("*.yaml"))
        stage0_files = sorted(_STAGE0_CUSTOM_CONSTRAINTS_DIR.glob("*.yaml"))
        self.assertTrue(pack_files, "No pack custom-constraint files found.")
        self.assertTrue(
            stage0_files, "No Stage 0 custom-constraint files found."
        )

        all_errors = []
        for path in pack_files:
            rel = path.relative_to(_REPO_ROOT)
            text = path.read_text(encoding="utf-8")
            all_errors.extend(lint_raw_policy_text(text, rel))
            data = yaml.safe_load(text)
            all_errors.extend(
                lint_custom_constraint_mapping(
                    data,
                    rel,
                    self.custom_constraints_schema,
                    allow_legacy_name_field=False,
                )
            )

        for path in stage0_files:
            rel = path.relative_to(_REPO_ROOT)
            text = path.read_text(encoding="utf-8")
            all_errors.extend(lint_raw_policy_text(text, rel))
            data = yaml.safe_load(text)
            all_errors.extend(
                lint_custom_constraint_mapping(
                    data,
                    rel,
                    self.custom_constraints_schema,
                    allow_legacy_name_field=True,
                )
            )
        self.assertEqual(all_errors, [], "\n".join(all_errors))

    def test_stage0_iam_policy_active_defaults_and_commented_examples(self):
        iam_path = _STAGE0_ORG_POLICIES_DIR / "iam_policy.yaml"
        text = iam_path.read_text(encoding="utf-8")
        self.assertNotIn("contraints/", text)

        data = yaml.safe_load(text)
        self.assertEqual(
            data,
            {
                "iam.automaticIamGrantsForDefaultServiceAccounts": {
                    "rules": [{"enforce": True}]
                },
                "iam.disableServiceAccountCreation": {
                    "rules": [{"enforce": False}]
                },
                "iam.disableServiceAccountKeyCreation": {
                    "rules": [{"enforce": True}]
                },
                "iam.disableServiceAccountKeyUpload": {
                    "rules": [{"enforce": True}]
                },
                "iam.serviceAccountKeyExposureResponse": {
                    "rules": [{"allow": {"values": ["DISABLE_KEY"]}}]
                },
            },
        )

        # Verify commented WIF AWS and key-expiry examples uncomment cleanly.
        lines = text.splitlines()
        for key in (
            "iam.workloadIdentityPoolAwsAccounts",
            "iam.serviceAccountKeyExpiryHours",
        ):
            start_idx = next(
                idx
                for idx, line in enumerate(lines)
                if line.strip() == f"# {key}:"
            )
            block_lines = []
            for line in lines[start_idx:]:
                if not line.strip():
                    break
                block_lines.append(line.removeprefix("# "))
            parsed = yaml.safe_load("\n".join(block_lines))
            self.assertIn(key, parsed)
            errors = lint_org_policy_mapping(
                parsed,
                f"uncommented:{key}",
                self.org_policies_schema,
            )
            self.assertEqual(errors, [], f"Invalid example for {key}: {errors}")

    def test_new_wave2_and_logging_custom_constraints(self):
        logging_data = yaml.safe_load(
            (_PACK_CONSTRAINTS_DIR / "logging.yaml").read_text(encoding="utf-8")
        )
        sink_def = logging_data["custom.loggingRestrictTenantSinkDestinations"]
        self.assertEqual(sink_def["action_type"], "DENY")
        self.assertEqual(
            sink_def["resource_types"], ["logging.googleapis.com/LogSink"]
        )
        self.assertEqual(sink_def["method_types"], ["CREATE", "UPDATE"])
        self.assertIn(
            "resource.interceptChildren == true", sink_def["condition"]
        )
        self.assertIn("logging.googleapis.com/", sink_def["condition"])
        self.assertIn("bigquery.googleapis.com/", sink_def["condition"])
        self.assertIn("pubsub.googleapis.com/", sink_def["condition"])

        vertex_data = yaml.safe_load(
            (_PACK_CONSTRAINTS_DIR / "vertex_ai.yaml").read_text(
                encoding="utf-8"
            )
        )
        self.assertEqual(
            set(vertex_data.keys()),
            {
                "custom.vertexaiCustomJobDisallowWebAccess",
                "custom.vertexaiEndpointRequirePrivate",
                "custom.vertexaiIndexEndpointRequirePrivate",
                "custom.vertexaiNotebookRequirePrivateVpc",
            },
        )
        self.assertEqual(
            vertex_data["custom.vertexaiEndpointRequirePrivate"][
                "method_types"
            ],
            ["CREATE"],
        )
        self.assertEqual(
            vertex_data["custom.vertexaiCustomJobDisallowWebAccess"][
                "method_types"
            ],
            ["CREATE"],
        )

        filestore_data = yaml.safe_load(
            (_PACK_CONSTRAINTS_DIR / "filestore.yaml").read_text(
                encoding="utf-8"
            )
        )
        fs_def = filestore_data["custom.filestoreRequireRootSquash"]
        self.assertEqual(fs_def["action_type"], "ALLOW")
        self.assertEqual(
            fs_def["resource_types"], ["file.googleapis.com/Instance"]
        )
        self.assertIn("ROOT_SQUASH", fs_def["condition"])
        self.assertIn("ipRanges.size() > 0", fs_def["condition"])

        alloydb_data = yaml.safe_load(
            (_PACK_CONSTRAINTS_DIR / "alloydb.yaml").read_text(encoding="utf-8")
        )
        adb_def = alloydb_data["custom.alloydbRequirePrivateEncrypted"]
        self.assertEqual(adb_def["action_type"], "ALLOW")
        self.assertEqual(
            adb_def["resource_types"], ["alloydb.googleapis.com/Instance"]
        )
        self.assertIn("enablePublicIp == false", adb_def["condition"])
        self.assertIn("enableOutboundPublicIp == false", adb_def["condition"])
        self.assertIn("ENCRYPTED_ONLY", adb_def["condition"])

    def test_vertex_ai_grounding_pack_uses_verified_vertexai_prefix(self):
        grounding_path = (
            _PACKS_DIR / "vertex-ai-grounding/vertex_ai_grounding_policy.yaml"
        )
        data = yaml.safe_load(grounding_path.read_text(encoding="utf-8"))
        self.assertEqual(
            set(data.keys()),
            {
                "vertexai.disableGenAIGoogleSearchGrounding",
                "vertexai.genAIGroundingSources",
            },
        )
        self.assertEqual(
            data["vertexai.disableGenAIGoogleSearchGrounding"]["rules"],
            [{"enforce": True}],
        )
        sources = data["vertexai.genAIGroundingSources"]
        self.assertIs(sources.get("inherit_from_parent"), False)
        self.assertEqual(
            sources["rules"],
            [{"allow": {"values": ["VertexAiSearch", "VertexRagStore"]}}],
        )

    def test_tenant_wif_pack_allowlist_and_aws_deny_all(self):
        wif_path = _PACKS_DIR / "tenant-wif-guardrails/tenant_wif_policy.yaml"
        data = yaml.safe_load(wif_path.read_text(encoding="utf-8"))
        self.assertEqual(
            set(data.keys()),
            {
                "iam.workloadIdentityPoolAwsAccounts",
                "iam.workloadIdentityPoolProviders",
            },
        )
        providers = data["iam.workloadIdentityPoolProviders"]
        self.assertIs(providers.get("inherit_from_parent"), False)
        self.assertEqual(
            providers["rules"],
            [
                {
                    "allow": {
                        "values": [
                            "https://<ALLOWED_DOMAIN>",
                            "https://<ALLOWED_DOMAIN>/",
                        ]
                    }
                }
            ],
        )
        aws_accounts = data["iam.workloadIdentityPoolAwsAccounts"]
        self.assertIs(aws_accounts.get("inherit_from_parent"), False)
        self.assertEqual(aws_accounts["rules"], [{"deny": {"all": True}}])

    def test_tenant_service_allowlist_pack_is_dry_run_clean_and_sorted(self):
        allowlist_path = (
            _PACKS_DIR
            / "tenant-service-allowlist"
            / "tenant_service_allowlist_policy.yaml"
        )
        data = yaml.safe_load(allowlist_path.read_text(encoding="utf-8"))
        self.assertEqual(set(data.keys()), {"dry_run:gcp.restrictServiceUsage"})
        policy = data["dry_run:gcp.restrictServiceUsage"]
        self.assertIs(policy.get("inherit_from_parent"), False)
        values = policy["rules"][0]["allow"]["values"]
        self.assertEqual(values, sorted(values))
        self.assertGreaterEqual(len(values), 25)
        self.assertTrue(
            set(values).isdisjoint(_UNGOVERNED_RESTRICT_SERVICE_USAGE_APIS)
        )
        self.assertTrue(set(values).isdisjoint(_DISALLOWED_NON_IL5_SERVICES))

    def test_org_managed_hardening_pack_contains_vetted_constraints(self):
        hardening_path = (
            _PACKS_DIR
            / "org-managed-hardening"
            / "org_managed_hardening_policy.yaml"
        )
        data = yaml.safe_load(hardening_path.read_text(encoding="utf-8"))
        self.assertEqual(
            set(data.keys()),
            {
                "cloudbuild.disableCreateDefaultServiceAccount",
                "cloudbuild.useBuildServiceAccount",
                "cloudbuild.useComputeServiceAccount",
                "compute.managed.blockPreviewFeatures",
                "dry_run:container.managed.autopilotPrivilegedAdmission",
                "iam.managed.disableServiceAccountApiKeyCreation",
                "vertexai.allowedPartnerModelFeatures",
            },
        )
        autopilot_params = json.loads(
            data["dry_run:container.managed.autopilotPrivilegedAdmission"][
                "rules"
            ][0]["parameters"]
        )
        self.assertEqual(
            autopilot_params,
            {"allowAnyGKEPath": False, "allowPaths": []},
        )

    def test_compute_data_managed_kms_pqc_exception_is_tag_scoped(self):
        managed_path = _PACKS_DIR / "compute-data-managed/managed_policy.yaml"
        data = yaml.safe_load(managed_path.read_text(encoding="utf-8"))
        rel = managed_path.relative_to(_REPO_ROOT)
        self.assertEqual(
            lint_org_policy_mapping(data, rel, self.org_policies_schema), []
        )
        spec = data["cloudkms.allowedProtectionLevels"]
        self.assertEqual(lint_hsm_only_kms_protection_levels(spec, rel), [])
        self.assertNotIn("inherit_from_parent", spec)
        self.assertEqual(
            [r for r in spec["rules"] if "condition" not in r],
            [{"allow": {"values": ["HSM"]}}],
        )
        conditional = [r for r in spec["rules"] if "condition" in r]
        self.assertEqual(len(conditional), 1)
        self.assertEqual(conditional[0]["allow"], {"values": ["SOFTWARE"]})
        self.assertEqual(
            conditional[0]["condition"]["expression"],
            "resource.matchTag('<ORGANIZATION_ID>/pqc-kms', 'software-keys')",
        )


class TestOrgPolicyLintRejectsDefects(unittest.TestCase):
    """Negative unit tests ensuring lint helpers catch policy defects."""

    @classmethod
    def setUpClass(cls):
        cls.org_policies_schema = json.loads(
            _ORG_POLICIES_SCHEMA.read_text(encoding="utf-8")
        )
        cls.custom_constraints_schema = json.loads(
            _CUSTOM_CONSTRAINTS_SCHEMA.read_text(encoding="utf-8")
        )

    def test_rejects_contraints_typo_and_prefixed_comment_keys(self):
        bad_text = (
            "# contraints/iam.workloadIdentityPoolAwsAccounts:\n"
            "# constraints/gcp.restrictServiceUsage:\n"
        )
        errors = lint_raw_policy_text(bad_text, "sample.yaml")
        self.assertGreaterEqual(len(errors), 2)
        self.assertTrue(any("contraints/" in err for err in errors))
        self.assertTrue(any("bare constraint name" in err for err in errors))

    def test_rejects_ineligible_dry_run_prefix(self):
        for constraint in (
            "iam.workloadIdentityPoolAwsAccounts",
            "cloudkms.allowedProtectionLevels",
            "vertexai.disableGenAIGoogleSearchGrounding",
        ):
            errors = lint_org_policy_mapping(
                {f"dry_run:{constraint}": {"rules": [{"enforce": True}]}},
                "sample.yaml",
                self.org_policies_schema,
            )
            self.assertTrue(
                any(
                    "does not support the 'dry_run:' prefix" in e
                    for e in errors
                ),
                f"Expected dry_run rejection for {constraint}",
            )

    def test_rejects_malformed_managed_and_custom_dry_run_names(self):
        for constraint in (
            ".managed.foo",
            "compute.managed.",
            "foo.bar.managed.baz",
            "compute.managed.foo.bar",
            "custom.",
            "custom.foo.bar",
        ):
            self.assertFalse(
                is_dry_run_eligible(constraint),
                f"Expected malformed dry_run rejection for {constraint}",
            )

    def test_accepts_eligible_dry_run_prefixes(self):
        for constraint in (
            "custom.exampleRule",
            "compute.managed.blockPreviewFeatures",
            "gcp.restrictServiceUsage",
            "gcp.restrictEndpointUsage",
            "gcp.restrictTLSVersion",
            "gcp.restrictTLSCipherSuites",
        ):
            self.assertTrue(is_dry_run_eligible(constraint))

    def test_rejects_non_il5_and_ungoverned_services_in_allowlist(self):
        bad_policy = {
            "dry_run:gcp.restrictServiceUsage": {
                "inherit_from_parent": False,
                "rules": [
                    {
                        "allow": {
                            "values": [
                                "bigquery.googleapis.com",
                                "bigquerydatatransfer.googleapis.com",
                                "serviceusage.googleapis.com",
                                "not-a-valid-api",
                            ]
                        }
                    }
                ],
            }
        }
        errors = lint_org_policy_mapping(
            bad_policy, "sample.yaml", self.org_policies_schema
        )
        self.assertTrue(
            any("bigquerydatatransfer.googleapis.com" in e for e in errors)
        )
        self.assertTrue(any("serviceusage.googleapis.com" in e for e in errors))
        self.assertTrue(any("invalid service syntax" in e for e in errors))

    def test_rejects_invalid_custom_constraint_definition(self):
        bad_custom = {
            "badPrefixRule": {
                "display_name": "Bad rule",
                "description": "Invalid test constraint.",
                "action_type": "BLOCK",
                "resource_types": ["invalid_resource"],
                "method_types": ["CREATE", "PATCH"],
                "condition": "resource.name == '${var.bad}'",
            }
        }
        errors = lint_custom_constraint_mapping(
            bad_custom, "bad.yaml", self.custom_constraints_schema
        )
        self.assertTrue(any("must start with 'custom.'" in e for e in errors))
        self.assertTrue(any("invalid action_type" in e for e in errors))
        self.assertTrue(any("invalid resource_type" in e for e in errors))
        self.assertTrue(any("unsupported method_types" in e for e in errors))
        self.assertTrue(any("Terraform template syntax" in e for e in errors))

    def test_rejects_unscoped_kms_software_protection_level(self):
        tag_condition = {
            "expression": (
                "resource.matchTag('<ORGANIZATION_ID>/pqc-kms', "
                "'software-keys')"
            )
        }
        hsm_rule = {"allow": {"values": ["HSM"]}}
        cases = {
            "org-wide software": {
                "rules": [{"allow": {"values": ["HSM", "SOFTWARE"]}}]
            },
            "unconditional software rule": {
                "rules": [hsm_rule, {"allow": {"values": ["SOFTWARE"]}}]
            },
            "allow all": {"rules": [{"allow": {"all": True}}]},
            "prefixed hsm": {"rules": [{"allow": {"values": ["is:HSM"]}}]},
            "prefixed software": {
                "rules": [
                    {
                        "allow": {"values": ["is:SOFTWARE"]},
                        "condition": tag_condition,
                    },
                    hsm_rule,
                ]
            },
            "conditional external": {
                "rules": [
                    {
                        "allow": {"values": ["EXTERNAL"]},
                        "condition": tag_condition,
                    },
                    hsm_rule,
                ]
            },
            "always-true condition": {
                "rules": [
                    {
                        "allow": {"values": ["SOFTWARE"]},
                        "condition": {"expression": "true"},
                    },
                    hsm_rule,
                ]
            },
            "widened tag condition": {
                "rules": [
                    {
                        "allow": {"values": ["SOFTWARE"]},
                        "condition": {
                            "expression": (
                                tag_condition["expression"]
                                + " || resource.hasTagKey("
                                "'<ORGANIZATION_ID>/env')"
                            )
                        },
                    },
                    hsm_rule,
                ]
            },
            "missing hsm rule": {
                "rules": [
                    {
                        "allow": {"values": ["SOFTWARE"]},
                        "condition": tag_condition,
                    }
                ]
            },
        }
        for name, spec in cases.items():
            with self.subTest(name=name):
                self.assertNotEqual(
                    lint_hsm_only_kms_protection_levels(spec, "sample.yaml"),
                    [],
                    f"Expected rejection for {name}",
                )

    def test_rejects_hardcoded_org_ids_and_non_placeholder_emails(self):
        bad_text = (
            "org: 555111222333\n"
            "owner: operator@customer-org.org\n"
            "ref: https://portal.example.mil/path\n"
        )
        errors = lint_raw_policy_text(bad_text, "leak.yaml")
        self.assertTrue(any("numeric IDs" in e for e in errors))
        self.assertTrue(any("email addresses" in e for e in errors))
        self.assertTrue(any("internal links or domains" in e for e in errors))


class TestStage1FolderOrgPolicyFactory(unittest.TestCase):
    """Keeps Stage 1 folder factory guards aligned with the pack lint."""

    @classmethod
    def setUpClass(cls):
        cls.org_policies_schema = json.loads(
            _ORG_POLICIES_SCHEMA.read_text(encoding="utf-8")
        )
        cls.tf_text = _STAGE1_FOLDER_ORG_POLICIES_TF.read_text(encoding="utf-8")

    def _tf_string_list(self, local_name):
        match = re.search(
            rf"^\s*{re.escape(local_name)}\s*=\s*\[(.*?)\]",
            self.tf_text,
            re.MULTILINE | re.DOTALL,
        )
        self.assertIsNotNone(match, f"local {local_name} not found")
        return frozenset(re.findall(r'"([^"]+)"', match.group(1)))

    def _fixture_mapping(self, case, scope, folder_key):
        folder = _STAGE1_FOLDER_ORG_POLICY_FIXTURES / case / scope / folder_key
        files = sorted(folder.glob("*.yaml"))
        self.assertTrue(files, f"No fixture YAML files in {folder}")
        data = {}
        for path in files:
            data.update(yaml.safe_load(path.read_text(encoding="utf-8")))
        return data

    def test_blocked_constraints_match_aw_internal_list(self):
        self.assertEqual(
            self._tf_string_list("_fop_blocked_constraints"),
            _AW_INTERNAL_REGULATORY_CONSTRAINTS
            | {"resourcemanager.accessBoundaries"},
        )

    def test_dry_run_legacy_constraints_match_lint(self):
        self.assertEqual(
            self._tf_string_list("_fop_dry_run_legacy_constraints"),
            _DRY_RUN_ELIGIBLE_LEGACY_CONSTRAINTS,
        )

    def test_valid_fixtures_pass_lint(self):
        for scope, folder_key in (("envs", "prod"), ("tenants", "prod-app")):
            data = self._fixture_mapping("valid", scope, folder_key)
            errors = lint_org_policy_mapping(
                data, f"{scope}/{folder_key}", self.org_policies_schema
            )
            self.assertEqual(errors, [], "\n".join(errors))

    def test_rejection_fixtures_trigger_matching_guards(self):
        aw_keys = self._fixture_mapping("aw-internal", "tenants", "prod-app")
        self.assertTrue(
            any(
                k.removeprefix("dry_run:")
                in _AW_INTERNAL_REGULATORY_CONSTRAINTS
                for k in aw_keys
            )
        )
        dry_run = self._fixture_mapping(
            "ineligible-dry-run", "tenants", "prod-app"
        )
        errors = lint_org_policy_mapping(
            dry_run, "ineligible-dry-run", self.org_policies_schema
        )
        self.assertTrue(
            any("does not support the 'dry_run:' prefix" in e for e in errors)
        )


if __name__ == "__main__":
    unittest.main()
