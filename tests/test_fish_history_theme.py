#!/usr/bin/env python3
"""End4-pC Material You fzf history theme: palette mapping and safe writes."""

import importlib.util
import json
import os
import re
import shutil
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODULE_PATH = ROOT / "scripts" / "colors" / "fzf-theme.py"
FISH_FILE = ROOT / "dots" / ".config" / "fish" / "conf.d" / "fzf-history.fish"
FISH = shutil.which("fish")

PALETTE = {
    "surface": "#1b1b1f",
    "on_surface": "#e3e1e5",
    "primary": "#c9c2ff",
    "on_primary": "#1b1b1f",
    "primary_container": "#31303e",
    "on_primary_container": "#c9c2ff",
    "outline_variant": "#77737e",
    "on_surface_variant": "#c7c4cf",
    "surface_container_low": "#26252d",
    "secondary": "#b4b4c0",
}


def load_module():
    spec = importlib.util.spec_from_file_location("end4pc_fzf_theme", MODULE_PATH)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class FzfThemeGeneratorTests(unittest.TestCase):
    def setUp(self):
        self.module = load_module()

    def test_build_options_maps_material_tokens_to_fzf_roles(self):
        options = self.module.build_options(PALETTE)
        for expected in (
            "bg:#1b1b1f",
            "fg:#e3e1e5",
            "bg+:#31303e",
            "fg+:#c9c2ff",
            "hl:#c9c2ff",
            "border:#77737e",
            "preview-bg:#26252d",
            "--border", "rounded",
            "--height", "55%",
            "--layout", "reverse",
            "--padding", "1,2",
        ):
            with self.subTest(expected=expected):
                self.assertIn(expected, options)

    def test_build_options_does_not_disable_fzf_builtin_preview(self):
        self.assertNotIn("--preview", self.module.build_options(PALETTE))

    def test_main_writes_one_line_of_options(self):
        with tempfile.TemporaryDirectory(prefix="opencode-fzf-theme-") as tmp:
            palette = Path(tmp) / "colors.json"
            output = Path(tmp) / "fzf-theme.opts"
            palette.write_text(json.dumps(PALETTE), encoding="utf-8")
            self.assertEqual(self.module.main([str(output), str(palette)]), 0)
            lines = output.read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(lines), 1)
            self.assertIn("bg:#1b1b1f", lines[0])
            self.assertIn("--border", lines[0])

    def test_main_preserves_previous_options_on_unparsable_palette(self):
        with tempfile.TemporaryDirectory(prefix="opencode-fzf-theme-") as tmp:
            palette = Path(tmp) / "colors.json"
            output = Path(tmp) / "fzf-theme.opts"
            sentinel = "--color=keep:me\n"
            output.write_text(sentinel, encoding="utf-8")
            palette.write_text(textwrap.dedent("""\
                { not json
            """), encoding="utf-8")
            self.assertEqual(self.module.main([str(output), str(palette)]), 0)
            self.assertEqual(output.read_text(encoding="utf-8"), sentinel)


def function_body(text: str, name: str) -> str:
    start = text.index(f"{name}()")
    end = text.index("\n}\n", start)
    return text[start:end]


class InstallerWiringTests(unittest.TestCase):
    def test_fzf_is_a_managed_pacman_package(self):
        text = (ROOT / "install-system.sh").read_text(encoding="utf-8")
        start = text.index("local pkgs=(")
        packages = text[start:text.index(")", start)]
        self.assertRegex(packages, re.compile(r"^\s+fzf\s*$", re.M),
                         "fzf is not in the managed package list")

    def test_fish_deploy_generates_and_checks_the_theme(self):
        text = (ROOT / "install.sh").read_text(encoding="utf-8")
        body = function_body(text, "install_fish_config")
        self.assertIn("fzf-theme.py", body)
        for expected in ("fzf-history.fish", "fzf-theme.opts"):
            with self.subTest(check=expected):
                self.assertIn(expected, text)

    def test_readme_documents_the_history_block(self):
        text = (ROOT / "README.md").read_text(encoding="utf-8")
        for expected in ("Ctrl+R", "fzf", "Material You"):
            with self.subTest(expected=expected):
                self.assertIn(expected, text)


