#!/usr/bin/env python3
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
"""Validates planned Google Cloud API enablements against an allowlist.

Reads a Terraform JSON plan produced by `terraform show -json <planfile>` and
checks every `google_project_service` and `google_project_services` resource
being created or updated against allowed services loaded from Stellar Engine
`gcp.restrictServiceUsage` YAML policies or newline-delimited allowlist files.

Exit codes:
    0: All checked service enablements are allowed.
    1: One or more disallowed, denylisted, or unknown services were found.
    2: CLI usage, file access, or JSON/YAML parsing error.
"""

import argparse
from collections.abc import Sequence
from dataclasses import dataclass
import json
import pathlib
import sys
from typing import Any

import yaml

# Services documented in docs/guardrails-rubric-and-test-plan.md as not
# governed by constraints/gcp.restrictServiceUsage.
DEFAULT_UNGOVERNED_SERVICES: frozenset[str] = frozenset(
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
        "sts.googleapis.com",
    }
)

_ACTIVE_ACTIONS: frozenset[str] = frozenset({"create", "update"})
_SERVICE_RESOURCE_TYPES: frozenset[str] = frozenset(
    {"google_project_service", "google_project_services"}
)
_RESTRICT_SERVICE_POLICY_KEYS: Sequence[str] = (
    "gcp.restrictServiceUsage",
    "constraints/gcp.restrictServiceUsage",
    "dry_run:gcp.restrictServiceUsage",
    "dry_run:constraints/gcp.restrictServiceUsage",
)
_LIST_MAPPING_KEYS: Sequence[str] = (
    "allowed_services",
    "allowed_values",
    "allowlist",
    "services",
)
_PLAN_RECOGNIZED_KEYS: frozenset[str] = frozenset(
    {
        "configuration",
        "format_version",
        "planned_values",
        "prior_state",
        "resource_changes",
        "terraform_version",
    }
)


class PlanGateError(Exception):
    """Raised when input files or configuration cannot be parsed."""


@dataclass(frozen=True)
class PlannedService:
    """Represents a single planned API enablement extracted from a plan."""

    address: str
    project: str | None
    service: str | None
    action: str
    is_unknown: bool = False


@dataclass(frozen=True)
class Finding:
    """Represents a gate violation, warning, or skipped unknown entry."""

    address: str
    project: str | None
    service: str | None
    action: str
    reason: str

    def to_dict(self) -> dict[str, str | None]:
        """Serializes the finding to a JSON-compatible dictionary."""
        return {
            "address": self.address,
            "project": self.project,
            "service": self.service,
            "action": self.action,
            "reason": self.reason,
        }


@dataclass(frozen=True)
class EvaluationResult:
    """Aggregates all checks performed against a Terraform plan."""

    checked_count: int
    violations: Sequence[Finding]
    warnings: Sequence[Finding]
    skipped_unknown: Sequence[Finding]

    @property
    def passed(self) -> bool:
        """Returns True when no violations were found."""
        return not self.violations


def normalize_service_name(raw: str) -> str:
    """Strips org-policy value prefixes and normalizes case and whitespace."""
    value = raw.strip().lower()
    while True:
        if value.startswith("in:"):
            value = value[3:].strip()
        elif value.startswith("service:"):
            value = value[8:].strip()
        else:
            break
    return value


def _read_text_file(path: pathlib.Path, label: str) -> str:
    """Reads a UTF-8 file and converts I/O errors into PlanGateError."""
    if not path.exists():
        raise PlanGateError(f"{label} not found: {path}")
    if path.is_dir():
        raise PlanGateError(f"{label} is a directory, expected a file: {path}")
    try:
        return path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        raise PlanGateError(f"Failed to read {label} {path}: {exc}") from exc


def _extract_string_list(values: Any, source: str) -> set[str]:
    """Extracts normalized service names from a YAML sequence of strings."""
    if values is None:
        return set()
    if not isinstance(values, list):
        raise PlanGateError(f"Expected a list of service names in {source}")
    services: set[str] = set()
    for item in values:
        if not isinstance(item, str):
            raise PlanGateError(
                f"Expected string service name in {source}, got "
                f"{type(item).__name__}"
            )
        normalized = normalize_service_name(item)
        if normalized:
            services.add(normalized)
    return services


def _is_true(value: Any) -> bool:
    """Returns True for boolean True or case-insensitive string 'true'."""
    return value is True or (
        isinstance(value, str) and value.strip().lower() == "true"
    )


