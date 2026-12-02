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

"""Shared audit state: options, the resource hierarchy walk, and fan-out.

The walk reads the folder tree once, breadth first, so every collector
works on the same folders and projects. Per-project reads fan out over a
thread pool; each task returns a `Partial` that the caller merges in the
main thread, so collector results are never shared across threads.
"""

from collections.abc import Callable, Iterable
from concurrent import futures
import dataclasses
from typing import Any

from stellar_engine.audit import api as audit_api
from stellar_engine.audit import model
from stellar_engine.gcp import api

HIERARCHY = "hierarchy"
SERVICE_RSU = "gcp.restrictServiceUsage"
DEFAULT_AW_LOCATIONS = ("us", "us-east4")
DEFAULT_BUILD_LOCATIONS = ("global", "us-east4")
DEFAULT_CONSTRAINTS = (
    SERVICE_RSU,
    "gcp.resourceLocations",
    "gcp.restrictNonCmekServices",
)


@dataclasses.dataclass(frozen=True)
class Options:
    """Operator choices that shape what the collectors read.

    Attributes:
        org_id: Numeric organization ID.
        folders: Folder IDs to walk; empty walks the whole organization.
        projects: Extra project IDs to inventory and to query logs in.
        aw_locations: Assured Workloads locations to list.
        constraints: Organization policy constraints to read.
        build_locations: Cloud Build locations to list triggers in.
        max_depth: Deepest folder level to walk below a root.
        violation_limit: Most violations to read per workload.
        log_days: Days of audit logs to read; 0 reads no logs.
        log_limit: Most log entries to read per query.
        ignore_services: Services that never count as disallowed.
        workers: Parallel reads for per-project calls.
    """

    org_id: str
    folders: tuple[str, ...] = ()
    projects: tuple[str, ...] = ()
    aw_locations: tuple[str, ...] = DEFAULT_AW_LOCATIONS
    constraints: tuple[str, ...] = DEFAULT_CONSTRAINTS
    build_locations: tuple[str, ...] = DEFAULT_BUILD_LOCATIONS
    max_depth: int = 6
    violation_limit: int = 1000
    log_days: int = 0
    log_limit: int = 500
    ignore_services: tuple[str, ...] = ()
    workers: int = 8

    @property
    def roots(self) -> tuple[str, ...]:
        """Returns the resource names that the walk starts from."""
        if self.folders:
            return tuple(f"folders/{folder}" for folder in self.folders)
        return (f"organizations/{self.org_id}",)


@dataclasses.dataclass(frozen=True)
class Folder:
    """A folder or the organization node that the walk visited."""

    name: str
    display_name: str
    parent: str
    depth: int


@dataclasses.dataclass(frozen=True)
class Project:
    """An active project that the walk or `--project` found.

    Attributes:
        project_id: Project ID, used for every per-project call.
        number: Project number, which perimeters and logs use.
        parent: Parent folder or organization name.
        explicit: Whether the operator named it with `--project`.
    """

    project_id: str
    number: str
    parent: str
    explicit: bool = False

    @property
    def name(self) -> str:
        """Returns `projects/<id>`."""
        return f"projects/{self.project_id}"


@dataclasses.dataclass
class Partial:
    """Result of one fan-out task, merged into a collector result."""

    data: Any = None
    findings: list[model.Finding] = dataclasses.field(default_factory=list)
    errors: list[str] = dataclasses.field(default_factory=list)
    warnings: list[str] = dataclasses.field(default_factory=list)
    notes: list[str] = dataclasses.field(default_factory=list)

    def error(self, call: str, resource: str, error: Exception) -> None:
        """Records one failed read, like `CollectorResult.error`."""
        first_line = (str(error).splitlines() or [type(error).__name__])[0]
        self.errors.append(f"{call} {resource}: {first_line}")

    def warning(self, message: str) -> None:
        """Records one partial-coverage warning."""
        first_line = (str(message).splitlines() or ["warning"])[0]
        prefixed = (
            first_line
            if first_line.startswith("Warning:")
            else f"Warning: {first_line}"
        )
        self.warnings.append(prefixed)

    def merge_into(self, result: model.CollectorResult) -> None:
        """Appends the findings, errors, warnings, and notes to a result."""
        result.findings.extend(self.findings)
        result.errors.extend(self.errors)
        result.warnings.extend(self.warnings)
        result.notes.extend(self.notes)


def fan_out[T](
    items: Iterable[T], task: Callable[[T], Partial], workers: int
) -> list[Partial]:
    """Runs `task` for each item and returns the partials in item order.

    Args:
        items: Inputs, such as projects.
        task: Reads for one item. It must catch `CloudError` itself.
        workers: Thread pool size; 1 runs the tasks inline.
    """
    listed = list(items)
    if workers <= 1 or len(listed) <= 1:
        return [task(item) for item in listed]
    with futures.ThreadPoolExecutor(max_workers=workers) as pool:
        return list(pool.map(task, listed))


@dataclasses.dataclass
class Context:
    """Everything the collectors share during one run."""

    api: audit_api.AuditApi
    options: Options
    folders: list[Folder] = dataclasses.field(default_factory=list)
    projects: list[Project] = dataclasses.field(default_factory=list)
    services: dict[str, list[str] | None] = dataclasses.field(
        default_factory=dict
    )

    def project_numbers(self) -> dict[str, Project]:
        """Returns the projects keyed by project number."""
        return {project.number: project for project in self.projects}


