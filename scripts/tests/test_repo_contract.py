#!/usr/bin/env python3
"""Repository contract tests for legacy-cpu-inference (AGENTS.md, setups, benchmarks, privacy)."""

from __future__ import annotations

import json
import re
import subprocess
import tomllib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

KEBAB_SH_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*\.sh$")
KEBAB_PY_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*\.py$")
SETUP_SLUG_RE = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*\.md$")
BENCH_DIR_RE = re.compile(r"^\d{4}-\d{2}-\d{2}-[a-z0-9]+(?:-[a-z0-9]+)*$")

# Rule 13: private LAN / Tailscale IPv4 ranges and hardcoded home paths.
PRIVATE_IP_RE = re.compile(
    r"(?<![0-9.])("
    r"10(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3}|"
    r"172\.(?:1[6-9]|2\d|3[0-1])(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){2}|"
    r"192\.168(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){2}|"
    r"100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7])(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){2}"
    r")(?![0-9.])"
)
HOME_PATH_RE = re.compile(r"/home/([A-Za-z0-9._-]+)")
HTTP_IP_RE = re.compile(r"https?://(\d{1,3}(?:\.\d{1,3}){3})(?::\d+)?")

ALLOWED_DOC_IP_PREFIXES = ("127.0.0.", "192.0.2.", "198.51.100.", "203.0.113.")


def repo_files() -> list[Path]:
    """Return tracked and non-ignored untracked files under ROOT."""
    out = subprocess.check_output(
        [
            "git",
            "-C",
            str(ROOT),
            "ls-files",
            "--cached",
            "--others",
            "--exclude-standard",
        ],
        text=True,
    )
    return [ROOT / rel for rel in out.splitlines() if rel and (ROOT / rel).is_file()]


def top_level_scripts() -> list[Path]:
    scripts_dir = ROOT / "scripts"
    return sorted(
        p for p in scripts_dir.iterdir() if p.is_file() and p.suffix in {".sh", ".py"}
    )