def _has_condition(rule: dict[str, Any]) -> bool:
    """Returns True when a rule declares a non-empty condition."""
    condition = rule.get("condition")
    if not condition:
        return False
    if isinstance(condition, dict):
        expression = condition.get("expression")
        return isinstance(expression, str) and bool(expression.strip())
    return bool(str(condition).strip())


def _extract_policy_rules(
    policy: Any,
    source: str,
) -> tuple[set[str], set[str]]:
    """Extracts allowed and denied services from a Stellar Engine policy."""
    if not isinstance(policy, dict):
        raise PlanGateError(
            f"Expected mapping for gcp.restrictServiceUsage in {source}"
        )
    rules = policy.get("rules")
    if rules is None:
        return set(), set()
    if not isinstance(rules, list):
        raise PlanGateError(
            f"Expected list for gcp.restrictServiceUsage.rules in {source}"
        )
    allowed: set[str] = set()
    denied: set[str] = set()
    deny_all = False
    for rule in rules:
        if not isinstance(rule, dict):
            raise PlanGateError(f"Expected mapping entry in rules in {source}")
        allow_block = rule.get("allow")
        if allow_block is not None:
            if not isinstance(allow_block, dict):
                raise PlanGateError(
                    f"Expected mapping for rule.allow in {source}"
                )
            if _is_true(allow_block.get("all")) and not _has_condition(rule):
                raise PlanGateError(
                    f"Policy in {source} sets allow.all=true instead of an "
                    "explicit service allowlist"
                )
            allowed.update(
                _extract_string_list(
                    allow_block.get("values"),
                    f"{source} (allow.values)",
                )
            )
        deny_block = rule.get("deny")
        if deny_block is not None:
            if not isinstance(deny_block, dict):
                raise PlanGateError(
                    f"Expected mapping for rule.deny in {source}"
                )
            if _is_true(deny_block.get("all")) and not _has_condition(rule):
                deny_all = True
            denied.update(
                _extract_string_list(
                    deny_block.get("values"),
                    f"{source} (deny.values)",
                )
            )
    if deny_all:
        return set(), denied
    return allowed, denied


def _extract_gcloud_spec(
    data: dict[str, Any],
    source: str,
) -> tuple[set[str], set[str]] | None:
    """Extracts values from gcloud org-policies describe YAML output."""
    name = data.get("name")
    if isinstance(name, str) and not name.endswith("restrictServiceUsage"):
        return None
    spec = data.get("spec")
    spec_label = "spec"
    if not isinstance(spec, dict) or not isinstance(spec.get("rules"), list):
        spec = data.get("dryRunSpec")
        spec_label = "dryRunSpec"
    if not isinstance(spec, dict) or not isinstance(spec.get("rules"), list):
        return None
    allowed: set[str] = set()
    denied: set[str] = set()
    deny_all = False
    for rule in spec["rules"]:
        if not isinstance(rule, dict):
            raise PlanGateError(
                f"Expected mapping entry in {spec_label}.rules in {source}"
            )
        if _is_true(rule.get("allowAll")) and not _has_condition(rule):
            raise PlanGateError(
                f"Policy in {source} sets allowAll=true instead of an "
                "explicit service allowlist"
            )
        if _is_true(rule.get("denyAll")) and not _has_condition(rule):
            deny_all = True
        values_block = rule.get("values")
        if values_block is None:
            continue
        if not isinstance(values_block, dict):
            raise PlanGateError(
                f"Expected mapping for {spec_label}.rules[].values in {source}"
            )
        allowed.update(
            _extract_string_list(
                values_block.get("allowedValues"),
                f"{source} (allowedValues)",
            )
        )
        denied.update(
            _extract_string_list(
                values_block.get("deniedValues"),
                f"{source} (deniedValues)",
            )
        )
    if deny_all:
        return set(), denied
    return allowed, denied


