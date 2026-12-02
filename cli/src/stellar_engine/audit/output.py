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

"""Rendering and private file output for the audit report.

Every renderer takes the redacted report document, never the live report
objects, so the table, the JSON, and the files show the same redacted
content. Files are created with `O_EXCL | O_NOFOLLOW` and mode 0600 under
umask 077, inside a directory created with mode 0700.
"""

import contextlib
import hashlib
import json
import os
import pathlib
import stat
from typing import Any

from rich import console as rich_console
from rich import markup as rich_markup
from rich import table as rich_table

from stellar_engine.audit import redact

_STATUS_STYLE = {
    "ok": "green",
    "partial": "yellow",
    "warning": "yellow",
    "error": "red",
}
_SEVERITY_STYLE = {"high": "red", "medium": "yellow", "low": "cyan"}
_PRIVATE_FILE = 0o600
_PRIVATE_DIR = 0o700
_GROUP_OTHER = 0o077


class OutputError(Exception):
    """Raised when the report cannot be written safely."""


def prepare(
    document: dict[str, Any], redactor: redact.Redactor
) -> tuple[dict[str, Any], str]:
    """Redacts the document and returns it with its verified JSON text.

    Raises:
        RedactionError: When redaction fails or leaves a credential, or an
            email when email redaction is on.
    """
    redacted = redactor.apply(document)
    text = json.dumps(redacted, indent=2, sort_keys=False) + "\n"
    redactor.verify(text)
    return redacted, text


def render_table(
    console: rich_console.Console, document: dict[str, Any]
) -> None:
    """Prints the collector status table and the findings table."""
    status = rich_table.Table(title="stellar audit", title_justify="left")
    status.add_column("Collector")
    status.add_column("Status")
    status.add_column("Findings", justify="right")
    status.add_column("Errors", justify="right")
    for name, section in document["collectors"].items():
        style = _STATUS_STYLE.get(section["status"], "")
        status.add_row(
            rich_markup.escape(name),
            f"[{style}]{section['status']}[/{style}]"
            if style
            else rich_markup.escape(str(section["status"])),
            str(sum(1 for f in document["findings"] if f["collector"] == name)),
            str(len(section["errors"])),
        )
    console.print(status)
    if document["findings"]:
        findings = rich_table.Table(title="Findings", title_justify="left")
        findings.add_column("Severity")
        findings.add_column("Rule", no_wrap=True)
        findings.add_column("Resource", overflow="fold")
        findings.add_column("Finding", overflow="fold")
        for finding in document["findings"]:
            style = _SEVERITY_STYLE[finding["severity"]]
            findings.add_row(
                f"[{style}]{finding['severity']}[/{style}]",
                rich_markup.escape(str(finding["rule"])),
                rich_markup.escape(str(finding["resource"])),
                rich_markup.escape(str(finding["message"])),
            )
        console.print(findings)
    for name, section in document["collectors"].items():
        safe_name = rich_markup.escape(name)
        for line in section["errors"]:
            console.print(
                f"[red]error[/red] {safe_name}: {rich_markup.escape(line)}",
                markup=True,
            )
        for line in section.get("warnings", []):
            console.print(
                f"[yellow]warning[/yellow] {safe_name}: "
                f"{rich_markup.escape(line)}",
                markup=True,
            )
        for line in section["notes"]:
            if line.startswith("Warning:"):
                console.print(
                    f"[yellow]warning[/yellow] {safe_name}: "
                    f"{rich_markup.escape(line)}",
                    markup=True,
                )
            else:
                console.print(
                    f"[dim]note[/dim] {safe_name}: {rich_markup.escape(line)}",
                    markup=True,
                )
    summary = document["summary"]
    console.print(
        f"{summary['high']} high, {summary['medium']} medium, "
        f"{summary['low']} low, {summary.get('warnings', 0)} warnings, "
        f"{summary['errors']} errors."
    )


