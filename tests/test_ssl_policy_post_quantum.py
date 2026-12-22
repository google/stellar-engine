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

"""Guards the post-quantum key exchange setting on SSL policies.

An SSL policy set to DEFERRED disallows the hybrid X25519MLKEM768 key
exchange on the load balancer frontend until October 2027. Stellar Engine
sets the literal value ENABLED on every SSL policy it creates so an opt-out,
including one hidden behind a variable or expression, cannot land unnoticed.
"""

import json
import pathlib
import re
import unittest

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_SCAN_ROOTS = ("blueprints", "fast", "modules")
# Stellar-owned code must set the literal value. modules/ is synced from Cloud
# Foundation Fabric and defines no SSL policy resource; see
# test_modules_define_no_ssl_policy_resources.
_MUST_SET_ROOTS = ("blueprints", "fast")
_HCL_PATTERNS = ("*.tf", "*.tf.tpl")
_JSON_PATTERNS = ("*.tf.json",)
_SCRIPT_PATTERNS = ("*.sh", "*.yaml", "*.yml")
_SKIP_DIRS = {".terraform", ".git", ".venv", "venv", "node_modules"}
_SSL_POLICY_TYPES = (
    "google_compute_ssl_policy",
    "google_compute_region_ssl_policy",
)
_PQ_ATTR = "post_quantum_key_exchange"
_REQUIRED_VALUE = "ENABLED"
# Block labels may be quoted strings or bare identifiers, and blocks may be
# indented (for example inside template directives in .tf.tpl files).
_RESOURCE_RE = re.compile(
    r'^[ \t]*resource\s+"?(?P<type>[\w-]+)"?\s+"?(?P<label>[\w-]+)"?\s*\{',
    re.MULTILINE,
)
_PQ_ASSIGN_RE = re.compile(
    r"^\s*post_quantum_key_exchange\s*=(?P<value>.*)$", re.MULTILINE
)
_DEFERRED_RE = re.compile(
    r'post_quantum_key_exchange\s*=\s*"DEFERRED"', re.IGNORECASE
)
# gcloud compute ssl-policies create/update --post-quantum-key-exchange, as a
# shell argument (= or space, optional line continuation) or a YAML list item.
_GCLOUD_DEFERRED_RE = re.compile(
    r"--post-quantum-key-exchange[\s=,'\"\\-]*DEFERRED\b", re.IGNORECASE
)
_HEREDOC_RE = re.compile(r"<<-?(?P<tag>[A-Za-z_][\w-]*)[ \t]*\n")
_SPECIAL_RE = re.compile(r'["#/<]')


def _string_end(text, i):
    """Returns the index just past the HCL string literal opening at i."""
    i += 1
    while i < len(text):
        if text[i] == "\\":
            i += 2
        elif text[i] == '"':
            return i + 1
        elif text[i] == "\n":
            return i
        elif text.startswith(("$${", "%%{"), i):
            i += 3
        elif text.startswith(("${", "%{"), i):
            i = _template_end(text, i + 2)
        else:
            i += 1
    return i


def _template_end(text, i):
    """Returns the index just past a ${ } or %{ } sequence entered at i."""
    depth = 1
    while i < len(text) and depth:
        if text[i] == '"':
            i = _string_end(text, i)
            continue
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
        i += 1
    return i


def _heredoc_end(text, match):
    """Returns the index just past the heredoc whose opener is match."""
    closer = re.compile(
        r"^[ \t]*" + re.escape(match.group("tag")) + r"[ \t]*$", re.MULTILINE
    ).search(text, match.end())
    return closer.end() if closer else len(text)


def _strip_comments(text):
    """Removes HCL line and block comments outside strings and heredocs."""
    out = []
    i = 0
    while i < len(text):
        special = _SPECIAL_RE.search(text, i)
        if not special:
            out.append(text[i:])
            break
        out.append(text[i : special.start()])
        i = special.start()
        heredoc = _HEREDOC_RE.match(text, i)
        if text[i] == '"':
            end = _string_end(text, i)
            out.append(text[i:end])
        elif heredoc:
            end = _heredoc_end(text, heredoc)
            out.append(text[i:end])
        elif text[i] == "#" or text.startswith("//", i):
            end = text.find("\n", i)
            end = len(text) if end < 0 else end
        elif text.startswith("/*", i):
            end = text.find("*/", i + 2)
            end = len(text) if end < 0 else end + 2
            out.append("\n" * text.count("\n", i, end) or " ")
        else:
            end = i + 1
            out.append(text[i])
        i = end
    return "".join(out)