def load_allowlist_yaml(path: pathlib.Path) -> set[str]:
    """Loads allowed service names from an org-policy YAML or plain list."""
    raw = _read_text_file(path, "Allowlist YAML")
    try:
        data = yaml.safe_load(raw)
    except yaml.YAMLError as exc:
        raise PlanGateError(
            f"Failed to parse allowlist YAML {path}: {exc}"
        ) from exc

    source = str(path)
    if data is None:
        return set()
    if isinstance(data, list):
        return _extract_string_list(data, source)
    if not isinstance(data, dict):
        raise PlanGateError(
            f"Unsupported YAML root type in {source}: {type(data).__name__}"
        )

    matched_policy = False
    allowed: set[str] = set()
    denied: set[str] = set()
    for key in _RESTRICT_SERVICE_POLICY_KEYS:
        if key in data:
            matched_policy = True
            policy_allowed, policy_denied = _extract_policy_rules(
                data[key],
                f"{source}:{key}",
            )
            allowed.update(policy_allowed)
            denied.update(policy_denied)
    if matched_policy:
        return allowed - denied

    gcloud_result = _extract_gcloud_spec(data, source)
    if gcloud_result is not None:
        spec_allowed, spec_denied = gcloud_result
        return spec_allowed - spec_denied

    for key in _LIST_MAPPING_KEYS:
        if key in data:
            return _extract_string_list(data[key], f"{source}:{key}")

    raise PlanGateError(
        f"No gcp.restrictServiceUsage policy or service list found in {source}"
    )


def load_service_list_file(path: pathlib.Path, label: str) -> set[str]:
    """Loads newline-delimited service names, ignoring # comments."""
    raw = _read_text_file(path, label)
    services: set[str] = set()
    for line in raw.splitlines():
        cleaned = line.split("#", 1)[0].strip()
        if not cleaned:
            continue
        normalized = normalize_service_name(cleaned)
        if normalized:
            services.add(normalized)
    return services


def load_plan_json(plan_arg: str) -> dict[str, Any]:
    """Loads and validates the top-level structure of a Terraform plan JSON."""
    if plan_arg == "-":
        source = "<stdin>"
        try:
            raw = sys.stdin.read()
        except (OSError, UnicodeDecodeError) as exc:
            msg = f"Failed to read plan from stdin: {exc}"
            raise PlanGateError(msg) from exc
    else:
        path = pathlib.Path(plan_arg)
        raw = _read_text_file(path, "Plan JSON")
        source = str(path)
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise PlanGateError(
            f"Failed to parse plan JSON {source}: {exc}"
        ) from exc

    if not isinstance(data, dict):
        raise PlanGateError(
            f"Expected JSON object in plan {source}, got {type(data).__name__}"
        )
    if not any(key in data for key in _PLAN_RECOGNIZED_KEYS):
        raise PlanGateError(
            f"JSON object in {source} does not look like a Terraform plan "
            "(missing resource_changes and planned_values)"
        )
    resource_changes = data.get("resource_changes")
    if resource_changes is not None and not isinstance(resource_changes, list):
        raise PlanGateError(f"Expected list for resource_changes in {source}")
    planned_values = data.get("planned_values")
    if planned_values is not None and not isinstance(planned_values, dict):
        raise PlanGateError(f"Expected object for planned_values in {source}")
    return data


def _format_resource_address(
    entry: dict[str, Any],
    module_address: str = "",
) -> str:
    """Returns a stable Terraform address for a resource entry."""
    address = entry.get("address")
    if isinstance(address, str) and address:
        return address
    prefix = entry.get("module_address") or module_address
    rtype = entry.get("type") or "<unknown_type>"
    rname = entry.get("name") or "<unknown_name>"
    base = f"{rtype}.{rname}"
    if "index" in entry and entry["index"] is not None:
        idx = entry["index"]
        if isinstance(idx, str):
            base = f'{base}["{idx}"]'
        else:
            base = f"{base}[{idx}]"
    return f"{prefix}.{base}" if prefix else base


def _extract_project(
    values: dict[str, Any],
    unknowns: dict[str, Any],
) -> str | None:
    """Extracts the project identifier if statically known."""
    if unknowns.get("project") is True:
        return None
    project = values.get("project")
    if isinstance(project, str) and project.strip():
        return project.strip()
    return None


