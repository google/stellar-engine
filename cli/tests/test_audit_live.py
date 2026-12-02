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

"""Tests for the live audit facade with fake HTTP sessions and clients."""

import concurrent.futures
import dataclasses
import threading
import time

from google.api_core import exceptions as api_exceptions
from google.auth import credentials as auth_credentials
from google.auth import exceptions as auth_exceptions
from google.cloud import orgpolicy_v2
from google.cloud import resourcemanager_v3
import pytest
import requests

from stellar_engine.audit import context
from stellar_engine.audit import live as audit_live
from stellar_engine.audit import model
from stellar_engine.audit import runner
from stellar_engine.gcp import api
from stellar_engine.gcp import live


@dataclasses.dataclass
class _Response:
    status_code: int
    body: object = None

    @property
    def ok(self):
        return self.status_code < 400

    def json(self):
        if self.body is None:
            raise ValueError("no body")
        return self.body


@dataclasses.dataclass
class _Session:
    """Answers queued responses per URL and records each request."""

    responses: dict = dataclasses.field(default_factory=dict)
    requests: list = dataclasses.field(default_factory=list)
    raise_error: Exception | None = None

    def request(self, method, url, params=None, json=None, timeout=None):
        self.requests.append((method, url, dict(params or {}), json, timeout))
        if self.raise_error:
            raise self.raise_error
        queue = self.responses[url]
        return queue.pop(0) if len(queue) > 1 else queue[0]


def _rest(responses):
    session = _Session(responses)
    return (
        audit_live.LiveAuditApi(transport="rest", session=session, environ={}),
        session,
    )


def test_rest_paginates_folders():
    url = "https://cloudresourcemanager.googleapis.com/v3/folders"
    cloud, session = _rest(
        {
            url: [
                _Response(
                    200,
                    {"folders": [{"name": "folders/1"}], "nextPageToken": "t"},
                ),
                _Response(200, {"folders": [{"name": "folders/2"}]}),
            ]
        }
    )
    assert [f["name"] for f in cloud.list_folders("organizations/9")] == [
        "folders/1",
        "folders/2",
    ]
    assert session.requests[0][2] == {
        "parent": "organizations/9",
        "pageSize": 100,
    }
    assert session.requests[1][2]["pageToken"] == "t"
    assert session.requests[0][4] == 30


def test_rest_not_found_is_none():
    url = "https://orgpolicy.googleapis.com/v2/projects/p-123/policies/gcp.x"
    cloud, _ = _rest({url: [_Response(404)]})
    assert cloud.own_policy("projects/p-123", "gcp.x") is None


def test_rest_effective_policy_url():
    url = (
        "https://orgpolicy.googleapis.com/v2/folders/1/policies/"
        "gcp.restrictServiceUsage:getEffectivePolicy"
    )
    cloud, _ = _rest({url: [_Response(200, {"spec": {}})]})
    assert cloud.effective_policy("folders/1", "gcp.restrictServiceUsage") == {
        "spec": {}
    }


def test_rest_denied_and_disabled():
    url = "https://accesscontextmanager.googleapis.com/v1/accessPolicies"
    disabled = {
        "error": {
            "message": "disabled",
            "details": [
                {
                    "reason": "SERVICE_DISABLED",
                    "metadata": {
                        "service": "accesscontextmanager.googleapis.com",
                        "consumer": "projects/42",
                    },
                }
            ],
        }
    }
    cloud, _ = _rest({url: [_Response(403, disabled)]})
    with pytest.raises(api.ApiDisabledError) as caught:
        cloud.list_access_policies("9")
    assert caught.value.project == "42"
    cloud, _ = _rest({url: [_Response(401)]})
    with pytest.raises(api.AccessDeniedError, match="HTTP 401"):
        cloud.list_access_policies("9")