def _block_end(text, i):
    """Returns the index just past the brace block opening at text[i]."""
    depth = 0
    while i < len(text):
        heredoc = _HEREDOC_RE.match(text, i)
        if text[i] == '"':
            i = _string_end(text, i)
            continue
        if heredoc:
            i = _heredoc_end(text, heredoc)
            continue
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return len(text)


def _files(root_name, patterns):
    """Yields files under a root that match any pattern, sorted."""
    base = _REPO_ROOT / root_name
    for pattern in patterns:
        for path in sorted(base.rglob(pattern)):
            if not path.is_file():
                continue
            if _SKIP_DIRS.intersection(path.relative_to(base).parts):
                continue
            yield path


def _ssl_policies(text):
    """Returns (type, label, body) for every SSL policy resource block."""
    text = _strip_comments(text)
    policies = []
    for match in _RESOURCE_RE.finditer(text):
        if match.group("type") in _SSL_POLICY_TYPES:
            body = text[match.start() : _block_end(text, match.end() - 1)]
            policies.append((match.group("type"), match.group("label"), body))
    return policies


def _deferred_settings(text):
    """Returns the DEFERRED assignments in Terraform source text."""
    return _DEFERRED_RE.findall(_strip_comments(text))


def _policies_not_enabled(text):
    """Returns type.label of SSL policies without the literal ENABLED."""
    offenders = []
    for resource_type, label, body in _ssl_policies(text):
        values = [
            m.group("value").strip() for m in _PQ_ASSIGN_RE.finditer(body)
        ]
        if values != [f'"{_REQUIRED_VALUE}"']:
            offenders.append(f"{resource_type}.{label}")
    return offenders


def _as_list(value):
    """Wraps a Terraform JSON object in a list; lists pass through."""
    return value if isinstance(value, list) else [value]


def _json_ssl_policies(data):
    """Returns (type, label, body) for SSL policies in Terraform JSON."""
    policies = []
    if not isinstance(data, dict):
        return policies
    for resources in _as_list(data.get("resource", [])):
        if not isinstance(resources, dict):
            continue
        for resource_type, labels in resources.items():
            if resource_type not in _SSL_POLICY_TYPES:
                continue
            for by_label in _as_list(labels):
                for label, bodies in by_label.items():
                    for body in _as_list(bodies):
                        policies.append((resource_type, label, body))
    return policies


def _json_deferred_settings(data):
    """Returns DEFERRED values set for the PQ attribute anywhere in JSON."""
    found = []
    if isinstance(data, dict):
        for key, value in data.items():
            if (
                key == _PQ_ATTR
                and isinstance(value, str)
                and value.upper() == "DEFERRED"
            ):
                found.append(value)
            found += _json_deferred_settings(value)
    elif isinstance(data, list):
        for item in data:
            found += _json_deferred_settings(item)
    return found


def _json_policies_not_enabled(data):
    """Returns type.label of JSON SSL policies without the literal ENABLED."""
    return [
        f"{resource_type}.{label}"
        for resource_type, label, body in _json_ssl_policies(data)
        if not isinstance(body, dict) or body.get(_PQ_ATTR) != _REQUIRED_VALUE
    ]


def _gcloud_deferred_flags(text):
    """Returns gcloud --post-quantum-key-exchange DEFERRED arguments."""
    return _GCLOUD_DEFERRED_RE.findall(text)


def _read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def _rel(path):
    return str(path.relative_to(_REPO_ROOT))