def _extract_entries_for_resource(
    address: str,
    resource_type: str,
    action: str,
    values: dict[str, Any],
    unknowns: dict[str, Any],
) -> list[PlannedService]:
    """Extracts PlannedService items from a single Terraform resource."""
    project = _extract_project(values, unknowns)
    if resource_type == "google_project_service":
        if unknowns.get("service") is True:
            return [
                PlannedService(
                    address=address,
                    project=project,
                    service=None,
                    action=action,
                    is_unknown=True,
                )
            ]
        raw_service = values.get("service")
        if not isinstance(raw_service, str) or not raw_service.strip():
            return [
                PlannedService(
                    address=address,
                    project=project,
                    service=None,
                    action=action,
                    is_unknown=True,
                )
            ]
        return [
            PlannedService(
                address=address,
                project=project,
                service=normalize_service_name(raw_service),
                action=action,
                is_unknown=False,
            )
        ]

    # google_project_services (plural list/set of services).
    entries: list[PlannedService] = []
    services_unknown = unknowns.get("services")
    services_val = values.get("services")

    if services_unknown is True:
        entries.append(
            PlannedService(
                address=address,
                project=project,
                service=None,
                action=action,
                is_unknown=True,
            )
        )
        return entries

    unknown_flags = (
        services_unknown if isinstance(services_unknown, list) else []
    )
    if isinstance(services_val, list):
        max_len = max(len(services_val), len(unknown_flags))
        for idx in range(max_len):
            is_unknown = idx < len(unknown_flags) and bool(unknown_flags[idx])
            elem_val = services_val[idx] if idx < len(services_val) else None
            if (
                is_unknown
                or not isinstance(elem_val, str)
                or not elem_val.strip()
            ):
                entries.append(
                    PlannedService(
                        address=address,
                        project=project,
                        service=None,
                        action=action,
                        is_unknown=True,
                    )
                )
            else:
                entries.append(
                    PlannedService(
                        address=address,
                        project=project,
                        service=normalize_service_name(elem_val),
                        action=action,
                        is_unknown=False,
                    )
                )
        return entries

    entries.append(
        PlannedService(
            address=address,
            project=project,
            service=None,
            action=action,
            is_unknown=True,
        )
    )
    return entries


def extract_planned_services(plan: dict[str, Any]) -> list[PlannedService]:
    """Collects active service enablements from resource_changes and modules.

    `resource_changes` is authoritative for Terraform plan actions (`create`,
    `update`, `delete`, `no-op`) and `after_unknown` markers. Any managed
    service resource present under `planned_values.root_module` (including
    recursively nested `child_modules`) that was not listed in
    `resource_changes` is also inspected so module-tree-only plans are covered
    without double-counting or re-flagging `no-op` and `delete` resources.
    """
    planned: list[PlannedService] = []
    seen_change_addresses: set[str] = set()

    resource_changes = plan.get("resource_changes") or []
    for rc in resource_changes:
        if not isinstance(rc, dict):
            continue
        address = _format_resource_address(rc)
        seen_change_addresses.add(address)

        mode = rc.get("mode")
        if mode is not None and mode != "managed":
            continue
        rtype = rc.get("type")
        if rtype not in _SERVICE_RESOURCE_TYPES:
            continue

        change = rc.get("change")
        if not isinstance(change, dict):
            continue
        raw_actions = change.get("actions")
        if not isinstance(raw_actions, list):
            continue
        actions = [str(a) for a in raw_actions]
        if not any(action in _ACTIVE_ACTIONS for action in actions):
            continue

        after = change.get("after")
        after_dict = after if isinstance(after, dict) else {}
        after_unknown = change.get("after_unknown")
        unknown_dict = after_unknown if isinstance(after_unknown, dict) else {}
        planned.extend(
            _extract_entries_for_resource(
                address=address,
                resource_type=rtype,
                action=",".join(actions),
                values=after_dict,
                unknowns=unknown_dict,
            )
        )

    planned_values = plan.get("planned_values")
    if isinstance(planned_values, dict):
        root_module = planned_values.get("root_module")
        if isinstance(root_module, dict):
            stack: list[tuple[dict[str, Any], str]] = [(root_module, "")]
            while stack:
                module_obj, parent_addr = stack.pop()
                mod_addr = str(module_obj.get("address") or parent_addr)
                resources = module_obj.get("resources")
                if isinstance(resources, list):
                    for res in resources:
                        if not isinstance(res, dict):
                            continue
                        mode = res.get("mode")
                        if mode is not None and mode != "managed":
                            continue
                        rtype = res.get("type")
                        if rtype not in _SERVICE_RESOURCE_TYPES:
                            continue
                        address = _format_resource_address(res, mod_addr)
                        if address in seen_change_addresses:
                            continue
                        raw_values = res.get("values")
                        res_values = (
                            raw_values if isinstance(raw_values, dict) else {}
                        )
                        planned.extend(
                            _extract_entries_for_resource(
                                address=address,
                                resource_type=rtype,
                                action="planned",
                                values=res_values,
                                unknowns={},
                            )
                        )
                children = module_obj.get("child_modules")
                if isinstance(children, list):
                    for child in reversed(children):
                        if isinstance(child, dict):
                            stack.append((child, mod_addr))

    return planned


