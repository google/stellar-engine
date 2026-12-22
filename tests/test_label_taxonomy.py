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

import json
import os
import pathlib
import re
import stat
import subprocess
import tempfile
import unittest

import release_please
import yaml

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]

_CURATED_LABELS = frozenset(
    {
        "Bug",
        "Dependencies - Docker",
        "Dependencies - GitHub Actions",
        "Dependencies - JavaScript",
        "Dependencies - Python",
        "Documentation",
        "Duplicate",
        "Enhancement",
        "Framework - FedRAMP High",
        "Framework - FedRAMP Moderate",
        "Framework - IL4",
        "Framework - IL5",
        "Gemini - Enterprise",
        "Gemini - Government",
        "Good First Issue",
        "Help Wanted",
        "Level of Effort - High",
        "Level of Effort - Low",
        "Level of Effort - Medium",
        "Priority - High",
        "Priority - Low",
        "Priority - Medium",
        "Project Management",
        "Question",
        "Release - Pending",
        "Release - Tagged",
        "Scope - Blueprint",
        "Scope - Fast",
        "Scope - Module",
        "Security",
        "Won't Fix",
    }
)


class TestLabelTaxonomy(unittest.TestCase):
    def test_labeler_uses_only_curated_labels(self):
        labeler_path = _REPO_ROOT / ".github/labeler.yml"
        config = yaml.safe_load(labeler_path.read_text(encoding="utf-8"))
        self.assertIsInstance(config, dict)
        self.assertTrue(set(config.keys()).issubset(_CURATED_LABELS))
        self.assertNotIn("Project Management", config)
        self.assertNotEqual(
            config.get("Gemini - Enterprise"),
            config.get("Gemini - Government"),
        )
        g4g_globs = [
            rule["changed-files"][0]["any-glob-to-any-file"]
            for rule in config.get("Gemini - Government", [])
            if "changed-files" in rule
        ]
        self.assertNotIn("blueprints/gemini-enterprise/**", g4g_globs[0])

    def test_issue_templates_use_only_curated_labels(self):
        template_dir = _REPO_ROOT / ".github/ISSUE_TEMPLATE"
        frontmatter_re = re.compile(r"^---\n(.*?)\n---", re.DOTALL)
        for template_path in sorted(template_dir.glob("*.md")):
            with self.subTest(template=template_path.name):
                match = frontmatter_re.match(
                    template_path.read_text(encoding="utf-8")
                )
                self.assertIsNotNone(match)
                frontmatter = yaml.safe_load(match.group(1))
                raw_labels = frontmatter.get("labels", [])
                labels = (
                    [s.strip() for s in raw_labels.split(",") if s.strip()]
                    if isinstance(raw_labels, str)
                    else list(raw_labels)
                )
                self.assertTrue(labels)
                self.assertTrue(set(labels).issubset(_CURATED_LABELS))

    def test_release_please_config_uses_curated_release_labels(self):
        config_path = _REPO_ROOT / ".github/release-please-config.json"
        config = json.loads(config_path.read_text(encoding="utf-8"))
        self.assertEqual(config.get("label"), "Release - Pending")
        self.assertEqual(config.get("release-label"), "Release - Tagged")
        self.assertEqual(
            config.get("pull-request-footer"),
            "---\nBeep Boop. This PR was generated with "
            "[Release Please](https://github.com/googleapis/release-please). "
            "See [documentation]"
            "(https://github.com/googleapis/release-please#release-please).",
        )

    def test_release_docs_and_workflow_omit_warning_symbol(self):
        for rel_path in ("RELEASES.md", "CHANGELOG.md"):
            content = (_REPO_ROOT / rel_path).read_text(encoding="utf-8")
            self.assertNotIn("\u26a0", content)

        gemini_md = (_REPO_ROOT / "GEMINI.md").read_text(encoding="utf-8")
        self.assertIn("`release-please-branches-main`", gemini_md)
        self.assertNotIn("`release-please--branches--main`", gemini_md)

        self.assertTrue(
            set(release_please.RELEASE_PR_LABELS).issubset(_CURATED_LABELS)
        )

        workflow_path = _REPO_ROOT / ".github/workflows/release.yml"
        workflow = yaml.safe_load(workflow_path.read_text(encoding="utf-8"))
        steps = workflow["jobs"]["release-please"]["steps"]
        run_commands = [step["run"] for step in steps if "run" in step]
        for cmd in run_commands:
            self.assertNotIn("${{", cmd)
        self.assertIn("python3 tools/release_please.py prepare", run_commands)
        self.assertIn("python3 tools/release_please.py label-pr", run_commands)

    def test_dependabot_uses_only_curated_labels(self):
        dependabot_path = _REPO_ROOT / ".github/dependabot.yml"
        config = yaml.safe_load(dependabot_path.read_text(encoding="utf-8"))
        for update in config.get("updates", []):
            with self.subTest(ecosystem=update.get("package-ecosystem")):
                labels = update.get("labels", [])
                self.assertTrue(labels)
                self.assertTrue(set(labels).issubset(_CURATED_LABELS))

    def test_labeler_covers_dependencies_and_security(self):
        labeler_path = _REPO_ROOT / ".github/labeler.yml"
        config = yaml.safe_load(labeler_path.read_text(encoding="utf-8"))
        for expected in (
            "Dependencies - Docker",
            "Dependencies - GitHub Actions",
            "Dependencies - JavaScript",
            "Dependencies - Python",
            "Security",
        ):
            self.assertIn(expected, config)

    def test_workflows_do_not_use_pull_request_target(self):
        wf_dir = _REPO_ROOT / ".github/workflows"
        workflow_paths = sorted([*wf_dir.glob("*.yml"), *wf_dir.glob("*.yaml")])
        self.assertTrue(workflow_paths)
        for workflow_path in workflow_paths:
            with self.subTest(workflow=workflow_path.name):
                workflow = yaml.safe_load(
                    workflow_path.read_text(encoding="utf-8")
                )
                triggers = workflow.get("on") or workflow.get(True)
                self.assertNotIn("pull_request_target", triggers)

    def test_workflow_run_workflows_enforce_isolation_and_sha_pinning(self):
        wf_dir = _REPO_ROOT / ".github/workflows"
        workflow_paths = sorted([*wf_dir.glob("*.yml"), *wf_dir.glob("*.yaml")])
        forbidden_actions = {
            "actions/checkout",
            "actions/download-artifact",
            "actions/cache",
        }
        sha_pinned_re = re.compile(r"[^@]+@[0-9a-f]{40}")
        found_workflow_run = False
        for workflow_path in workflow_paths:
            workflow = yaml.safe_load(workflow_path.read_text(encoding="utf-8"))
            triggers = workflow.get("on") or workflow.get(True)
            if "workflow_run" not in triggers:
                continue
            found_workflow_run = True
            with self.subTest(workflow=workflow_path.name):
                self.assertEqual(workflow.get("permissions"), {})
                for job in (workflow.get("jobs") or {}).values():
                    concurrency = job.get("concurrency")
                    self.assertIsInstance(concurrency, dict)
                    self.assertIs(concurrency.get("cancel-in-progress"), False)
                    for step in job.get("steps", []):
                        uses = step.get("uses")
                        if uses:
                            action_name = uses.split("@", 1)[0].lower()
                            self.assertNotIn(action_name, forbidden_actions)
                            if not uses.startswith("./"):
                                self.assertRegex(uses, sha_pinned_re)
                        if "run" in step:
                            self.assertNotIn("${{", step["run"])
        self.assertTrue(found_workflow_run)

    def test_labeler_workflow_triage_logic_and_env_safety(self):
        semantic_path = _REPO_ROOT / ".github/workflows/semantic-pr.yml"
        semantic_wf = yaml.safe_load(semantic_path.read_text(encoding="utf-8"))
        semantic_triggers = semantic_wf.get("on") or semantic_wf.get(True)
        self.assertEqual(semantic_wf.get("name"), "Pull Request")
        self.assertIn("pull_request", semantic_triggers)
        for event_type in (
            "opened",
            "edited",
            "synchronize",
            "reopened",
            "ready_for_review",
        ):
            self.assertIn(
                event_type, semantic_triggers["pull_request"]["types"]
            )

        workflow_path = _REPO_ROOT / ".github/workflows/labeler.yml"
        raw = workflow_path.read_text(encoding="utf-8")
        workflow = yaml.safe_load(raw)
        triggers = workflow.get("on") or workflow.get(True)
        self.assertNotIn("pull_request_target", triggers)
        self.assertIn("workflow_run", triggers)
        self.assertEqual(
            triggers["workflow_run"]["workflows"], ["Pull Request"]
        )
        self.assertEqual(triggers["workflow_run"]["types"], ["completed"])
        self.assertIn("issues", triggers)
        self.assertIn("opened", triggers["issues"]["types"])
        self.assertIn("edited", triggers["issues"]["types"])
        self.assertIn("schedule", triggers)
        self.assertIn("workflow_dispatch", triggers)
        self.assertEqual(workflow.get("permissions"), {})

        label_job = workflow["jobs"]["label"]
        self.assertEqual(
            label_job.get("permissions"),
            {
                "contents": "read",
                "issues": "write",
                "pull-requests": "write",
            },
        )
        self.assertIn(
            "github.event.workflow_run.path == "
            "'.github/workflows/semantic-pr.yml'",
            label_job.get("if", ""),
        )
        self.assertIn(
            "github.event.workflow_run.event == 'pull_request'",
            label_job.get("if", ""),
        )
        self.assertIn(
            "github.event_name == 'schedule' &&",
            label_job.get("if", ""),
        )
        self.assertIn(
            "github.repository == 'google/stellar-engine'",
            label_job.get("if", ""),
        )
        self.assertIn(
            "github.event_name == 'workflow_dispatch'",
            label_job.get("if", ""),
        )
        self.assertIs(
            (label_job.get("concurrency") or {}).get("cancel-in-progress"),
            False,
        )

        steps = label_job["steps"]
        steps_by_name = {step["name"]: step for step in steps}
        resolve_script = steps_by_name["Resolve Pull Request"]["run"]
        labeler_step = steps_by_name["Apply PR Labels"]
        run_script = steps_by_name["Infer Curated Triage Labels"]["run"]

        self.assertEqual(
            labeler_step["with"]["pr-number"],
            "${{ steps.resolve-pr.outputs.pr_number }}",
        )
        for step in steps:
            if "run" in step:
                self.assertNotIn("${{", step["run"])
                self.assertNotIn("python", step["run"])

        inferred_literals = set(
            re.findall(
                r'(?:inferred\+=\(|add_if\s+\S+\s+\'[^\']+\'\s+)"([^"$]+)"',
                run_script,
            )
        )
        self.assertTrue(inferred_literals)
        self.assertTrue(inferred_literals.issubset(_CURATED_LABELS))

        def run_resolve(env_overrides, gh_stdout="[]"):
            with tempfile.TemporaryDirectory() as tmp:
                tmp_path = pathlib.Path(tmp)
                gh_output = tmp_path / "github_output.txt"
                gh_output.write_text("", encoding="utf-8")
                fake_gh = tmp_path / "gh"
                fake_gh.write_text(
                    f"#!/bin/sh\nprintf '%s\\n' '{gh_stdout}'\n",
                    encoding="utf-8",
                )
                fake_gh.chmod(fake_gh.stat().st_mode | stat.S_IXUSR)
                path_env = os.environ.get("PATH", "")
                env = {
                    **os.environ,
                    "PATH": f"{tmp}:{path_env}",
                    "GITHUB_OUTPUT": str(gh_output),
                    "GITHUB_REPOSITORY": "google/stellar-engine",
                    **env_overrides,
                }
                subprocess.run(
                    ["bash", "-e", "-o", "pipefail", "-c", resolve_script],
                    env=env,
                    capture_output=True,
                    check=True,
                    text=True,
                )
                return gh_output.read_text(encoding="utf-8").strip()

        self.assertEqual(
            run_resolve({"DIRECT_PR_NUMBER": "794"}),
            "pr_number=794",
        )
        self.assertEqual(
            run_resolve(
                {
                    "DIRECT_PR_NUMBER": "",
                    "HEAD_OWNER": "external-contributor",
                    "HEAD_BRANCH": "fix/sample",
                    "HEAD_SHA": "abc123",
                },
                gh_stdout=(
                    '[{"number":790,"head":{"user":{"login":'
                    '"external-contributor"},"ref":"fix/sample",'
                    '"sha":"old"}},'
                    '{"number":793,"head":{"user":{"login":'
                    '"external-contributor"},"ref":"fix/sample",'
                    '"sha":"abc123"}}]'
                ),
            ),
            "pr_number=793",
        )
        self.assertEqual(
            run_resolve(
                {
                    "DIRECT_PR_NUMBER": "",
                    "HEAD_OWNER": "External-Contributor",
                    "HEAD_BRANCH": "fix/sample",
                    "HEAD_SHA": "abc123",
                },
                gh_stdout=(
                    '[{"number":793,"head":{"user":{"login":'
                    '"external-contributor"},"ref":"fix/sample",'
                    '"sha":"abc123"}}]'
                ),
            ),
            "pr_number=793",
        )
        self.assertEqual(
            run_resolve(
                {
                    "DIRECT_PR_NUMBER": "",
                    "HEAD_OWNER": "external-contributor",
                    "HEAD_BRANCH": "fix/sample",
                    "HEAD_SHA": "older",
                },
                gh_stdout=(
                    '[{"number":790,"head":{"user":{"login":'
                    '"external-contributor"},"ref":"fix/sample",'
                    '"sha":"newer"}}]'
                ),
            ),
            "pr_number=790",
        )
        self.assertEqual(
            run_resolve(
                {
                    "DIRECT_PR_NUMBER": "",
                    "HEAD_OWNER": "external-contributor",
                    "HEAD_BRANCH": "fix/sample",
                    "HEAD_SHA": "abc123",
                },
                gh_stdout=(
                    '[{"number":999,"head":{"user":{"login":"other-user"},'
                    '"ref":"other-branch","sha":"abc123"}}]'
                ),
            ),
            "",
        )
        self.assertEqual(
            run_resolve(
                {
                    "DIRECT_PR_NUMBER": "",
                    "HEAD_OWNER": "external-contributor",
                    "HEAD_BRANCH": "fix/sample",
                    "HEAD_SHA": "abc123",
                },
                gh_stdout='{"message":"API error"}',
            ),
            "",
        )
        self.assertEqual(
            run_resolve(
                {"EVENT_NAME": "schedule"},
                gh_stdout=(
                    '[{"number":821,"labels":[]},'
                    '{"number":816,"labels":[{"name":"Scope - Blueprint"}]},'
                    '{"number":824,"labels":[{"name":"Priority - Low"},'
                    '{"name":"Level of Effort - Low"}]},'
                    '{"number":821,"labels":[]}]'
                ),
            ),
            "pr_number<<__PR_NUMBERS_EOF__\n816\n821\n__PR_NUMBERS_EOF__",
        )
        self.assertEqual(
            run_resolve(
                {"EVENT_NAME": "workflow_dispatch"},
                gh_stdout="[]",
            ),
            "",
        )

        def run_triage(env_overrides):
            env = {
                **os.environ,
                "DRY_RUN": "1",
                "EXISTING_LABELS_OVERRIDE": "",
                **env_overrides,
            }
            out = subprocess.run(
                ["bash", "-e", "-o", "pipefail", "-c", run_script],
                env=env,
                capture_output=True,
                check=True,
                text=True,
            ).stdout
            return {line.strip() for line in out.splitlines() if line.strip()}

        pr_template = (
            _REPO_ROOT / ".github/pull_request_template.md"
        ).read_text(encoding="utf-8")
        dep_body = pr_template.replace(
            "*   **NIST 800-53r5 Controls:** (If this PR helps satisfy or "
            "modifies control implementations, list them here)",
            "*   **NIST 800-53r5 Controls:** SI-2",
        )
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "workflow_run",
                    "PR_NUMBER": "392",
                    "PR_TITLE": (
                        "build(deps): bump pyasn1 to 0.6.5 for four HIGH "
                        "advisories"
                    ),
                    "PR_BODY": dep_body,
                    "PR_ADDITIONS": "6",
                    "PR_DELETIONS": "6",
                    "PR_CHANGED_FILES": "2",
                    "EXISTING_LABELS_OVERRIDE": (
                        "Scope - Fast\nDependencies - Python"
                    ),
                }
            ),
            {"Security", "Level of Effort - Low", "Priority - High"},
        )

        feat_body = pr_template.replace(
            "- [ ] New feature", "- [x] New feature"
        ).replace("*   [ ] DoD IL5", "*   [x] DoD IL5")
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "workflow_run",
                    "PR_NUMBER": "386",
                    "PR_TITLE": "feat(cli): guided deploy",
                    "PR_BODY": feat_body,
                    "PR_ADDITIONS": "900",
                    "PR_DELETIONS": "50",
                    "PR_CHANGED_FILES": "12",
                    "EXISTING_LABELS_OVERRIDE": "Scope - Fast",
                }
            ),
            {
                "Enhancement",
                "Framework - IL5",
                "Level of Effort - High",
                "Priority - Medium",
            },
        )

        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "workflow_run",
                    "PR_NUMBER": "410",
                    "PR_TITLE": "ci(deps): bump actions/checkout to 7.0.1",
                    "PR_BODY": pr_template,
                    "PR_HEAD_REF": "dependabot/github_actions/actions-checkout",
                    "PR_CHANGED_FILE_PATHS_OVERRIDE": (
                        ".github/workflows/ci.yml"
                    ),
                    "PR_ADDITIONS": "4",
                    "PR_DELETIONS": "4",
                    "PR_CHANGED_FILES": "1",
                    "EXISTING_LABELS_OVERRIDE": "",
                }
            ),
            {
                "Dependencies - GitHub Actions",
                "Level of Effort - Low",
                "Priority - Low",
            },
        )

        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "workflow_run",
                    "PR_NUMBER": "411",
                    "PR_TITLE": "chore(repo): update configs",
                    "PR_BODY": pr_template,
                    "PR_HEAD_REF": "feat/il5-cmek-hardening",
                    "PR_ADDITIONS": "10",
                    "PR_DELETIONS": "2",
                    "PR_CHANGED_FILES": "1",
                    "EXISTING_LABELS_OVERRIDE": "",
                }
            ),
            {
                "Framework - IL5",
                "Level of Effort - Low",
                "Priority - Low",
                "Security",
            },
        )

        bug_template = (
            _REPO_ROOT / ".github/ISSUE_TEMPLATE/bug_report.md"
        ).read_text(encoding="utf-8")
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "100",
                    "ISSUE_TITLE": "[Bug] unexpected error",
                    "ISSUE_BODY": bug_template,
                    "EXISTING_LABELS_OVERRIDE": "Bug",
                }
            ),
            {"Level of Effort - Low", "Priority - Medium"},
        )
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "100",
                    "ISSUE_TITLE": "[Bug] unexpected error",
                    "ISSUE_BODY": bug_template,
                    "EXISTING_LABELS_OVERRIDE": (
                        "Bug\nLevel of Effort - Medium\nPriority - High"
                    ),
                }
            ),
            set(),
        )

        populated_bug = bug_template.replace(
            "*   [ ] FedRAMP High", "*   [x] FedRAMP High"
        ).replace(
            "*   [ ] Stage 3 (Security and Audit)",
            "*   [x] Stage 3 (Security and Audit)",
        )
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "101",
                    "ISSUE_TITLE": (
                        "[Bug] blueprints/fedramp-high: KMS grant error"
                    ),
                    "ISSUE_BODY": populated_bug,
                    "EXISTING_LABELS_OVERRIDE": "Bug",
                }
            ),
            {
                "Framework - FedRAMP High",
                "Level of Effort - Low",
                "Priority - High",
                "Scope - Blueprint",
                "Scope - Fast",
                "Security",
            },
        )

        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "387",
                    "ISSUE_TITLE": (
                        "Feature Request: Support regulated multi-tenancy"
                    ),
                    "ISSUE_BODY": (
                        "Extend fast/stages-aw/0-bootstrap for Gemini for "
                        "Government."
                    ),
                    "EXISTING_LABELS_OVERRIDE": "",
                }
            ),
            {
                "Enhancement",
                "Gemini - Government",
                "Level of Effort - Medium",
                "Priority - Medium",
                "Scope - Fast",
            },
        )
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "387",
                    "ISSUE_TITLE": (
                        "Feature Request: Support regulated multi-tenancy"
                    ),
                    "ISSUE_BODY": "",
                    "EXISTING_LABELS_OVERRIDE": "Duplicate",
                }
            ),
            {"Enhancement"},
        )
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "587",
                    "ISSUE_TITLE": (
                        "feat(cli): support REST transport and proxy CA bundles"
                    ),
                    "ISSUE_BODY": (
                        "Operators running the `stellar` CLI behind proxies."
                    ),
                    "EXISTING_LABELS_OVERRIDE": "",
                }
            ),
            {
                "Enhancement",
                "Level of Effort - Medium",
                "Priority - Medium",
                "Scope - Fast",
            },
        )
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "586",
                    "ISSUE_TITLE": (
                        "bug(2-networking-b-il5-ngfw): remove unused profile"
                    ),
                    "ISSUE_BODY": "Stage 2b NGFW bootstrap fix.",
                    "EXISTING_LABELS_OVERRIDE": "",
                }
            ),
            {
                "Bug",
                "Framework - IL5",
                "Level of Effort - Low",
                "Priority - Medium",
                "Scope - Fast",
            },
        )
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "588",
                    "ISSUE_TITLE": (
                        "feat(docs,fast): add guardrail packs and ATO guides"
                    ),
                    "ISSUE_BODY": "Add 4-tenant-factory documentation.",
                    "EXISTING_LABELS_OVERRIDE": "",
                }
            ),
            {
                "Documentation",
                "Enhancement",
                "Level of Effort - Medium",
                "Priority - Medium",
                "Scope - Fast",
            },
        )
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "589",
                    "ISSUE_TITLE": (
                        "feat(blueprints): add HA VPN on modules/net-vpn-ha"
                    ),
                    "ISSUE_BODY": "Targets IL5.",
                    "EXISTING_LABELS_OVERRIDE": "",
                }
            ),
            {
                "Enhancement",
                "Framework - IL5",
                "Level of Effort - High",
                "Priority - Medium",
                "Scope - Blueprint",
                "Scope - Module",
            },
        )
        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "600",
                    "ISSUE_TITLE": (
                        "docs(4-tenant-factory): clarify tenant schema"
                    ),
                    "ISSUE_BODY": "Update README examples.",
                    "EXISTING_LABELS_OVERRIDE": "",
                }
            ),
            {
                "Documentation",
                "Level of Effort - Low",
                "Priority - Low",
                "Scope - Fast",
            },
        )

        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "workflow_run",
                    "PR_NUMBER": "412",
                    "PR_TITLE": "chore(repo): octal and injection test",
                    "PR_BODY": pr_template,
                    "PR_ADDITIONS": "a[$(echo pwn)]",
                    "PR_DELETIONS": "bad",
                    "PR_CHANGED_FILES": "08",
                    "EXISTING_LABELS_OVERRIDE": "",
                }
            ),
            {"Level of Effort - Medium", "Priority - Low"},
        )

        self.assertEqual(
            run_triage(
                {
                    "EVENT_NAME": "issues",
                    "ISSUE_NUMBER": "100/../pulls/1",
                    "ISSUE_TITLE": "[Bug] ignored",
                    "ISSUE_BODY": "",
                }
            ),
            set(),
        )

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = pathlib.Path(tmp)
            calls_log = tmp_path / "calls.log"
            post_body = tmp_path / "post.json"
            fake_gh = tmp_path / "gh"
            fake_gh.write_text(
                "#!/bin/sh\n"
                f'printf "%s\\n" "$*" >> "{calls_log}"\n'
                'case "$*" in\n'
                '  *"--method POST"*) '
                f'cat > "{post_body}" ;;\n'
                '  *"/pulls/412/files"*) '
                'printf "%s\\n" ".github/workflows/ci.yml" ;;\n'
                '  *"/pulls/412"*) '
                'printf "%s\\n" \'{"title":"fix(cli): api crash",'
                '"body":"","additions":5,"deletions":2,'
                '"changed_files":1,"head":{"ref":"deps/ci-fix"}}\' ;;\n'
                '  *"/issues/412/labels"*) '
                "exit 0 ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            fake_gh.chmod(fake_gh.stat().st_mode | stat.S_IXUSR)
            path_env = os.environ.get("PATH", "")
            env = {
                **os.environ,
                "PATH": f"{tmp}:{path_env}",
                "GITHUB_REPOSITORY": "google/stellar-engine",
                "EVENT_NAME": "workflow_run",
                "PR_NUMBER": "412",
                "DRY_RUN": "0",
                "PR_TITLE": "feat(modules): ignored",
                "PR_BODY": "ignored",
                "PR_CHANGED_FILE_PATHS_OVERRIDE": "",
                "EXISTING_LABELS_OVERRIDE": "Priority - High",
            }
            subprocess.run(
                ["bash", "-e", "-o", "pipefail", "-c", run_script],
                env=env,
                capture_output=True,
                check=True,
                text=True,
            )
            calls = calls_log.read_text(encoding="utf-8").splitlines()
            self.assertIn("api repos/google/stellar-engine/pulls/412", calls)
            self.assertTrue(
                any("pulls/412/files?per_page=100" in call for call in calls)
            )
            self.assertTrue(
                any("issues/412/labels?per_page=100" in call for call in calls)
            )
            self.assertEqual(
                json.loads(post_body.read_text(encoding="utf-8")),
                {
                    "labels": [
                        "Bug",
                        "Dependencies - GitHub Actions",
                        "Level of Effort - Low",
                        "Priority - Medium",
                        "Scope - Fast",
                    ]
                },
            )

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = pathlib.Path(tmp)
            posts_dir = tmp_path / "posts"
            posts_dir.mkdir()
            fake_gh = tmp_path / "gh"
            fake_gh.write_text(
                "#!/bin/sh\n"
                'case "$*" in\n'
                '  *"--method POST"*"issues/816/labels"*) '
                f'cat > "{posts_dir}/816.json" ;;\n'
                '  *"--method POST"*"issues/767/labels"*) '
                f'cat > "{posts_dir}/767.json" ;;\n'
                '  *"--method POST"*"issues/797/labels"*) '
                f'cat > "{posts_dir}/797.json" ;;\n'
                '  *"/pulls/816"*) '
                'printf "%s\\n" \'{"title":"fix(blueprints): address IL5 '
                'security issues","body":"","additions":23,"deletions":16,'
                '"changed_files":4,'
                '"head":{"ref":"fix/373-blueprints-il5-fedramp-high"}}\' ;;\n'
                '  *"/issues/816/labels"*) '
                'printf "%s\\n" "Scope - Blueprint" ;;\n'
                '  *"/issues?state=open&per_page=100"*) '
                'printf "%s\\n" \'[{"number":816,"pull_request":{},'
                '"title":"ignored","body":"","labels":[]},'
                '{"number":767,"title":"[Bug] 2-networking-b-il5-ngfw: '
                'bind ILB VIPs","body":"",'
                '"labels":[{"name":"Bug"},{"name":"Scope - Fast"}]},'
                '{"number":797,"title":"[Feature Request] Protected B '
                'every blueprint is FedRAMP High or IL5 only",'
                '"body":"","labels":[{"name":"Enhancement"},'
                '{"name":"Priority - Medium"},'
                '{"name":"Level of Effort - High"}]},'
                '{"number":387,"title":"Feature Request: duplicate",'
                '"body":"","labels":[{"name":"Duplicate"}]}]\' ;;\n'
                "esac\n",
                encoding="utf-8",
            )
            fake_gh.chmod(fake_gh.stat().st_mode | stat.S_IXUSR)
            path_env = os.environ.get("PATH", "")
            env = {
                **os.environ,
                "PATH": f"{tmp}:{path_env}",
                "GITHUB_REPOSITORY": "google/stellar-engine",
                "EVENT_NAME": "schedule",
                "PR_NUMBER": "816",
                "DRY_RUN": "0",
            }
            subprocess.run(
                ["bash", "-e", "-o", "pipefail", "-c", run_script],
                env=env,
                capture_output=True,
                check=True,
                text=True,
            )
            self.assertEqual(
                json.loads((posts_dir / "816.json").read_text("utf-8")),
                {
                    "labels": [
                        "Bug",
                        "Framework - FedRAMP High",
                        "Framework - IL5",
                        "Level of Effort - Low",
                        "Priority - Medium",
                    ]
                },
            )
            self.assertEqual(
                json.loads((posts_dir / "767.json").read_text("utf-8")),
                {
                    "labels": [
                        "Framework - IL5",
                        "Level of Effort - Low",
                        "Priority - Medium",
                    ]
                },
            )
            self.assertFalse((posts_dir / "797.json").exists())


if __name__ == "__main__":
    unittest.main()