class TestSslPolicyPostQuantum(unittest.TestCase):
    """Verify SSL policies never opt out of post-quantum key exchange."""

    def test_no_terraform_file_defers_post_quantum_key_exchange(self):
        offenders = []
        for root_name in _SCAN_ROOTS:
            for path in _files(root_name, _HCL_PATTERNS):
                if _deferred_settings(path.read_text(encoding="utf-8")):
                    offenders.append(_rel(path))
            for path in _files(root_name, _JSON_PATTERNS):
                if _json_deferred_settings(_read_json(path)):
                    offenders.append(_rel(path))
        self.assertEqual(
            offenders,
            [],
            "post_quantum_key_exchange = DEFERRED disables X25519MLKEM768 "
            "on the load balancer frontend; use ENABLED.",
        )

    def test_no_script_defers_post_quantum_key_exchange(self):
        patterns = _SCRIPT_PATTERNS + _HCL_PATTERNS + _JSON_PATTERNS
        offenders = []
        for root_name in _SCAN_ROOTS:
            for path in _files(root_name, patterns):
                if _gcloud_deferred_flags(path.read_text(encoding="utf-8")):
                    offenders.append(_rel(path))
        self.assertEqual(
            offenders,
            [],
            "--post-quantum-key-exchange=DEFERRED disables X25519MLKEM768 "
            "on the load balancer frontend; use ENABLED.",
        )

    def test_stellar_ssl_policies_enable_post_quantum_key_exchange(self):
        found = 0
        offenders = []
        for root_name in _MUST_SET_ROOTS:
            for path in _files(root_name, _HCL_PATTERNS):
                text = path.read_text(encoding="utf-8")
                found += len(_ssl_policies(text))
                offenders += [
                    f"{_rel(path)}: {name}"
                    for name in _policies_not_enabled(text)
                ]
            for path in _files(root_name, _JSON_PATTERNS):
                data = _read_json(path)
                found += len(_json_ssl_policies(data))
                offenders += [
                    f"{_rel(path)}: {name}"
                    for name in _json_policies_not_enabled(data)
                ]
        # The gitlab blueprint defines one; a zero count means the scan broke.
        self.assertGreater(found, 0)
        self.assertEqual(
            offenders,
            [],
            'Set post_quantum_key_exchange = "ENABLED" as a literal on every '
            "SSL policy; variables and expressions can resolve to DEFERRED.",
        )

    def test_modules_define_no_ssl_policy_resources(self):
        # Load balancer modules accept an SSL policy link only. If a Fabric
        # sync adds an SSL policy resource, decide whether it must state the
        # setting and record the decision in docs/upstream-sync.md.
        offenders = []
        for path in _files("modules", _HCL_PATTERNS):
            text = path.read_text(encoding="utf-8")
            offenders += [
                f"{_rel(path)}: {resource_type}.{label}"
                for resource_type, label, _ in _ssl_policies(text)
            ]
        for path in _files("modules", _JSON_PATTERNS):
            offenders += [
                f"{_rel(path)}: {resource_type}.{label}"
                for resource_type, label, _ in _json_ssl_policies(
                    _read_json(path)
                )
            ]
        self.assertEqual(offenders, [])


def _policy(value_line, resource_type="google_compute_ssl_policy"):
    return f'resource "{resource_type}" "p" {{\n  name = "p"\n{value_line}}}\n'