def evaluate_plan_services(
    planned_services: Sequence[PlannedService],
    allowlist: set[str] | None,
    denylist: set[str],
    allow_unknown: bool = False,
    warn_ungoverned: bool = False,
    ungoverned_services: frozenset[str] | set[str] = (
        DEFAULT_UNGOVERNED_SERVICES
    ),
) -> EvaluationResult:
    """Evaluates extracted planned services against allowlist and denylist."""
    violations: list[Finding] = []
    warnings: list[Finding] = []
    skipped_unknown: list[Finding] = []

    for item in planned_services:
        if item.is_unknown or item.service is None:
            finding = Finding(
                address=item.address,
                project=item.project,
                service=None,
                action=item.action,
                reason="unknown_service",
            )
            if allow_unknown:
                skipped_unknown.append(finding)
            else:
                violations.append(finding)
            continue

        if warn_ungoverned and item.service in ungoverned_services:
            warnings.append(
                Finding(
                    address=item.address,
                    project=item.project,
                    service=item.service,
                    action=item.action,
                    reason="ungoverned_by_restrict_service_usage",
                )
            )

        if item.service in denylist:
            violations.append(
                Finding(
                    address=item.address,
                    project=item.project,
                    service=item.service,
                    action=item.action,
                    reason="denylisted",
                )
            )
        elif allowlist is not None and item.service not in allowlist:
            violations.append(
                Finding(
                    address=item.address,
                    project=item.project,
                    service=item.service,
                    action=item.action,
                    reason="not_in_allowlist",
                )
            )

    def sort_key(f: Finding) -> tuple[str, str, str, str]:
        return (f.address, f.service or "", f.action, f.reason)

    return EvaluationResult(
        checked_count=len(planned_services),
        violations=tuple(sorted(violations, key=sort_key)),
        warnings=tuple(sorted(warnings, key=sort_key)),
        skipped_unknown=tuple(sorted(skipped_unknown, key=sort_key)),
    )


def _format_finding_line(finding: Finding, include_reason: bool = True) -> str:
    """Formats a single finding line for text output."""
    project = finding.project if finding.project is not None else "<unknown>"
    service = finding.service if finding.service is not None else "<unknown>"
    base = (
        f"  - address={finding.address} project={project} "
        f"service={service} action={finding.action}"
    )
    if include_reason:
        return f"{base} reason={finding.reason}"
    return base


def format_text_report(result: EvaluationResult) -> str:
    """Renders a human-readable remediation report."""
    status = "PASS" if result.passed else "FAIL"
    lines = [
        f"{status}: checked {result.checked_count} planned service "
        f"enablement(s); {len(result.violations)} violation(s)."
    ]
    if result.violations:
        lines.append("Violations:")
        for finding in result.violations:
            lines.append(_format_finding_line(finding, include_reason=True))
        lines.append("Remediation:")
        has_disallowed = any(
            v.reason in ("not_in_allowlist", "denylisted")
            for v in result.violations
        )
        has_unknown = any(
            v.reason == "unknown_service" for v in result.violations
        )
        if has_disallowed:
            lines.append(
                "  Remove disallowed google_project_service entries from "
                "Terraform or add approved services to the allowlist policy "
                "before applying."
            )
        if has_unknown:
            lines.append(
                "  Replace computed service names with statically known API "
                "names or pass --allow-unknown after manual review."
            )
    if result.warnings:
        lines.append("Warnings (not governed by gcp.restrictServiceUsage):")
        for warning in result.warnings:
            lines.append(_format_finding_line(warning, include_reason=False))
    if result.skipped_unknown:
        lines.append("Skipped unknown services (--allow-unknown):")
        for skipped in result.skipped_unknown:
            lines.append(_format_finding_line(skipped, include_reason=False))
    return "\n".join(lines)