class TestRepoContract(unittest.TestCase):
    def test_rule_1_all_code_lives_under_scripts_with_kebab_names(self) -> None:
        for path in repo_files():
            if path.suffix not in {".sh", ".py"}:
                continue
            rel = path.relative_to(ROOT)
            self.assertEqual(
                rel.parts[0],
                "scripts",
                f"executable code outside scripts/: {rel}",
            )

        for script in top_level_scripts():
            pattern = KEBAB_SH_RE if script.suffix == ".sh" else KEBAB_PY_RE
            self.assertRegex(
                script.name,
                pattern,
                f"top-level script must use kebab-case: {script.name}",
            )

    def test_rule_2_shebangs_and_strict_mode(self) -> None:
        for path in repo_files():
            if path.suffix not in {".sh", ".py"}:
                continue
            rel = path.relative_to(ROOT)
            lines = path.read_text(encoding="utf-8").splitlines()
            self.assertTrue(lines, f"empty script: {rel}")
            if path.suffix == ".sh":
                self.assertEqual(
                    lines[0],
                    "#!/usr/bin/env bash",
                    f"{rel}: expected #!/usr/bin/env bash shebang",
                )
                if len(rel.parts) < 2 or rel.parts[1] != "lib":
                    self.assertIn(
                        "set -euo pipefail",
                        lines[:20],
                        f"{rel}: missing 'set -euo pipefail' near top",
                    )
            else:
                self.assertEqual(
                    lines[0],
                    "#!/usr/bin/env python3",
                    f"{rel}: expected #!/usr/bin/env python3 shebang",
                )

    def test_rule_3_help_and_no_bare_help_subcommand(self) -> None:
        for script in top_level_scripts():
            runner = (
                ["bash", str(script)]
                if script.suffix == ".sh"
                else ["python3", str(script)]
            )
            with self.subTest(script=script.name):
                res_help = subprocess.run(
                    [*runner, "--help"],
                    capture_output=True,
                    text=True,
                    check=False,
                    timeout=15,
                )
                self.assertEqual(
                    res_help.returncode,
                    0,
                    f"{script.name} --help exited {res_help.returncode}: {res_help.stderr}",
                )
                self.assertTrue(
                    res_help.stdout.strip(),
                    f"{script.name} --help produced empty stdout",
                )

                res_bare = subprocess.run(
                    [*runner, "help"],
                    capture_output=True,
                    text=True,
                    check=False,
                    timeout=15,
                )
                self.assertEqual(
                    res_bare.returncode,
                    2,
                    f"{script.name} bare 'help' exited {res_bare.returncode}, expected 2",
                )

    def test_rule_14_readme_lists_all_top_level_scripts(self) -> None:
        readme = (ROOT / "README.md").read_text(encoding="utf-8")
        for script in top_level_scripts():
            self.assertIn(
                f"scripts/{script.name}",
                readme,
                f"README.md does not list scripts/{script.name} (AGENTS.md rule 14)",
            )

    def test_host_setups_are_named_structured_and_indexed(self) -> None:
        self.assertTrue(
            (ROOT / "llama" / "README.md").is_file(), "missing llama/README.md"
        )
        setups_dir = ROOT / "llama" / "setups"
        index_path = setups_dir / "README.md"
        self.assertTrue(index_path.is_file(), "missing llama/setups/README.md")
        index_text = index_path.read_text(encoding="utf-8")

        setup_files = sorted(
            p for p in setups_dir.glob("*.md") if p.name != "README.md"
        )
        self.assertTrue(
            setup_files, "expected at least one setup file in llama/setups/"
        )
        for setup in setup_files:
            with self.subTest(setup=setup.name):
                self.assertRegex(
                    setup.name,
                    SETUP_SLUG_RE,
                    f"setup filename must be lowercase kebab-case slug: {setup.name}",
                )
                self.assertIn(
                    setup.name,
                    index_text,
                    f"{setup.name} is not indexed in llama/setups/README.md",
                )
                body = setup.read_text(encoding="utf-8")
                self.assertRegex(
                    body,
                    r"(?m)^\|[-| :]+\|$",
                    f"{setup.name} should contain a markdown summary table",
                )

    def test_benchmarks_follow_protocol_layout_and_are_indexed(self) -> None:
        bench_dir = ROOT / "benchmarks"
        index_path = bench_dir / "README.md"
        self.assertTrue(index_path.is_file(), "missing benchmarks/README.md")
        index_text = index_path.read_text(encoding="utf-8")

        run_dirs = sorted(p for p in bench_dir.iterdir() if p.is_dir())
        self.assertTrue(run_dirs, "expected at least one benchmark directory")
        for run_dir in run_dirs:
            with self.subTest(benchmark=run_dir.name):
                self.assertRegex(
                    run_dir.name,
                    BENCH_DIR_RE,
                    f"benchmark folder must match YYYY-MM-DD-<slug>: {run_dir.name}",
                )
                self.assertIn(
                    run_dir.name,
                    index_text,
                    f"{run_dir.name} is not indexed in benchmarks/README.md",
                )
                readme = run_dir / "README.md"
                self.assertTrue(readme.is_file(), f"missing {run_dir.name}/README.md")
                body = readme.read_text(encoding="utf-8")
                self.assertIn(
                    "protocol",
                    body.lower(),
                    f"{run_dir.name}/README.md must state the fixed protocol",
                )
                self.assertIn(
                    "```",
                    body,
                    f"{run_dir.name}/README.md must record the exact command/code",
                )

    def test_json_and_toml_files_parse_cleanly(self) -> None:
        json_files = [p for p in repo_files() if p.suffix == ".json"]
        toml_files = [p for p in repo_files() if p.suffix == ".toml"]
        self.assertTrue(json_files, "expected benchmark JSON files")
        self.assertTrue(toml_files, "expected TOML config files")

        for path in json_files:
            with self.subTest(json=str(path.relative_to(ROOT))):
                parsed = json.loads(path.read_text(encoding="utf-8"))
                self.assertTrue(
                    parsed, f"empty JSON document: {path.relative_to(ROOT)}"
                )

        for path in toml_files:
            with self.subTest(toml=str(path.relative_to(ROOT))):
                tomllib.loads(path.read_text(encoding="utf-8"))

    def test_rule_13_no_personal_data_or_private_lan_addresses(self) -> None:
        violations: list[str] = []
        for path in repo_files():
            rel = path.relative_to(ROOT).as_posix()
            try:
                text = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue

            for lineno, line in enumerate(text.splitlines(), start=1):
                for m in PRIVATE_IP_RE.finditer(line):
                    violations.append(
                        f"{rel}:{lineno}: private/Tailscale IP literal '{m.group(1)}'"
                    )

                for m in HOME_PATH_RE.finditer(line):
                    user = m.group(1)
                    # Generic fixture user '/home/user' is permitted inside scripts/tests/.
                    if user == "user" and rel.startswith("scripts/tests/"):
                        continue
                    violations.append(
                        f"{rel}:{lineno}: hardcoded home path '/home/{user}'"
                    )

                for m in HTTP_IP_RE.finditer(line):
                    ip = m.group(1)
                    if ip.startswith(ALLOWED_DOC_IP_PREFIXES):
                        continue
                    violations.append(
                        f"{rel}:{lineno}: hardcoded HTTP IP endpoint '{m.group(0)}' "
                        "(use ${LLAMA_HOST}:${LLAMA_PORT})"
                    )

        self.assertEqual(
            violations,
            [],
            "Rule 13 personal-data / homelab hygiene violations:\n"
            + "\n".join(violations),
        )


if __name__ == "__main__":
    unittest.main()