class TestSslPolicyGuard(unittest.TestCase):
    """Verify the guard catches each known way to avoid the literal."""

    def test_detects_deferred_and_missing(self):
        deferred = _policy('  post_quantum_key_exchange = "DEFERRED"\n')
        missing = _policy(
            '  profile = "RESTRICTED"\n', "google_compute_region_ssl_policy"
        )
        commented = _policy(
            '  # post_quantum_key_exchange = "DEFERRED"\n'
            '  # post_quantum_key_exchange = "ENABLED"\n'
            '  /* post_quantum_key_exchange = "ENABLED" */\n'
        )
        enabled = deferred.replace("DEFERRED", "ENABLED")
        self.assertEqual(len(_deferred_settings(deferred)), 1)
        self.assertEqual(_deferred_settings(enabled), [])
        self.assertEqual(_deferred_settings(commented), [])
        self.assertEqual(
            _policies_not_enabled(deferred), ["google_compute_ssl_policy.p"]
        )
        self.assertEqual(
            _policies_not_enabled(missing),
            ["google_compute_region_ssl_policy.p"],
        )
        self.assertEqual(
            _policies_not_enabled(commented), ["google_compute_ssl_policy.p"]
        )
        self.assertEqual(_policies_not_enabled(enabled), [])
        self.assertEqual(
            _policies_not_enabled(
                enabled.replace('"ENABLED"', '"ENABLED" # keep')
            ),
            [],
        )

    def test_rejects_non_literal_values(self):
        values = (
            "var.pq_mode",
            "local.pq_mode",
            'var.legacy ? "DEFERRED" : "ENABLED"',
            '(\n    var.legacy ? "DEFERRED" : "ENABLED"\n  )',
            'upper("deferred")',
            "null",
            "each.value.pq_mode",
            '"enabled"',
            '"${var.pq_mode}"',
            '"ENABLED"\n  post_quantum_key_exchange = "DEFERRED"',
        )
        for value in values:
            with self.subTest(value=value):
                text = _policy(f"  post_quantum_key_exchange = {value}\n")
                self.assertEqual(
                    _policies_not_enabled(text),
                    ["google_compute_ssl_policy.p"],
                )

    def test_finds_indented_and_unquoted_resources(self):
        indented = (
            "%{ if create_policy ~}\n"
            '  resource "google_compute_region_ssl_policy" "t" {\n'
            '    name = "t"\n'
            "  }\n"
            "%{ endif ~}\n"
        )
        unquoted = "resource google_compute_ssl_policy u {\n  name = 1\n}\n"
        self.assertEqual(
            _policies_not_enabled(indented),
            ["google_compute_region_ssl_policy.t"],
        )
        self.assertEqual(
            _policies_not_enabled(unquoted), ["google_compute_ssl_policy.u"]
        )

    def test_block_comment_markers_inside_strings(self):
        text = (
            'locals {\n  bucket = "gs://b/*"\n}\n'
            + _policy('  description = "}{ ${local.x} \\" #"\n')
            + 'locals {\n  path = "*/x"\n}\n'
        )
        self.assertEqual(
            _policies_not_enabled(text), ["google_compute_ssl_policy.p"]
        )
        self.assertEqual(
            _policies_not_enabled(
                text.replace(
                    '#"\n', '#"\n  post_quantum_key_exchange = "ENABLED"\n'
                )
            ),
            [],
        )

    def test_heredoc_does_not_end_the_block(self):
        text = _policy(
            "  description = <<-EOT\n    }\n    /* not a comment\n  EOT\n"
            '  post_quantum_key_exchange = "ENABLED"\n'
        )
        self.assertEqual(_policies_not_enabled(text), [])

    def test_json_resources(self):
        def doc(body):
            return {
                "resource": {
                    "google_compute_ssl_policy": {"j": dict(body, name="j")}
                }
            }

        enabled = doc({_PQ_ATTR: "ENABLED"})
        self.assertEqual(_json_policies_not_enabled(enabled), [])
        self.assertEqual(_json_deferred_settings(enabled), [])
        for body in (
            {},
            {_PQ_ATTR: "DEFERRED"},
            {_PQ_ATTR: "${var.pq_mode}"},
            {_PQ_ATTR: None},
        ):
            with self.subTest(body=body):
                self.assertEqual(
                    _json_policies_not_enabled(doc(body)),
                    ["google_compute_ssl_policy.j"],
                )
        listed = {
            "resource": [{"google_compute_region_ssl_policy": [{"k": [{}]}]}]
        }
        self.assertEqual(
            _json_policies_not_enabled(listed),
            ["google_compute_region_ssl_policy.k"],
        )
        self.assertEqual(
            _json_deferred_settings(
                {
                    "variable": {"v": {"default": 1}},
                    "x": [{_PQ_ATTR: "deferred"}],
                }
            ),
            ["deferred"],
        )

    def test_gcloud_flag(self):
        caught = (
            "gcloud compute ssl-policies create p "
            "--post-quantum-key-exchange=DEFERRED\n",
            "gcloud compute ssl-policies update p \\\n"
            "  --post-quantum-key-exchange \\\n  deferred\n",
            "args:\n  - --post-quantum-key-exchange\n  - DEFERRED\n",
            "args: ['--post-quantum-key-exchange', 'DEFERRED']\n",
            '--post-quantum-key-exchange="DEFERRED"\n',
        )
        for text in caught:
            with self.subTest(text=text):
                self.assertEqual(len(_gcloud_deferred_flags(text)), 1)
        self.assertEqual(
            _gcloud_deferred_flags("--post-quantum-key-exchange=ENABLED\n"), []
        )


if __name__ == "__main__":
    unittest.main()