def format_json_report(result: EvaluationResult, plan_file: str) -> str:
    """Renders a machine-readable JSON report."""
    payload = {
        "status": "pass" if result.passed else "fail",
        "plan_file": plan_file,
        "checked_count": result.checked_count,
        "violation_count": len(result.violations),
        "warning_count": len(result.warnings),
        "violations": [f.to_dict() for f in result.violations],
        "warnings": [f.to_dict() for f in result.warnings],
        "skipped_unknown": [f.to_dict() for f in result.skipped_unknown],
    }
    return json.dumps(payload, indent=2, sort_keys=False)


def _build_parser() -> argparse.ArgumentParser:
    """Builds the CLI argument parser."""
    parser = argparse.ArgumentParser(
        description=(
            "Validate Terraform plan google_project_service enablements "
            "against an approved service allowlist."
        )
    )
    parser.add_argument(
        "plan_file",
        help="Path to `terraform show -json <planfile>` output, or `-` for "
        "stdin.",
    )
    parser.add_argument(
        "--allowlist-yaml",
        action="append",
        default=[],
        metavar="PATH",
        help=(
            "Path to a Stellar Engine gcp.restrictServiceUsage org-policy "
            "YAML file or plain YAML service list. May be repeated."
        ),
    )
    parser.add_argument(
        "--allowlist-file",
        action="append",
        default=[],
        metavar="PATH",
        help=(
            "Path to a newline-delimited service allowlist file (# comments "
            "ignored). May be repeated."
        ),
    )
    parser.add_argument(
        "--denylist",
        action="append",
        default=[],
        metavar="SERVICE",
        help=(
            "Service name (or comma-separated names) explicitly disallowed "
            "even if present in an allowlist. May be repeated."
        ),
    )
    parser.add_argument(
        "--warn-ungoverned",
        action="store_true",
        default=False,
        help=(
            "Emit warnings for planned APIs not governed by "
            "gcp.restrictServiceUsage."
        ),
    )
    parser.add_argument(
        "--ungoverned-file",
        action="append",
        default=[],
        metavar="PATH",
        help=(
            "Path to additional newline-delimited service names not governed "
            "by gcp.restrictServiceUsage (implies --warn-ungoverned). May be "
            "repeated."
        ),
    )
    parser.add_argument(
        "--allow-unknown",
        action="store_true",
        default=False,
        help=(
            "Allow planned service resources whose service name is unknown at "
            "plan time instead of failing closed."
        ),
    )
    parser.add_argument(
        "--format",
        choices=("text", "json"),
        default="text",
        help="Output format (default: text).",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    """CLI entry point returning deterministic exit code 0, 1, or 2."""
    parser = _build_parser()
    args = parser.parse_args(argv)

    has_allowlist = bool(args.allowlist_yaml or args.allowlist_file)
    denylist: set[str] = set()
    for entry in args.denylist:
        for part in entry.split(","):
            normalized = normalize_service_name(part)
            if normalized:
                denylist.add(normalized)

    if not has_allowlist and not denylist:
        print(
            "Error: provide at least one --allowlist-yaml, --allowlist-file, "
            "or --denylist argument.",
            file=sys.stderr,
        )
        return 2

    try:
        allowlist: set[str] | None = set() if has_allowlist else None
        if allowlist is not None:
            for yaml_path in args.allowlist_yaml:
                allowlist.update(load_allowlist_yaml(pathlib.Path(yaml_path)))
            for list_path in args.allowlist_file:
                allowlist.update(
                    load_service_list_file(
                        pathlib.Path(list_path),
                        "Allowlist file",
                    )
                )

        ungoverned: set[str] = set(DEFAULT_UNGOVERNED_SERVICES)
        for ungoverned_path in args.ungoverned_file:
            ungoverned.update(
                load_service_list_file(
                    pathlib.Path(ungoverned_path),
                    "Ungoverned service file",
                )
            )
        warn_ungoverned = bool(args.warn_ungoverned or args.ungoverned_file)

        plan = load_plan_json(args.plan_file)
    except PlanGateError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 2

    planned_services = extract_planned_services(plan)
    result = evaluate_plan_services(
        planned_services=planned_services,
        allowlist=allowlist,
        denylist=denylist,
        allow_unknown=args.allow_unknown,
        warn_ungoverned=warn_ungoverned,
        ungoverned_services=ungoverned,
    )

    if args.format == "json":
        print(format_json_report(result, args.plan_file))
    else:
        print(format_text_report(result))

    return 0 if result.passed else 1


if __name__ == "__main__":
    sys.exit(main())