def test_rest_server_error_and_transport_error():
    url = "https://gkehub.googleapis.com/v1/projects/p-123/locations/-/memberships"
    cloud, _ = _rest({url: [_Response(500, {"error": {"message": "oops"}})]})
    with pytest.raises(api.CloudError, match=r"HTTP 500 .*oops"):
        cloud.list_memberships("p-123")
    cloud, session = _rest({})
    session.raise_error = requests.ConnectionError("proxy refused")
    with pytest.raises(api.CloudError, match="ConnectionError"):
        cloud.list_memberships("p-123")


def test_rest_enabled_services_sorted():
    url = "https://serviceusage.googleapis.com/v1/projects/p-123/services"
    body = {
        "services": [
            {"config": {"name": "storage.googleapis.com"}},
            {"config": {"name": "compute.googleapis.com"}},
        ]
    }
    cloud, session = _rest({url: [_Response(200, body)]})
    assert cloud.enabled_services("p-123") == [
        "compute.googleapis.com",
        "storage.googleapis.com",
    ]
    assert session.requests[0][2]["filter"] == "state:ENABLED"


def test_assured_workloads_use_regional_hosts():
    workload = "organizations/9/locations/us/workloads/w1"
    base = "https://us-assuredworkloads.googleapis.com/v1"
    cloud, session = _rest(
        {
            f"{base}/organizations/9/locations/us/workloads": [
                _Response(200, {"workloads": [{"name": workload}]})
            ],
            f"{base}/{workload}/violations": [
                _Response(
                    200,
                    {
                        "violations": [{"name": "a"}, {"name": "b"}],
                        "nextPageToken": "n",
                    },
                ),
            ],
            f"{base}/{workload}/updates": [
                _Response(200, {"workloadUpdates": [{"name": "u"}]})
            ],
        }
    )
    assert cloud.list_workloads("9", "us")[0]["name"] == workload
    assert len(cloud.list_violations(workload, 2)) == 2
    assert session.requests[1][2]["pageSize"] == 2
    # The limit stops paging even with a next page token.
    assert len(session.requests) == 2
    assert cloud.list_workload_updates(workload) == [{"name": "u"}]


def test_assured_workloads_reject_bad_names():
    cloud, _ = _rest({})
    with pytest.raises(api.CloudError, match="location"):
        cloud.list_workloads("9", "us/../x")
    with pytest.raises(api.CloudError, match="workload name"):
        cloud.list_violations("bad", 1)


def test_deny_policies_encode_attachment_point():
    point = "cloudresourcemanager.googleapis.com/organizations/9"
    url = (
        "https://iam.googleapis.com/v2/policies/"
        "cloudresourcemanager.googleapis.com%2Forganizations%2F9/denypolicies"
    )
    name = (
        "policies/cloudresourcemanager.googleapis.com%2Forganizations%2F9"
        "/denypolicies/p1"
    )
    cloud, _ = _rest(
        {
            url: [_Response(200, {"policies": [{"name": name}]})],
            f"https://iam.googleapis.com/v2/{name}": [
                _Response(200, {"name": name, "rules": []})
            ],
        }
    )
    assert cloud.list_deny_policies(point) == [{"name": name}]
    assert cloud.get_deny_policy(name) == {"name": name, "rules": []}


@pytest.mark.parametrize(
    "name", ["projects/../x", "projects/a b", "projects/%2e%2e/x", "a//b"]
)
def test_unsafe_names_are_refused(name):
    cloud, session = _rest({})
    with pytest.raises(api.CloudError, match="Refusing"):
        cloud.get_deny_policy(name)
    assert session.requests == []


def test_log_entries_post_pages_until_limit():
    url = "https://logging.googleapis.com/v2/entries:list"
    cloud, session = _rest(
        {
            url: [
                _Response(
                    200, {"entries": [{"a": 1}, {"a": 2}], "nextPageToken": "n"}
                ),
                _Response(200, {"entries": [{"a": 3}, {"a": 4}]}),
            ]
        }
    )
    entries = cloud.list_log_entries(["projects/p-123"], "f", 3)
    assert entries == [{"a": 1}, {"a": 2}, {"a": 3}]
    method, _, _, body, _ = session.requests[0]
    assert method == "POST"
    assert body["orderBy"] == "timestamp desc"
    assert body["pageSize"] == 3
    assert session.requests[1][3]["pageToken"] == "n"


