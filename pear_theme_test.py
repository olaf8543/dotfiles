#!/usr/bin/env python3
"""Tests for home/.local/bin/omarchy-pear-theme.

Run from the repo root:

    ./pear_theme_test.py

Like dots_test.sh, this never touches the real home directory: every path the
generator reads or writes is redirected into a temporary tree, and the two
functions that signal or launch pear-desktop are never called.
"""

import copy
import importlib.machinery
import importlib.util
import json
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path

GENERATOR = Path(__file__).parent / "home/.local/bin/omarchy-pear-theme"

# A caelestia scheme carries far more roles than the stylesheet reads. These
# are only the ones ROLES names, which is what the loader requires.
SCHEME_COLOURS = {
    "background": "111c18",
    "onBackground": "C1C497",
    "surfaceContainerLowest": "090f0d",
    "surfaceContainerLow": "0c1512",
    "surfaceContainer": "192821",
    "surfaceContainerHigh": "1e2f25",
    "surfaceContainerHighest": "23372B",
    "onSurface": "C1C497",
    "surfaceVariant": "32473B",
    "onSurfaceVariant": "81B8A8",
    "outline": "53685B",
    "outlineVariant": "2f3e36",
    "primary": "509475",
    "onPrimary": "F7E8B2",
    "primaryContainer": "32473B",
    "onPrimaryContainer": "F7E8B2",
}

MINIMAL_COLORS_TOML = """\
background = "#111c18"
foreground = "#C1C497"
accent = "#509475"
"""