def _project(doc: audit_api.Json, explicit: bool = False) -> Project | None:
    project_id = doc.get("projectId") or ""
    if not project_id:
        return None
    return Project(
        project_id=project_id,
        number=str(doc.get("name", "")).removeprefix("projects/"),
        parent=str(doc.get("parent", "")),
        explicit=explicit,
    )


def _visit_root(
    ctx: Context, root: str, result: model.CollectorResult
) -> Folder | None:
    if root.startswith("organizations/"):
        return Folder(root, root, "", 0)
    try:
        doc = ctx.api.get_folder(root)
    except api.CloudError as error:
        result.error("folders.get", root, error)
        return None
    if doc is None:
        result.error("folders.get", root, api.CloudError("not found"))
        return None
    return Folder(
        root, str(doc.get("displayName", root)), str(doc.get("parent", "")), 0
    )


def _children(
    ctx: Context, folder: Folder
) -> tuple[list[audit_api.Json], list[audit_api.Json], Partial, bool]:
    partial = Partial()
    folders: list[audit_api.Json] = []
    projects: list[audit_api.Json] = []
    succeeded = False
    try:
        folders = ctx.api.list_folders(folder.name)
    except api.CloudError as error:
        partial.error("folders.list", folder.name, error)
    else:
        succeeded = True
    try:
        projects = ctx.api.list_projects(folder.name)
    except api.CloudError as error:
        partial.error("projects.list", folder.name, error)
    else:
        succeeded = True
    return folders, projects, partial, succeeded


def walk(ctx: Context) -> model.CollectorResult:
    """Walks the folder tree under each root, breadth first.

    Fills `ctx.folders` and `ctx.projects`, then adds the `--project`
    projects that the walk did not reach.

    Returns:
        The `hierarchy` collector result with the folder and project lists.
    """
    result = model.CollectorResult(HIERARCHY)
    seen_folders: set[str] = set()
    seen_projects: set[str] = set()
    any_read_ok = False
    level: list[Folder] = []
    for root in ctx.options.roots:
        folder = _visit_root(ctx, root, result)
        if folder is not None:
            if not root.startswith("organizations/"):
                any_read_ok = True
            level.append(folder)
    while level:
        ctx.folders.extend(f for f in level if f.name not in seen_folders)
        seen_folders.update(f.name for f in level)
        next_level: list[Folder] = []
        reads = fan_out(
            level,
            lambda f: Partial(data=_children(ctx, f)),
            ctx.options.workers,
        )
        for folder, read in zip(level, reads, strict=True):
            child_folders, child_projects, partial, succeeded = read.data
            if succeeded:
                any_read_ok = True
            partial.merge_into(result)
            for doc in child_projects:
                project = _project(doc)
                if project and project.project_id not in seen_projects:
                    seen_projects.add(project.project_id)
                    ctx.projects.append(project)
            for doc in child_folders:
                name = str(doc.get("name", ""))
                if not name or name in seen_folders:
                    continue
                if folder.depth + 1 > ctx.options.max_depth:
                    result.warning(
                        f"Stopped at {folder.name}: --max-depth "
                        f"{ctx.options.max_depth} reached."
                    )
                    break
                next_level.append(
                    Folder(
                        name,
                        str(doc.get("displayName", name)),
                        folder.name,
                        folder.depth + 1,
                    )
                )
        level = next_level
    if _add_explicit_projects(ctx, result, seen_projects):
        any_read_ok = True
    result.read_succeeded = any_read_ok
    result.data = {
        "roots": list(ctx.options.roots),
        "folders": [
            {
                "name": f.name,
                "display_name": f.display_name,
                "parent": f.parent,
                "depth": f.depth,
            }
            for f in ctx.folders
        ],
        "projects": [
            {
                "project_id": p.project_id,
                "number": p.number,
                "parent": p.parent,
                "explicit": p.explicit,
            }
            for p in ctx.projects
        ],
    }
    return result


def _add_explicit_projects(
    ctx: Context, result: model.CollectorResult, seen: set[str]
) -> bool:
    succeeded = False
    for project_id in ctx.options.projects:
        if project_id in seen:
            ctx.projects = [
                dataclasses.replace(p, explicit=True)
                if p.project_id == project_id
                else p
                for p in ctx.projects
            ]
            continue
        try:
            doc = ctx.api.get_project(project_id)
        except api.CloudError as error:
            result.error("projects.get", f"projects/{project_id}", error)
            continue
        project = _project(doc or {}, explicit=True)
        if project is None:
            result.error(
                "projects.get",
                f"projects/{project_id}",
                api.CloudError("not found"),
            )
            continue
        succeeded = True
        seen.add(project.project_id)
        ctx.projects.append(project)
    return succeeded


def load_services(ctx: Context, result: model.CollectorResult) -> None:
    """Reads the enabled services of every project into `ctx.services`.

    A project whose services cannot be read maps to None, so collectors
    skip the checks that depend on them instead of guessing.
    """

    def task(project: Project) -> Partial:
        partial = Partial()
        try:
            partial.data = ctx.api.enabled_services(project.project_id)
        except api.CloudError as error:
            partial.error("services.list", project.name, error)
        return partial

    reads = fan_out(ctx.projects, task, ctx.options.workers)
    for project, read in zip(ctx.projects, reads, strict=True):
        read.merge_into(result)
        if read.data is not None:
            result.read_succeeded = True
        ctx.services[project.project_id] = read.data