@unittest.skipUnless(FISH and shutil.which("fzf"), "fish and fzf are required")
class FishIntegrationTests(unittest.TestCase):
    def test_conf_d_file_wires_fzf_widgets_without_overriding_preview(self):
        self.assertTrue(FISH_FILE.is_file(), f"missing {FISH_FILE}")
        text = FISH_FILE.read_text(encoding="utf-8")
        for expected in (
            "fzf --fish | source",
            "command -q fzf",
            'test "$__end4pc_fzf_palette" -nt',
            "set -gx FZF_CTRL_R_OPTS",
            "set -gx FZF_CTRL_T_OPTS",
            "set -gx FZF_ALT_C_OPTS",
            "function __end4pc_fzf_refresh",
            "function __end4pc_fzf_history",
            "function __end4pc_fzf_file",
            "function __end4pc_fzf_cd",
            "bind \\cr __end4pc_fzf_history",
            "bind \\ct __end4pc_fzf_file",
            "bind \\ec __end4pc_fzf_cd",
            "bind -M insert \\cr __end4pc_fzf_history",
            "bind -M insert \\ct __end4pc_fzf_file",
            "bind -M insert \\ec __end4pc_fzf_cd",
        ):
            with self.subTest(expected=expected):
                self.assertIn(expected, text)
        self.assertNotIn("--preview", text)

    def test_fish_defines_wrappers_and_binds_them(self):
        script = textwrap.dedent(f"""\
            source {FISH_FILE}
            functions -q __end4pc_fzf_refresh; or exit 11
            functions -q __end4pc_fzf_history; or exit 12
            functions -q fzf-history-widget; or exit 13
            bind -M default \\cr | string match -q '*__end4pc_fzf_history*'; or exit 14
            bind -M insert \\cr | string match -q '*__end4pc_fzf_history*'; or exit 15
            bind -M default \\ct | string match -q '*__end4pc_fzf_file*'; or exit 16
            bind -M default \\ec | string match -q '*__end4pc_fzf_cd*'; or exit 17
            echo OK
        """)
        with tempfile.TemporaryDirectory(prefix="opencode-fzf-fish-") as tmp:
            env = os.environ.copy()
            env["XDG_CONFIG_HOME"] = tmp
            result = subprocess.run(
                [FISH, "-i", "-c", script],
                capture_output=True, text=True, env=env,
            )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK", result.stdout)

    def test_fresh_interactive_fish_binds_our_wrapper_after_vendor_config(self):
        # A fresh shell sources /usr/share/fish/vendor_conf.d/fzf.fish AFTER
        # user conf.d, which would otherwise rebind Ctrl+R to fzf.fish's own
        # widget and lose the Material You colours.
        with tempfile.TemporaryDirectory(prefix="opencode-fzf-fish-") as tmp:
            confd = Path(tmp) / "fish" / "conf.d"
            confd.mkdir(parents=True)
            (confd / FISH_FILE.name).symlink_to(FISH_FILE)
            env = os.environ.copy()
            env["XDG_CONFIG_HOME"] = tmp
            result = subprocess.run(
                [FISH, "-i", "-c", "functions _fzf_search_history"],
                capture_output=True, text=True, env=env,
            )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("__end4pc_fzf_history", result.stdout)

    def test_without_fzf_native_history_binding_stays(self):
        script = f"bind -M default \\cr\nsource {FISH_FILE}\nbind -M default \\cr"
        with tempfile.TemporaryDirectory(prefix="opencode-fzf-fish-") as tmp:
            empty_bin = Path(tmp) / "bin"
            empty_bin.mkdir()
            env = os.environ.copy()
            env["PATH"] = str(empty_bin)
            env["XDG_CONFIG_HOME"] = tmp
            result = subprocess.run(
                [FISH, "-i", "-c", script],
                capture_output=True, text=True, env=env,
            )
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = [line for line in result.stdout.splitlines() if "bind" in line]
        self.assertEqual(len(lines), 2, result.stdout)
        self.assertEqual(lines[0], lines[1])


if __name__ == "__main__":
    unittest.main()