def render_markdown(document: dict[str, Any]) -> str:
    """Returns a Markdown summary for reviewers who do not read JSON."""
    scope = document["scope"]
    summary = document["summary"]
    lines = [
        "# stellar audit",
        "",
        f"- Generated: {document['generated_at']}",
        f"- Organization: {scope['org_id']}",
        f"- Roots: {', '.join(scope['roots'])}",
        f"- Collectors: {', '.join(scope['collectors'])}",
        (
            f"- Findings: {summary['high']} high, {summary['medium']} medium, "
            f"{summary['low']} low"
        ),
        f"- Warnings: {summary.get('warnings', 0)}",
        f"- Read errors: {summary['errors']}",
        f"- Exit code: {document['exit_code']}",
        "",
        "## Collectors",
        "",
        "| Collector | Status | Errors |",
        "| --- | --- | --- |",
    ]
    lines.extend(
        f"| {name} | {section['status']} | {len(section['errors'])} |"
        for name, section in document["collectors"].items()
    )
    lines.extend(["", "## Findings", ""])
    if not document["findings"]:
        lines.append("No findings.")
    else:
        lines.extend(
            [
                "| Severity | Rule | Resource | Finding |",
                "| --- | --- | --- | --- |",
            ]
        )
        lines.extend(
            f"| {f['severity']} | `{f['rule']}` | `{_cell(f['resource'])}` | "
            f"{_cell(f['message'])} |"
            for f in document["findings"]
        )
    errors = [
        f"- {name}: {line}"
        for name, section in document["collectors"].items()
        for line in section["errors"]
    ]
    if errors:
        lines.extend(["", "## Read errors", "", *errors])
    warnings = [
        f"- {name}: {line}"
        for name, section in document["collectors"].items()
        for line in section.get("warnings", [])
    ]
    if warnings:
        lines.extend(["", "## Warnings", "", *warnings])
    notes = [
        f"- {name}: {line}"
        for name, section in document["collectors"].items()
        for line in section["notes"]
    ]
    if notes:
        lines.extend(["", "## Notes", "", *notes])
    return "\n".join(lines) + "\n"


def _cell(text: str) -> str:
    return text.replace("|", "\\|").replace("\r\n", " ").replace("\n", " ")


def _private_dir(directory: pathlib.Path) -> list[str]:
    """Creates or checks the output directory and returns warnings."""
    if directory.is_symlink():
        raise OutputError(f"Refusing to write into symlink {directory}.")
    if directory.exists():
        if not directory.is_dir():
            raise OutputError(f"{directory} is not a directory.")
        mode = stat.S_IMODE(directory.stat().st_mode)
        if mode & _GROUP_OTHER:
            return [
                f"{directory} has mode {mode:o}; other users may list the "
                "report files. Use a directory with mode 700."
            ]
        return []
    directory.mkdir(parents=True, mode=_PRIVATE_DIR)
    directory.chmod(_PRIVATE_DIR)
    return []


def _write_private(path: pathlib.Path, data: bytes) -> None:
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
    try:
        descriptor = os.open(path, flags, _PRIVATE_FILE)
    except FileExistsError as error:
        raise OutputError(f"Refusing to overwrite {path}.") from error
    try:
        with os.fdopen(descriptor, "wb") as handle:
            os.fchmod(handle.fileno(), _PRIVATE_FILE)
            handle.write(data)
            handle.flush()
            os.fsync(handle.fileno())
    except BaseException:
        path.unlink(missing_ok=True)
        raise


@contextlib.contextmanager
def _umask(value: int):
    previous = os.umask(value)
    try:
        yield
    finally:
        os.umask(previous)


def write_bundle(
    directory: pathlib.Path,
    stamp: str,
    json_text: str,
    markdown_text: str,
) -> tuple[list[pathlib.Path], list[str]]:
    """Writes the JSON report, the Markdown summary, and their checksums.

    Args:
        directory: Output directory; created with mode 0700 if missing.
        stamp: UTC timestamp in `YYYYMMDDTHHMMSSZ` form for the file names.
        json_text: Redacted and verified JSON report.
        markdown_text: Markdown summary rendered from the same document.

    Returns:
        The written paths, and warnings such as a permissive directory or a
        file system that ignores POSIX modes.

    Raises:
        OutputError: When a target exists, the directory is a symlink, or a
            write fails; files written before the failure are removed.
    """
    written: list[pathlib.Path] = []
    with _umask(_GROUP_OTHER):
        warnings = _private_dir(directory)
        base = directory / f"stellar-audit-{stamp}"
        contents = {
            base.with_suffix(".json"): json_text.encode(),
            base.with_suffix(".md"): markdown_text.encode(),
        }
        sums = "".join(
            f"{hashlib.sha256(data).hexdigest()}  {path.name}\n"
            for path, data in contents.items()
        )
        contents[base.with_suffix(".sha256")] = sums.encode()
        try:
            for path, data in contents.items():
                _write_private(path, data)
                written.append(path)
        except OSError as error:
            for path in written:
                path.unlink(missing_ok=True)
            raise OutputError(f"Cannot write {directory}: {error}") from error
        except OutputError:
            for path in written:
                path.unlink(missing_ok=True)
            raise
    for path in written:
        mode = stat.S_IMODE(path.stat().st_mode)
        if mode != _PRIVATE_FILE:
            warnings.append(
                f"{path} has mode {mode:o}, not 600; the file system ignores "
                "POSIX permissions (for example a Windows drive mounted "
                "under /mnt). Move the files to a native directory."
            )
    return written, warnings