@pytest.mark.parametrize(
    ("call", "url", "key"),
    [
        (
            lambda c: c.list_log_buckets("projects/p-123"),
            "https://logging.googleapis.com/v2/projects/p-123/locations/-/buckets",
            "buckets",
        ),
        (
            lambda c: c.list_perimeters("accessPolicies/9"),
            "https://accesscontextmanager.googleapis.com/v1/accessPolicies/9/"
            "servicePerimeters",
            "servicePerimeters",
        ),
        (
            lambda c: c.list_build_triggers("p-123", "us-east4"),
            "https://cloudbuild.googleapis.com/v1/projects/p-123/locations/"
            "us-east4/triggers",
            "triggers",
        ),
        (
            lambda c: c.list_wif_pools("p-123"),
            "https://iam.googleapis.com/v1/projects/p-123/locations/global/"
            "workloadIdentityPools",
            "workloadIdentityPools",
        ),
        (
            lambda c: c.list_wif_providers(
                "projects/1/locations/global/workloadIdentityPools/ci"
            ),
            "https://iam.googleapis.com/v1/projects/1/locations/global/"
            "workloadIdentityPools/ci/providers",
            "workloadIdentityPoolProviders",
        ),
        (
            lambda c: c.get_project("p-123"),
            "https://cloudresourcemanager.googleapis.com/v3/projects/p-123",
            None,
        ),
        (
            lambda c: c.get_folder("folders/1"),
            "https://cloudresourcemanager.googleapis.com/v3/folders/1",
            None,
        ),
        (
            lambda c: c.list_projects("folders/1"),
            "https://cloudresourcemanager.googleapis.com/v3/projects",
            "projects",
        ),
    ],
)
def test_rest_endpoints(call, url, key):
    body = {key: [{"name": "x"}]} if key else {"name": "x"}
    cloud, _ = _rest({url: [_Response(200, body)]})
    result = call(cloud)
    assert result == ([{"name": "x"}] if key else {"name": "x"})


def test_build_triggers_reject_bad_location():
    cloud, _ = _rest({})
    with pytest.raises(api.CloudError, match="location"):
        cloud.list_build_triggers("p-123", "us east")


class _Pager(list):
    pass


@dataclasses.dataclass
class _Folders:
    error: Exception | None = None

    def list_folders(self, parent):
        if self.error:
            raise self.error
        return _Pager(
            [resourcemanager_v3.Folder(name="folders/2", display_name="b")]
        )

    def get_folder(self, name):
        raise api_exceptions.NotFound("missing")


@dataclasses.dataclass
class _Projects:
    def list_projects(self, parent):
        return [resourcemanager_v3.Project(name="projects/3", project_id="p-3")]

    def get_project(self, name):
        return resourcemanager_v3.Project(name="projects/3", project_id="p-3")


class _OrgPolicy:
    def get_effective_policy(self, name):
        rule = orgpolicy_v2.PolicySpec.PolicyRule(
            values=orgpolicy_v2.PolicySpec.PolicyRule.StringValues(
                allowed_values=["compute.googleapis.com"]
            )
        )
        return orgpolicy_v2.Policy(
            name=name, spec=orgpolicy_v2.PolicySpec(rules=[rule])
        )

    def get_policy(self, name):
        raise api_exceptions.NotFound("none")


class _ServiceUsage:
    def list_services(self, request):
        assert request["filter"] == "state:ENABLED"

        @dataclasses.dataclass
        class _Config:
            name: str

        @dataclasses.dataclass
        class _Service:
            config: _Config

        return [_Service(_Config("b.googleapis.com")), _Service(_Config("a"))]


