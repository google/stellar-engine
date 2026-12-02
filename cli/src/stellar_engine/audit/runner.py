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

"""Runs the selected collectors and assembles the audit report."""

from collections.abc import Callable
import datetime

from stellar_engine.audit import api as audit_api
from stellar_engine.audit import assured_workloads
from stellar_engine.audit import context
from stellar_engine.audit import iam_deny
from stellar_engine.audit import inventory
from stellar_engine.audit import model
from stellar_engine.audit import org_policy
from stellar_engine.audit import vpc_sc

Collector = Callable[[context.Context], model.CollectorResult]

# The order of `--collector` choices and of the report sections.
COLLECTORS: dict[str, Collector] = {
    assured_workloads.NAME: assured_workloads.collect,
    org_policy.NAME: org_policy.collect,
    iam_deny.NAME: iam_deny.collect,
    vpc_sc.NAME: vpc_sc.collect,
    inventory.NAME: inventory.collect,
}
# Collectors that need the folder and project walk.
_NEEDS_WALK = {org_policy.NAME, iam_deny.NAME, inventory.NAME, vpc_sc.NAME}
_NEEDS_SERVICES = {org_policy.NAME, inventory.NAME}


def _drain_warnings(
    cloud: audit_api.AuditApi, result: model.CollectorResult
) -> None:
    consume = getattr(cloud, "consume_warnings", None)
    if callable(consume):
        drained = consume()
        if isinstance(drained, list):
            for message in drained:
                result.warning(str(message))


def run(
    cloud: audit_api.AuditApi,
    options: context.Options,
    selected: list[str],
    now: Callable[[], datetime.datetime] | None = None,
) -> model.Report:
    """Runs the selected collectors in their fixed order.

    Args:
        cloud: Read-only Google Cloud facade.
        options: Scope and limits from the command line.
        selected: Collector names; an empty list selects every collector.
        now: Clock for `generated_at`, injectable for snapshot tests.

    Returns:
        The report, with a `hierarchy` section when a collector walked the
        folder tree.
    """
    chosen = [name for name in COLLECTORS if not selected or name in selected]
    ctx = context.Context(api=cloud, options=options)
    results: list[model.CollectorResult] = []
    if _NEEDS_WALK.intersection(chosen):
        hierarchy = context.walk(ctx)
        if _NEEDS_SERVICES.intersection(chosen):
            context.load_services(ctx, hierarchy)
        _drain_warnings(cloud, hierarchy)
        results.append(hierarchy)
    for name in chosen:
        collector_result = COLLECTORS[name](ctx)
        _drain_warnings(cloud, collector_result)
        results.append(collector_result)
    clock = now or (lambda: datetime.datetime.now(datetime.UTC))
    scope = model.Scope(
        org_id=options.org_id,
        roots=options.roots,
        projects=options.projects,
        collectors=tuple(chosen),
        aw_locations=options.aw_locations,
        constraints=options.constraints,
        build_locations=options.build_locations,
        log_days=options.log_days,
    )
    stamp = clock().astimezone(datetime.UTC).strftime("%Y-%m-%dT%H:%M:%SZ")
    return model.Report(generated_at=stamp, scope=scope, results=results)
