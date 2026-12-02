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

"""Findings, collector results, and the audit report document.

The report is plain data so that the JSON output, the table, and the
Markdown summary render the same content. `SCHEMA_VERSION` changes
whenever a key is renamed or removed; adding keys keeps the version.
"""

import dataclasses
import enum
from typing import Any

SCHEMA_VERSION = 1

EXIT_CLEAN = 0
EXIT_FINDINGS = 1
EXIT_ERRORS = 2


class Severity(enum.StrEnum):
    """How urgently an operator should look at a finding."""

    HIGH = "high"
    MEDIUM = "medium"
    LOW = "low"


SEVERITY_ORDER = {Severity.HIGH: 0, Severity.MEDIUM: 1, Severity.LOW: 2}


class Status(enum.StrEnum):
    """Whether a collector read everything it tried to read."""

    OK = "ok"
    PARTIAL = "partial"
    WARNING = "warning"
    ERROR = "error"


@dataclasses.dataclass(frozen=True)
class Finding:
    """One posture issue that an operator should review.

    Attributes:
        rule: Stable identifier such as `aw.violation.unresolved`.
        severity: How urgent the finding is.
        resource: Full resource name the finding is about.
        message: One sentence that states the issue.
        remediation: One sentence that states the next step.
    """

    rule: str
    severity: Severity
    resource: str
    message: str
    remediation: str = ""

    def sort_key(self) -> tuple[int, str, str, str]:
        """Orders findings by severity, rule, resource, then message."""
        return (
            SEVERITY_ORDER[self.severity],
            self.rule,
            self.resource,
            self.message,
        )


def _has_content(value: Any) -> bool:
    """Returns whether a data value holds anything that was read."""
    if isinstance(value, dict):
        return any(_has_content(item) for item in value.values())
    if isinstance(value, list):
        return bool(value)
    return value not in (None, "", 0, False)


@dataclasses.dataclass
class CollectorResult:
    """What one collector read, found, and failed to read.

    Attributes:
        name: Collector name, such as `assured-workloads`.
        data: Inventory in JSON-ready form.
        findings: Posture issues.
        errors: One line per failed read, naming the call and resource.
        warnings: Partial-coverage warnings, such as optional disabled APIs
            or truncated pagination.
        notes: Context that is not an issue, such as skipped projects.
    """

    name: str
    data: dict[str, Any] = dataclasses.field(default_factory=dict)
    findings: list[Finding] = dataclasses.field(default_factory=list)
    errors: list[str] = dataclasses.field(default_factory=list)
    warnings: list[str] = dataclasses.field(default_factory=list)
    notes: list[str] = dataclasses.field(default_factory=list)
    read_succeeded: bool | None = None

    @property
    def status(self) -> Status:
        """Derives the status from errors, warnings, and data."""
        if self.errors:
            has_data = (
                self.read_succeeded
                if self.read_succeeded is not None
                else _has_content(self.data)
            )
            return Status.PARTIAL if has_data else Status.ERROR
        if self.warnings:
            return Status.WARNING
        return Status.OK

    def warning(self, message: str) -> None:
        """Records one partial-coverage warning."""
        first_line = (str(message).splitlines() or ["warning"])[0]
        prefixed = (
            first_line
            if first_line.startswith("Warning:")
            else f"Warning: {first_line}"
        )
        self.warnings.append(prefixed)

    def error(self, call: str, resource: str, error: Exception) -> None:
        """Records one failed read.

        Args:
            call: Short name of the API method, such as `violations.list`.
            resource: Resource the call read.
            error: The error raised by the API facade.
        """
        first_line = (str(error).splitlines() or [type(error).__name__])[0]
        self.errors.append(f"{call} {resource}: {first_line}")


@dataclasses.dataclass(frozen=True)
class Scope:
    """What the operator asked the audit to read.

    Attributes:
        org_id: Numeric organization ID.
        roots: Folder or organization names that the walk starts from.
        projects: Extra project IDs to inventory and to query logs in.
        collectors: Names of the collectors that ran.
        aw_locations: Assured Workloads locations that were listed.
        constraints: Organization policy constraints that were read.
        build_locations: Cloud Build locations that were listed.
        log_days: Days of audit logs read, or 0 when logs were not read.
    """

    org_id: str
    roots: tuple[str, ...]
    projects: tuple[str, ...]
    collectors: tuple[str, ...]
    aw_locations: tuple[str, ...]
    constraints: tuple[str, ...]
    build_locations: tuple[str, ...]
    log_days: int


@dataclasses.dataclass
class Report:
    """The complete result of one `stellar audit` run."""

    generated_at: str
    scope: Scope
    results: list[CollectorResult]

    @property
    def findings(self) -> list[Finding]:
        """Returns every finding, most urgent first."""
        found = [f for result in self.results for f in result.findings]
        return sorted(found, key=Finding.sort_key)

    @property
    def has_errors(self) -> bool:
        """Returns whether any collector failed to read something."""
        return any(result.errors for result in self.results)

    @property
    def has_warnings(self) -> bool:
        """Returns whether any collector recorded a warning."""
        return any(result.warnings for result in self.results)

    def exit_code(self, *, strict: bool = False) -> int:
        """Returns 2 on read errors (or warnings under `--strict`), else 1/0.

        Errors win over findings: an incomplete audit is never reported as
        merely having findings, because a missing read can hide one.
        """
        if self.has_errors or (strict and self.has_warnings):
            return EXIT_ERRORS
        if self.findings:
            return EXIT_FINDINGS
        return EXIT_CLEAN

    def summary(self) -> dict[str, int]:
        """Returns finding counts by severity plus warning and error counts."""
        counts = {severity.value: 0 for severity in Severity}
        for finding in self.findings:
            counts[finding.severity.value] += 1
        counts["warnings"] = sum(
            len(result.warnings) for result in self.results
        )
        counts["errors"] = sum(len(result.errors) for result in self.results)
        return counts

    def to_dict(self, *, strict: bool = False) -> dict[str, Any]:
        """Returns the JSON document for `--format json` and `--output`."""
        return {
            "schema_version": SCHEMA_VERSION,
            "generated_at": self.generated_at,
            "exit_code": self.exit_code(strict=strict),
            "scope": {
                "org_id": self.scope.org_id,
                "roots": list(self.scope.roots),
                "projects": list(self.scope.projects),
                "collectors": list(self.scope.collectors),
                "aw_locations": list(self.scope.aw_locations),
                "constraints": list(self.scope.constraints),
                "build_locations": list(self.scope.build_locations),
                "log_days": self.scope.log_days,
            },
            "summary": self.summary(),
            "findings": [
                {
                    "collector": collector,
                    "rule": f.rule,
                    "severity": f.severity.value,
                    "resource": f.resource,
                    "message": f.message,
                    "remediation": f.remediation,
                }
                for collector, f in sorted(
                    (
                        (result.name, finding)
                        for result in self.results
                        for finding in result.findings
                    ),
                    key=lambda pair: (*pair[1].sort_key(), pair[0]),
                )
            ],
            "collectors": {
                result.name: {
                    "status": result.status.value,
                    "errors": list(result.errors),
                    "warnings": list(result.warnings),
                    "notes": list(result.notes),
                    "data": result.data,
                }
                for result in self.results
            },
        }