def _grpc(**overrides):
    clients = {
        "folders": _Folders(),
        "projects": _Projects(),
        "orgpolicy": _OrgPolicy(),
        "serviceusage": _ServiceUsage(),
    }
    clients.update(overrides)
    return audit_live.LiveAuditApi(
        transport="grpc", clients=clients, session=_Session(), environ={}
    )


def test_grpc_returns_rest_shaped_json():
    cloud = _grpc()
    folders = cloud.list_folders("organizations/9")
    assert folders[0]["name"] == "folders/2"
    assert folders[0]["displayName"] == "b"
    assert cloud.get_folder("folders/404") is None
    assert cloud.list_projects("folders/2")[0]["projectId"] == "p-3"
    assert (cloud.get_project("p-3") or {})["name"] == "projects/3"
    policy = cloud.effective_policy("projects/p-3", "gcp.restrictServiceUsage")
    assert policy["spec"]["rules"][0]["values"]["allowedValues"] == [
        "compute.googleapis.com"
    ]
    assert cloud.own_policy("projects/p-3", "gcp.restrictServiceUsage") is None
    assert cloud.enabled_services("p-3") == ["a", "b.googleapis.com"]


@pytest.mark.parametrize(
    ("raised", "expected"),
    [
        (api_exceptions.PermissionDenied("no\nmore"), api.AccessDeniedError),
        (api_exceptions.Forbidden("no"), api.AccessDeniedError),
        (api_exceptions.InternalServerError("boom"), api.CloudError),
    ],
)
def test_grpc_errors_are_translated(raised, expected):
    cloud = _grpc(folders=_Folders(error=raised))
    with pytest.raises(expected) as caught:
        cloud.list_folders("organizations/9")
    assert type(caught.value) is expected
    assert "\n" not in str(caught.value)


def test_transport_resolution(monkeypatch):
    monkeypatch.setenv(live.TRANSPORT_ENV_VAR, "rest")
    assert audit_live.LiveAuditApi(session=_Session()).transport == "rest"
    with pytest.raises(ValueError, match="Invalid transport"):
        audit_live.LiveAuditApi(transport="http")


def test_credentials_error(monkeypatch):
    def fail(**_kwargs):
        raise auth_exceptions.DefaultCredentialsError("no adc")

    monkeypatch.setattr(audit_live.google.auth, "default", fail)
    cloud = audit_live.LiveAuditApi(transport="rest", environ={})
    with pytest.raises(api.CredentialsError, match="no adc"):
        _ = cloud.credentials


def test_credentials_take_quota_project(monkeypatch):
    class _Credentials:
        quota = None

        def with_quota_project(self, project):
            copy = _Credentials()
            copy.quota = project
            return copy

    monkeypatch.setattr(
        audit_live.google.auth,
        "default",
        lambda **_kwargs: (_Credentials(), None),
    )
    cloud = audit_live.LiveAuditApi(
        transport="rest", quota_project="billing-prj", environ={}
    )
    assert cloud.credentials.quota == "billing-prj"


def test_session_applies_ca_bundle_and_proxy(monkeypatch):
    monkeypatch.setattr(
        audit_live.google.auth,
        "default",
        lambda **_kwargs: (object(), None),
    )
    config = live.NetworkConfig(
        ca_bundle="/etc/ca.pem",
        proxies={"https": "http://proxy.example:3128"},
    )
    cloud = audit_live.LiveAuditApi(
        transport="rest", network_config=config, environ={}
    )
    session = cloud._session
    assert session.verify == "/etc/ca.pem"
    assert session.proxies["https"] == "http://proxy.example:3128"
    adapter = session.get_adapter("https://example.com")
    assert adapter.max_retries.total == 3


def test_socks_proxy_without_pysocks(monkeypatch):
    monkeypatch.setattr(audit_live.importlib_util, "find_spec", lambda _: None)
    config = live.NetworkConfig(proxies={"https": "socks5h://proxy:1080"})
    cloud = audit_live.LiveAuditApi(
        transport="rest", network_config=config, environ={}
    )
    with pytest.raises(api.CloudError, match="PySocks"):
        cloud._configure(requests.Session())


