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

"""Effective organization policies across the walked folders and projects.

For every folder and project the collector records the effective value of
each constraint and whether the node sets its own
`gcp.restrictServiceUsage` policy. For projects it compares the enabled
services with the effective `gcp.restrictServiceUsage` policy and reports
the enabled services that the policy does not allow, which are the
services a tighter allowlist would break or that Assured Workloads flags.
"""

import dataclasses

from stellar_engine.audit import api as audit_api
from stellar_engine.audit import context
from stellar_engine.audit import model
from stellar_engine.gcp import api

NAME = "org-policy"
RULE_DISALLOWED = "org_policy.restrict_service_usage.enabled_not_allowed"
_SUPPORTED_SERVICES_URL = (
    "https://cloud.google.com/organization-policy/reference/"
    "services-that-support-restricting-service-usage"
)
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


@dataclasses.dataclass(frozen=True)
class ListPolicy:
    """The parts of an effective list policy that decide a value.

    Attributes:
        allow_all: A rule allows every value.
        deny_all: A rule denies every value.
        allowed: Values that a rule allows.
        denied: Values that a rule denies.
        conditional: A rule has a condition, which this audit cannot
            evaluate, so the policy cannot decide any value.
        enforce: The boolean rule value, or None for list constraints.
    """

    allow_all: bool = False
    deny_all: bool = False
    allowed: frozenset[str] = frozenset()
    denied: frozenset[str] = frozenset()
    conditional: bool = False
    enforce: bool | None = None

    def allows(self, value: str) -> bool | None:
        """Returns whether the policy allows `value`, or None if unknown."""
        if self.conditional:
            return None
        if value in self.denied or self.deny_all:
            return False
        if self.allow_all or not self.allowed:
            return True
        return value in self.allowed

    def to_dict(self) -> dict[str, object]:
        """Returns the JSON summary of the policy."""
        summary: dict[str, object] = {
            "allow_all": self.allow_all,
            "deny_all": self.deny_all,
            "allowed_values": sorted(self.allowed),
            "denied_values": sorted(self.denied),
            "conditional": self.conditional,
        }
        if self.enforce is not None:
            summary["enforce"] = self.enforce
        return summary


def _value(raw: str) -> str:
    # List values may carry the `is:` prefix; `under:` values name
    # resource hierarchy subtrees and never match a service name.
    return raw.removeprefix("is:")


def parse_policy(doc: audit_api.Json | None) -> ListPolicy:
    """Parses the `spec` of an organization policy into a `ListPolicy`.

    An empty or missing spec means no restriction, which `ListPolicy()`
    already models.
    """
    rules = ((doc or {}).get("spec") or {}).get("rules") or []
    allowed: set[str] = set()
    denied: set[str] = set()
    flags = {"allow_all": False, "deny_all": False, "conditional": False}
    enforce: bool | None = None
    for rule in rules:
        if rule.get("condition"):
            flags["conditional"] = True
        if rule.get("allowAll") is True:
            flags["allow_all"] = True
        if rule.get("denyAll") is True:
            flags["deny_all"] = True
        if "enforce" in rule:
            enforce = bool(rule["enforce"])
        values = rule.get("values") or {}
        allowed.update(_value(v) for v in values.get("allowedValues") or [])
        denied.update(_value(v) for v in values.get("deniedValues") or [])
    return ListPolicy(
        allow_all=flags["allow_all"],
        deny_all=flags["deny_all"],
        allowed=frozenset(allowed),
        denied=frozenset(denied),
        conditional=flags["conditional"],
        enforce=enforce,
    )


def _read_node(
    ctx: context.Context, resource: str, project_id: str | None
) -> context.Partial:
    partial = context.Partial()
    constraints: dict[str, object] = {}
    rsu: ListPolicy | None = None
    for constraint in ctx.options.constraints:
        try:
            doc = ctx.api.effective_policy(resource, constraint)
        except api.CloudError as error:
            partial.error("policies.getEffectivePolicy", resource, error)
            continue
        policy = parse_policy(doc)
        constraints[constraint] = policy.to_dict()
        if constraint == context.SERVICE_RSU:
            rsu = policy
    entry: dict[str, object] = {
        "resource": resource,
        "effective": constraints,
    }
    if context.SERVICE_RSU in ctx.options.constraints:
        try:
            own = ctx.api.own_policy(resource, context.SERVICE_RSU)
        except api.CloudError as error:
            partial.error("policies.get", resource, error)
        else:
            entry["sets_own_restrict_service_usage"] = own is not None
    if project_id is not None and rsu is not None:
        _compare_services(ctx, resource, project_id, rsu, entry, partial)
    if (
        constraints
        or "sets_own_restrict_service_usage" in entry
        or "enabled_services" in entry
    ):
        partial.data = entry
    return partial


def _compare_services(
    ctx: context.Context,
    resource: str,
    project_id: str,
    rsu: ListPolicy,
    entry: dict[str, object],
    partial: context.Partial,
) -> None:
    enabled = ctx.services.get(project_id)
    if enabled is None:
        partial.notes.append(
            f"{resource}: enabled services unknown, so the "
            "gcp.restrictServiceUsage comparison was skipped."
        )
        return
    if rsu.conditional:
        partial.notes.append(
            f"{resource}: the effective gcp.restrictServiceUsage policy has "
            "conditional rules, so the comparison was skipped."
        )
        return
    ignored = DEFAULT_UNGOVERNED_SERVICES | set(ctx.options.ignore_services)
    disallowed = sorted(
        service
        for service in enabled
        if service not in ignored and rsu.allows(service) is False
    )
    entry["enabled_services"] = len(enabled)
    entry["enabled_not_allowed"] = disallowed
    if disallowed:
        partial.findings.append(
            model.Finding(
                rule=RULE_DISALLOWED,
                severity=model.Severity.MEDIUM,
                resource=resource,
                message=(
                    f"{len(disallowed)} enabled services are not allowed by "
                    "the effective gcp.restrictServiceUsage policy: "
                    f"{', '.join(disallowed)}."
                ),
                remediation=(
                    "Disable each service or add it to the allowlist; only "
                    "services on the supported list are governed, see "
                    f"{_SUPPORTED_SERVICES_URL}. Pass --ignore-service for a "
                    "service that the constraint does not govern."
                ),
            )
        )


def collect(ctx: context.Context) -> model.CollectorResult:
    """Reads effective policies on every walked folder and project."""
    result = model.CollectorResult(NAME)
    nodes: list[tuple[str, str | None]] = [
        (folder.name, None) for folder in ctx.folders
    ]
    nodes.extend((project.name, project.project_id) for project in ctx.projects)
    reads = context.fan_out(
        nodes,
        lambda node: _read_node(ctx, node[0], node[1]),
        ctx.options.workers,
    )
    entries = []
    for read in reads:
        read.merge_into(result)
        if read.data is not None:
            entries.append(read.data)
    result.data = {"resources": entries}
    return result