def load_generator():
    """Import the generator despite its filename having no .py extension."""
    loader = importlib.machinery.SourceFileLoader("pear_theme", str(GENERATOR))
    spec = importlib.util.spec_from_loader("pear_theme", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


class GeneratorTestCase(unittest.TestCase):
    """Redirects every path in the module at a fresh temporary tree."""

    def setUp(self):
        self.pt = load_generator()
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.addCleanup(self.tmp.cleanup)

        self.theme_dir = root / "state/omarchy/current/theme"
        self.scheme_path = root / "state/caelestia/scheme.json"
        self.app_dir = root / "config/YouTube Music"
        self.state_dir = root / "state/omarchy-pear-theme"
        self.theme_dir.mkdir(parents=True)
        self.scheme_path.parent.mkdir(parents=True)

        self.pt.THEME_DIR = self.theme_dir
        self.pt.SCHEME_PATH = self.scheme_path
        self.pt.APP_DIR = self.app_dir
        self.pt.CONFIG_PATH = self.app_dir / "config.json"
        self.pt.STATE_DIR = self.state_dir
        self.pt.VARIANT_PATH = self.state_dir / "variant"
        self.pt.RESTART_MARKER = self.state_dir / "always-restart"
        self.pt.BASE_CSS_PATH = self.app_dir / "omarchy-pear-base.css"

    def write_scheme(self, colours=None, **top_level):
        payload = {"colours": SCHEME_COLOURS if colours is None else colours}
        payload.update(top_level)
        self.scheme_path.write_text(json.dumps(payload))

    def write_colors_toml(self, text=MINIMAL_COLORS_TOML):
        (self.theme_dir / "colors.toml").write_text(text)


class TestPaletteLoading(GeneratorTestCase):
    def test_scheme_is_preferred_and_hex_prefixed(self):
        self.write_scheme()
        self.write_colors_toml()
        palette, source = self.pt.load_palette()
        self.assertEqual(source, str(self.scheme_path))
        self.assertEqual(palette["background"], "#111c18")
        self.assertEqual(set(palette), set(self.pt.ROLES))

    def test_scheme_hex_prefix_is_not_doubled(self):
        self.write_scheme({**SCHEME_COLOURS, "primary": "#509475"})
        palette, _ = self.pt.load_palette()
        self.assertEqual(palette["primary"], "#509475")

    def test_missing_scheme_falls_back(self):
        self.write_colors_toml()
        self.assertIsNone(self.pt.load_caelestia_scheme())
        _, source = self.pt.load_palette()
        self.assertEqual(source, str(self.theme_dir / "colors.toml"))

    def test_malformed_scheme_falls_back(self):
        self.scheme_path.write_text("{not json")
        self.write_colors_toml()
        self.assertIsNone(self.pt.load_caelestia_scheme())
        _, source = self.pt.load_palette()
        self.assertEqual(source, str(self.theme_dir / "colors.toml"))

    def test_scheme_without_colours_key_falls_back(self):
        self.scheme_path.write_text(json.dumps({"name": "osaka-jade"}))
        self.assertIsNone(self.pt.load_caelestia_scheme())

    def test_scheme_missing_one_role_falls_back(self):
        short = dict(SCHEME_COLOURS)
        del short["outlineVariant"]
        self.write_scheme(short)
        self.assertIsNone(self.pt.load_caelestia_scheme())

    def test_fallback_needs_only_three_colours(self):
        self.write_colors_toml()
        palette, _ = self.pt.load_palette()
        self.assertEqual(set(palette), set(self.pt.ROLES))
        # Every optional colour collapses onto one of the three required ones.
        self.assertEqual(palette["surfaceContainerLow"], "#111c18")
        self.assertEqual(palette["primaryContainer"], "#509475")

    def test_no_colour_source_raises_palette_unavailable(self):
        with self.assertRaises(self.pt.PaletteUnavailable) as caught:
            self.pt.load_palette()
        self.assertIn("colors.toml", str(caught.exception))

    def test_colors_toml_missing_a_required_key_names_it(self):
        self.write_colors_toml('background = "#111c18"\n')
        with self.assertRaises(self.pt.PaletteUnavailable) as caught:
            self.pt.load_palette()
        self.assertIn("foreground", str(caught.exception))

    def test_invalid_toml_raises_palette_unavailable(self):
        self.write_colors_toml("background = \n")
        with self.assertRaises(self.pt.PaletteUnavailable):
            self.pt.load_palette()


class TestRendering(GeneratorTestCase):
    def setUp(self):
        super().setUp()
        self.write_scheme()
        self.palette, self.source = self.pt.load_palette()

    def sheets_for(self, variant):
        return self.pt.render_base(
            self.palette, self.source
        ) + self.pt.render_variant(variant)

    def test_every_variable_read_is_also_defined(self):
        """A var() with no definition and no fallback renders nothing at all.

        The two stylesheets are always injected as a pair, so the pair is what
        has to be closed, not either sheet alone.
        """
        for variant in self.pt.VARIANTS:
            with self.subTest(variant=variant):
                css = self.sheets_for(variant)
                defined = set(re.findall(r"^\s*(--[a-z0-9-]+):", css, re.M))
                read = set(re.findall(r"var\((--[a-z0-9-]+)\)", css))
                # YouTube Music and the in-app-menu plugin define these; a
                # read of one of theirs must carry a fallback instead.
                self.assertEqual(
                    read - defined,
                    set(),
                    "read without a definition or a fallback",
                )

    def test_palette_reaches_the_base_sheet(self):
        css = self.pt.render_base(self.palette, self.source)
        self.assertIn("--cae-primary: #509475;", css)
        self.assertIn(self.source, css)

    def test_variant_tokens_outrank_the_base_defaults(self):
        """pear injects the pair in either order, so specificity has to win.

        Base defines the --pear-* fallbacks on `:root`. Every variant block
        must therefore be more specific than that, not merely later.
        """
        for variant in self.pt.VARIANTS:
            with self.subTest(variant=variant):
                self.assertIn(":root:root {", self.pt.render_variant(variant))
                self.assertNotRegex(
                    self.pt.render_variant(variant), r"(?m)^:root \{"
                )

    def test_structure_rules_outrank_the_base_sheet(self):
        """Same hazard, for the rules rather than the tokens.

        Anything the structure fragment sets that the base sheet also sets has
        to be prefixed. These three selectors are the ones that collide.
        """
        collide = ("tp-yt-app-drawer#guide", "#mini-guide-background")
        for variant in self.pt.VARIANTS:
            with self.subTest(variant=variant):
                css = self.pt.render_variant(variant)
                for selector in collide:
                    for line in css.splitlines():
                        if line.strip().startswith(selector):
                            self.fail(
                                f"{variant}: {selector} is unprefixed, so the "
                                "base sheet can win on injection order"
                            )

    def test_panel_looks_paint_the_page_slab(self):
        for variant in ("dribbblish", "comfy"):
            with self.subTest(variant=variant):
                css = self.pt.render_variant(variant)
                self.assertIn("#content::before", css)
                # The backdrop is a negative z-index child, so it paints above
                # its parent's background. #content has to stay transparent or
                # the slab is invisible.
                self.assertIn("isolation: isolate", css)
                self.assertRegex(
                    css, r"#content,\n:root ytmusic-browse-response"
                )

    def test_modern_welds_the_player_bar(self):
        css = self.pt.render_variant("modern")
        self.assertNotIn("#content::before", css)
        self.assertIn("border-top: 1px solid", css)
        self.assertIn("--pear-gap: 0px;", css)

    def test_render_is_deterministic(self):
        for variant in self.pt.VARIANTS:
            with self.subTest(variant=variant):
                self.assertEqual(
                    self.pt.render_variant(variant),
                    self.pt.render_variant(variant),
                )

    def test_braces_balance(self):
        for variant in self.pt.VARIANTS:
            with self.subTest(variant=variant):
                css = self.sheets_for(variant)
                self.assertEqual(css.count("{"), css.count("}"))

    def test_write_stylesheets_emits_every_look(self):
        self.pt.write_stylesheets(self.palette, self.source)
        self.assertTrue(self.pt.BASE_CSS_PATH.exists())
        for variant in self.pt.VARIANTS:
            self.assertTrue(self.pt.variant_css_path(variant).exists())
        # pear-desktop keeps cookies in this directory and creates it 0700.
        self.assertEqual(self.app_dir.stat().st_mode & 0o777, 0o700)


class TestVariantState(GeneratorTestCase):
    def test_default_when_no_state_file(self):
        self.assertEqual(self.pt.read_variant(), self.pt.DEFAULT_VARIANT)

    def test_unknown_or_empty_state_falls_back(self):
        self.state_dir.mkdir(parents=True)
        for content in ("", "   \n", "sleek\n", "DRIBBBLISH\n"):
            with self.subTest(content=repr(content)):
                self.pt.VARIANT_PATH.write_text(content)
                self.assertEqual(
                    self.pt.read_variant(), self.pt.DEFAULT_VARIANT
                )

    def test_round_trip(self):
        self.pt.write_variant("comfy")
        self.assertEqual(self.pt.read_variant(), "comfy")

    def test_none_keeps_the_current_look(self):
        self.pt.write_variant("modern")
        self.assertEqual(self.pt.resolve_variant(None), "modern")

    def test_next_cycles_and_wraps(self):
        self.pt.write_variant(self.pt.VARIANTS[-1])
        self.assertEqual(
            self.pt.resolve_variant("next"), self.pt.VARIANTS[0]
        )
        self.pt.write_variant(self.pt.VARIANTS[0])
        self.assertEqual(
            self.pt.resolve_variant("next"), self.pt.VARIANTS[1]
        )

    def test_unknown_request_is_rejected(self):
        with self.assertRaises(ValueError):
            self.pt.resolve_variant("sleek")

    def test_registered_variant_reads_config_not_state(self):
        self.pt.write_variant("comfy")
        self.assertIsNone(self.pt.registered_variant())
        self.app_dir.mkdir(parents=True)
        self.pt.CONFIG_PATH.write_text(
            json.dumps(
                {
                    "options": {
                        "themes": [str(self.pt.variant_css_path("modern"))]
                    }
                }
            )
        )
        self.assertEqual(self.pt.registered_variant(), "modern")

    def test_registered_variant_survives_junk(self):
        self.app_dir.mkdir(parents=True)
        for payload in ("{not json", "[]", '{"options": 3}', "{}"):
            with self.subTest(payload=payload):
                self.pt.CONFIG_PATH.write_text(payload)
                self.assertIsNone(self.pt.registered_variant())


class TestDesiredConfig(GeneratorTestCase):
    def test_does_not_mutate_its_input(self):
        config = {"options": {"themes": ["/tmp/mine.css"], "tray": False}}
        before = copy.deepcopy(config)
        self.pt.desired_config(config, "modern", False)
        self.assertEqual(config, before)

    def test_registers_base_then_look(self):
        result = self.pt.desired_config({}, "comfy", False)
        self.assertEqual(
            result["options"]["themes"],
            [
                str(self.pt.BASE_CSS_PATH),
                str(self.pt.variant_css_path("comfy")),
            ],
        )

    def test_replaces_our_old_look_rather_than_appending(self):
        config = self.pt.desired_config({}, "comfy", False)
        switched = self.pt.desired_config(config, "modern", False)
        themes = switched["options"]["themes"]
        self.assertNotIn(str(self.pt.variant_css_path("comfy")), themes)
        self.assertEqual(len(themes), 2)

    def test_keeps_a_theme_the_user_registered(self):
        config = {"options": {"themes": ["/home/oh/ign_mine.css"]}}
        result = self.pt.desired_config(config, "modern", False)
        self.assertIn("/home/oh/ign_mine.css", result["options"]["themes"])
        self.assertEqual(result["options"]["themes"][0],
                         str(self.pt.BASE_CSS_PATH))

    def test_keeps_unrelated_options(self):
        config = {"options": {"tray": True}, "url": "https://example.test/"}
        result = self.pt.desired_config(config, "modern", False)
        self.assertTrue(result["options"]["tray"])
        self.assertEqual(result["url"], "https://example.test/")

    def test_themes_of_the_wrong_type_are_discarded(self):
        config = {"options": {"themes": "not-a-list"}}
        result = self.pt.desired_config(config, "modern", False)
        self.assertEqual(len(result["options"]["themes"]), 2)

    def test_plugins_only_with_the_flag(self):
        without = self.pt.desired_config({}, "modern", False)
        self.assertNotIn("plugins", without)
        with_them = self.pt.desired_config({}, "modern", True)
        self.assertTrue(with_them["plugins"]["in-app-menu"]["enabled"])

    def test_plugin_merge_preserves_other_keys(self):
        config = {"plugins": {"video-toggle": {"align": "left"}}}
        result = self.pt.desired_config(config, "modern", True)
        self.assertEqual(result["plugins"]["video-toggle"]["align"], "left")
        self.assertTrue(result["plugins"]["video-toggle"]["forceHide"])

    def test_is_idempotent(self):
        once = self.pt.desired_config({}, "modern", True)
        twice = self.pt.desired_config(once, "modern", True)
        self.assertEqual(once, twice)


class TestUpdateConfig(GeneratorTestCase):
    def setUp(self):
        super().setUp()
        # No pear-desktop for these to find, so the running-app guard is out
        # of the way. The guard itself is covered by TestRunningPids.
        self.pt.running_pids = lambda: []

    def test_seeds_a_missing_config(self):
        self.app_dir.mkdir(parents=True)
        self.assertEqual(
            self.pt.update_config("modern", False), self.pt.CONFIG_WRITTEN
        )
        written = json.loads(self.pt.CONFIG_PATH.read_text())
        self.assertEqual(self.pt.registered_variant(), "modern")
        self.assertIn(str(self.pt.BASE_CSS_PATH), written["options"]["themes"])

    def test_second_run_is_a_no_op(self):
        self.app_dir.mkdir(parents=True)
        self.pt.update_config("modern", False)
        stamp = self.pt.CONFIG_PATH.stat().st_mtime_ns
        self.assertEqual(
            self.pt.update_config("modern", False), self.pt.CONFIG_CURRENT
        )
        self.assertEqual(self.pt.CONFIG_PATH.stat().st_mtime_ns, stamp)

    def test_malformed_config_is_left_untouched(self):
        self.app_dir.mkdir(parents=True)
        self.pt.CONFIG_PATH.write_text("{not json")
        self.assertEqual(
            self.pt.update_config("modern", False), self.pt.CONFIG_UNREADABLE
        )
        self.assertEqual(self.pt.CONFIG_PATH.read_text(), "{not json")

    def test_non_object_config_is_left_untouched(self):
        self.app_dir.mkdir(parents=True)
        self.pt.CONFIG_PATH.write_text("[1, 2]")
        self.assertEqual(
            self.pt.update_config("modern", False), self.pt.CONFIG_UNREADABLE
        )
        self.assertEqual(self.pt.CONFIG_PATH.read_text(), "[1, 2]")

    def test_running_player_blocks_the_write(self):
        self.app_dir.mkdir(parents=True)
        self.pt.CONFIG_PATH.write_text("{}")
        self.pt.running_pids = lambda: [4242]
        self.assertEqual(
            self.pt.update_config("modern", False), self.pt.CONFIG_BLOCKED
        )
        self.assertEqual(self.pt.CONFIG_PATH.read_text(), "{}")

    def test_no_temp_file_is_left_behind(self):
        self.app_dir.mkdir(parents=True)
        self.pt.update_config("modern", False)
        self.assertEqual(
            sorted(p.name for p in self.app_dir.iterdir()), ["config.json"]
        )


class TestRunningPids(GeneratorTestCase):
    """The filter in front of os.kill, so a decoy must never get through."""

    def install_fake_procs(self, procs):
        """procs: {pid: (exe basename or None, cmdline bytes)}."""
        self.pt._pgrep = lambda pattern: list(procs)
        self.pt._process_exe = lambda pid: procs[pid][0]
        self.pt._process_cmdline = lambda pid: procs[pid][1]

    def test_main_process_is_found(self):
        asar = self.pt.ASAR_PATH.encode()
        self.install_fake_procs(
            {321: ("electron", b"/usr/lib/electron42/electron\0" + asar)}
        )
        self.assertEqual(self.pt.running_pids(), [321])

    def test_cmdline_without_nul_separators_still_matches(self):
        # Observed in the wild: the launcher execs through a shell wrapper and
        # /proc/<pid>/cmdline comes back as one space-joined argument.
        joined = f"/usr/lib/electron42/electron {self.pt.ASAR_PATH}".encode()
        self.install_fake_procs({321: ("electron", joined)})
        self.assertEqual(self.pt.running_pids(), [321])

    def test_helper_processes_are_dropped(self):
        asar = self.pt.ASAR_PATH.encode()
        self.install_fake_procs(
            {
                10: ("electron", b"electron\0" + asar),
                11: ("electron", b"electron\0--type=renderer\0--app-path=" + asar),
                12: ("electron", b"electron\0--type=gpu-process\0--app-path=" + asar),
                13: ("electron", b"electron\0--type=zygote\0--app-path=" + asar),
            }
        )
        self.assertEqual(self.pt.running_pids(), [10])

    def test_a_shell_mentioning_the_path_is_dropped(self):
        """The failure that mattered: a bash wrapper matched and got SIGTERM.

        Any command line that names the asar path matches pgrep, the caller's
        own shell included, so the binary behind the pid is what decides.
        """
        asar = self.pt.ASAR_PATH.encode()
        self.install_fake_procs(
            {
                20: ("bash", b"/usr/bin/bash\0-c\0pgrep -f " + asar),
                21: ("python3", b"python3\0-c\0print('" + asar + b"')"),
                22: ("pgrep", b"pgrep\0-f\0" + asar),
            }
        )
        self.assertEqual(self.pt.running_pids(), [])

    def test_unreadable_exe_is_dropped(self):
        asar = self.pt.ASAR_PATH.encode()
        self.install_fake_procs({30: (None, b"electron\0" + asar)})
        self.assertEqual(self.pt.running_pids(), [])

    def test_our_own_pid_is_skipped(self):
        asar = self.pt.ASAR_PATH.encode()
        mine = os.getpid()
        self.install_fake_procs({mine: ("electron", b"electron\0" + asar)})
        self.assertEqual(self.pt.running_pids(), [])

    def test_a_cmdline_that_lost_the_path_is_dropped(self):
        self.install_fake_procs({40: ("electron", b"electron\0/other/app.asar")})
        self.assertEqual(self.pt.running_pids(), [])


class TestLookPlugins(GeneratorTestCase):
    def test_every_entry_enables_its_plugin(self):
        for plugin, settings in self.pt.LOOK_PLUGINS.items():
            with self.subTest(plugin=plugin):
                self.assertTrue(settings["enabled"], plugin)

    def test_video_toggle_hides_the_video_pane(self):
        self.assertTrue(self.pt.LOOK_PLUGINS["video-toggle"]["forceHide"])


if __name__ == "__main__":
    if not GENERATOR.exists():
        sys.exit(f"generator not found at {GENERATOR}")
    unittest.main(verbosity=2)