def test_pagination_truncation_records_warning(monkeypatch, caplog):
    monkeypatch.setattr(audit_live, "_MAX_PAGES", 2)
    folders_url = "https://cloudresourcemanager.googleapis.com/v3/folders"
    logs_url = "https://logging.googleapis.com/v2/entries:list"
    cloud, _ = _rest(
        {
            folders_url: [
                _Response(
                    200,
                    {"folders": [{"name": "folders/1"}], "nextPageToken": "p2"},
                ),
                _Response(
                    200,
                    {"folders": [{"name": "folders/2"}], "nextPageToken": "p3"},
                ),
            ],
            logs_url: [
                _Response(
                    200, {"entries": [{"id": "1"}], "nextPageToken": "l2"}
                ),
                _Response(
                    200, {"entries": [{"id": "2"}], "nextPageToken": "l3"}
                ),
            ],
        }
    )
    with caplog.at_level("WARNING"):
        folders = cloud.list_folders("organizations/9")
        entries = cloud.list_log_entries(["projects/p-123"], "f", limit=50)
    assert len(folders) == 2
    assert len(entries) == 2
    warnings = cloud.consume_warnings()
    assert len(warnings) == 2
    assert "2 pages" in warnings[0]
    assert "Log pagination stopped after 2 pages" in warnings[1]
    assert cloud.consume_warnings() == []
    assert "2 pages" in caplog.text


def test_runner_surfaces_pagination_warnings_as_warning_status(monkeypatch):
    monkeypatch.setattr(audit_live, "_MAX_PAGES", 1)
    url = (
        "https://us-assuredworkloads.googleapis.com/v1/"
        "organizations/9/locations/us/workloads"
    )
    cloud, _ = _rest(
        {
            url: [
                _Response(
                    200,
                    {
                        "workloads": [],
                        "nextPageToken": "more",
                    },
                )
            ]
        }
    )
    report = runner.run(
        cloud,
        context.Options(org_id="9", aw_locations=("us",), workers=1),
        ["assured-workloads"],
    )
    result = report.results[0]
    assert result.status is model.Status.WARNING
    assert len(result.warnings) == 1
    assert report.exit_code() == model.EXIT_CLEAN
    assert report.exit_code(strict=True) == model.EXIT_ERRORS


def test_live_thread_safety_sessions_clients_and_credentials(monkeypatch):
    auth_calls = []
    client_calls = []

    def fake_default(**_kwargs):
        auth_calls.append(threading.get_ident())
        return object(), None

    def fake_factory(**_kwargs):
        client_calls.append(threading.get_ident())
        return object()

    monkeypatch.setattr(audit_live.google.auth, "default", fake_default)
    cloud = audit_live.LiveAuditApi(
        transport="grpc",
        network_config=live.NetworkConfig(),
        environ={},
    )

    def worker(_index):
        return (
            id(cloud._session),
            id(cloud.credentials),
            id(cloud._client("folders", fake_factory)),
        )

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(worker, range(16)))

    assert len(auth_calls) == 1
    assert len(client_calls) == 1
    assert len({creds_id for _, creds_id, _ in results}) == 1
    assert len({client_id for _, _, client_id in results}) == 1
    assert len({sess_id for sess_id, _, _ in results}) > 1


