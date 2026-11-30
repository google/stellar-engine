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

"""Checks that CNAP Cloud Armor WAF rules keep stable explicit priorities."""

import pathlib
import unittest

import yaml

_REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
_CNAP_DIR = _REPO_ROOT / "blueprints/fedramp-high/cnap"

_EXPECTED_PRIORITIES = {
    "java": 1000,
    "lfi": 1001,
    "methodenforcement": 1002,
    "nodejs": 1003,
    "php": 1004,
    "protocolattack": 1005,
    "rce": 1006,
    "rfi": 1007,
    "scannerdetection": 1008,
    "sessionfixation": 1009,
    "xss": 1010,
    "sqli": 1011,
}


class TestCnapCloudArmorPriorities(unittest.TestCase):
    def setUp(self):
        self.cloud_armor_tf = (_CNAP_DIR / "cloud_armor.tf").read_text(
            encoding="utf-8"
        )
        raw_yaml = (_CNAP_DIR / "data/cloudarmor.yaml").read_text(
            encoding="utf-8"
        )
        self.rules = yaml.safe_load(raw_yaml)["basic_rules"]

    def test_cloud_armor_reads_explicit_rule_priority(self):
        self.assertIn(
            "priority        = each.value.priority", self.cloud_armor_tf
        )
        self.assertNotIn(
            "index(keys(local.waf.basic_rules)", self.cloud_armor_tf
        )

    def test_waf_rules_preserve_existing_priorities_and_append_sqli(self):
        actual_priorities = {
            name: cfg["priority"] for name, cfg in self.rules.items()
        }
        self.assertEqual(actual_priorities, _EXPECTED_PRIORITIES)
        self.assertEqual(self.rules["xss"]["priority"], 1010)
        self.assertEqual(self.rules["sqli"]["priority"], 1011)
        self.assertEqual(self.rules["sqli"]["expression"], "sqli-v33-stable")


if __name__ == "__main__":
    unittest.main()