def test_credentials_refresh_is_thread_safe(monkeypatch):
    class _ExpiringCredentials(auth_credentials.Credentials):
        def __init__(self):
            super().__init__()
            self.token = None
            self.refresh_calls = 0
            self.active_refreshes = 0
            self.max_concurrent_refreshes = 0

        @property
        def valid(self):
            return self.token is not None

        def refresh(self, request):
            self.active_refreshes += 1
            self.max_concurrent_refreshes = max(
                self.max_concurrent_refreshes, self.active_refreshes
            )
            time.sleep(0.02)
            self.refresh_calls += 1
            self.token = f"tok-{self.refresh_calls}"
            self.active_refreshes -= 1

    raw = _ExpiringCredentials()
    monkeypatch.setattr(
        audit_live.google.auth, "default", lambda **_kwargs: (raw, None)
    )
    cloud = audit_live.LiveAuditApi(transport="rest", environ={})
    creds = cloud.credentials
    assert isinstance(creds, auth_credentials.Credentials)

    barrier = threading.Barrier(8)

    def run_before_request(_index):
        headers: dict[str, str] = {}
        barrier.wait()
        creds.before_request(object(), "GET", "https://example.com", headers)
        return headers["authorization"]

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        auth_headers = list(pool.map(run_before_request, range(8)))

    assert raw.refresh_calls == 1
    assert raw.max_concurrent_refreshes == 1
    assert auth_headers == ["Bearer tok-1"] * 8

    # Expire again and verify 8 concurrent direct refresh() calls serialize.
    raw.token = None
    refresh_barrier = threading.Barrier(8)

    def run_refresh(_index):
        refresh_barrier.wait()
        creds.refresh(object())
        return creds.token

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        tokens = list(pool.map(run_refresh, range(8)))

    assert raw.refresh_calls == 2
    assert raw.max_concurrent_refreshes == 1
    assert tokens == ["tok-2"] * 8

    # Forced refresh (e.g., on HTTP 401) refreshes even while raw.valid is True.
    assert raw.valid
    creds.refresh(object())
    assert raw.refresh_calls == 3
    assert creds.token == "tok-3"

    # Concurrent forced refreshes seeing the same token coalesce to one refresh.
    forced_barrier = threading.Barrier(8)

    def run_forced_refresh(_index):
        forced_barrier.wait()
        creds.refresh(object())
        return creds.token

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        forced_tokens = list(pool.map(run_forced_refresh, range(8)))

    assert raw.refresh_calls == 4
    assert raw.max_concurrent_refreshes == 1
    assert forced_tokens == ["tok-4"] * 8


def test_effective_policy_not_found_parity():
    rest_url = (
        "https://orgpolicy.googleapis.com/v2/folders/1/policies/"
        "gcp.x:getEffectivePolicy"
    )
    rest_cloud, _ = _rest({rest_url: [_Response(404)]})
    assert rest_cloud.effective_policy("folders/1", "gcp.x") == {}

    class _MissingOrgPolicy:
        def get_effective_policy(self, name):
            raise api_exceptions.NotFound(f"missing {name}")

    grpc_cloud = _grpc(orgpolicy=_MissingOrgPolicy())
    assert grpc_cloud.effective_policy("folders/1", "gcp.x") == {}


def test_denied_from_body_handles_non_dict_error_and_null_consumer():
    url = "https://accesscontextmanager.googleapis.com/v1/accessPolicies"
    for body in (
        {"error": "access_denied"},
        {"error": None},
        {"error": {"details": ["bad-detail"]}},
    ):
        cloud, _ = _rest({url: [_Response(403, body)]})
        with pytest.raises(api.AccessDeniedError, match="HTTP 403"):
            cloud.list_access_policies("9")

    null_consumer = {
        "error": {
            "details": [
                "not-a-dict",
                {
                    "reason": "SERVICE_DISABLED",
                    "metadata": {"service": None, "consumer": None},
                },
            ]
        }
    }
    cloud, _ = _rest({url: [_Response(403, null_consumer)]})
    with pytest.raises(api.ApiDisabledError) as caught:
        cloud.list_access_policies("9")
    assert caught.value.service == "unknown"
    assert caught.value.project == "unknown"


def test_refresh_error_translates_to_credentials_error():
    cloud, session = _rest({})
    session.raise_error = auth_exceptions.RefreshError("token revoked")
    with pytest.raises(api.CredentialsError, match="token revoked"):
        cloud.list_folders("organizations/9")

    grpc_cloud = _grpc(
        folders=_Folders(error=auth_exceptions.RefreshError("adc expired"))
    )
    with pytest.raises(api.CredentialsError, match="adc expired"):
        grpc_cloud.list_folders("organizations/9")


def test_rest_404_raises_on_list_and_log_entries():
    folders_url = "https://cloudresourcemanager.googleapis.com/v3/folders"
    logs_url = "https://logging.googleapis.com/v2/entries:list"
    cloud, _ = _rest(
        {
            folders_url: [_Response(404, {"error": {"message": "missing"}})],
            logs_url: [_Response(404, {"error": {"message": "bad view"}})],
        }
    )
    with pytest.raises(api.CloudError, match="HTTP 404"):
        cloud.list_folders("organizations/9")
    with pytest.raises(api.CloudError, match="HTTP 404"):
        cloud.list_log_entries(["projects/p-123"], "f", limit=10)


def test_grpc_pagination_truncation_records_warning(monkeypatch):
    monkeypatch.setattr(audit_live, "_MAX_PAGES", 1)

    @dataclasses.dataclass
    class _Page:
        folders: list = dataclasses.field(default_factory=list)
        projects: list = dataclasses.field(default_factory=list)
        services: list = dataclasses.field(default_factory=list)
        next_page_token: str = ""

    class _PagedResult:
        def __init__(self, pages):
            self.pages = iter(pages)

    class _PagedFolders:
        def list_folders(self, parent):
            return _PagedResult(
                [
                    _Page(
                        folders=[
                            resourcemanager_v3.Folder(
                                name="folders/1", display_name="a"
                            )
                        ],
                        next_page_token="tok2",
                    ),
                    _Page(
                        folders=[
                            resourcemanager_v3.Folder(
                                name="folders/2", display_name="b"
                            )
                        ]
                    ),
                ]
            )

    class _PagedProjects:
        def list_projects(self, parent):
            return _PagedResult(
                [
                    _Page(
                        projects=[
                            resourcemanager_v3.Project(
                                name="projects/1", project_id="p-1"
                            )
                        ],
                        next_page_token="tok2",
                    )
                ]
            )

    @dataclasses.dataclass
    class _Cfg:
        name: str

    @dataclasses.dataclass
    class _Svc:
        config: _Cfg

    class _PagedServices:
        def list_services(self, request):
            return _PagedResult(
                [
                    _Page(
                        services=[_Svc(_Cfg("storage.googleapis.com"))],
                        next_page_token="tok2",
                    )
                ]
            )

    cloud = _grpc(
        folders=_PagedFolders(),
        projects=_PagedProjects(),
        serviceusage=_PagedServices(),
    )
    assert len(cloud.list_folders("organizations/9")) == 1
    assert len(cloud.list_projects("folders/1")) == 1
    assert cloud.enabled_services("p-1") == ["storage.googleapis.com"]
    warnings = cloud.consume_warnings()
    assert len(warnings) == 3
    assert all("1 pages" in w for w in warnings)


def test_enabled_services_filters_empty_and_missing_names():
    url = "https://serviceusage.googleapis.com/v1/projects/p-123/services"
    body = {
        "services": [
            {"config": {"name": "storage.googleapis.com"}},
            {"config": {"name": ""}},
            {"config": {}},
            {},
        ]
    }
    cloud, _ = _rest({url: [_Response(200, body)]})
    assert cloud.enabled_services("p-123") == ["storage.googleapis.com"]


def test_list_violations_sends_active_state_filter():
    workload = "organizations/9/locations/us/workloads/w1"
    url = f"https://us-assuredworkloads.googleapis.com/v1/{workload}/violations"
    cloud, session = _rest({url: [_Response(200, {"violations": []})]})
    cloud.list_violations(workload, 50)
    assert (
        session.requests[0][2]["filter"]
        == "state=UNRESOLVED OR state=EXCEPTION"
    )
