from __future__ import annotations

import importlib.util
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODULE_SPEC = importlib.util.spec_from_file_location("mono_icons", ROOT / "mono-icons.py")
assert MODULE_SPEC is not None and MODULE_SPEC.loader is not None
mono_icons = importlib.util.module_from_spec(MODULE_SPEC)
MODULE_SPEC.loader.exec_module(mono_icons)


class MonoIconsTests(unittest.TestCase):
    def test_autoscale_maps_source_luminance_endpoints_to_ramp_endpoints(self):
        ramp = mono_icons.build_ramp(
            "#000000", "#ffffff", 0.5,
            autoscale=True, src_min=0.2, src_max=0.8, linear=True,
        )
        self.assertEqual(ramp(51, 51, 51), (0, 0, 0))
        self.assertEqual(ramp(204, 204, 204), (255, 255, 255))

    def test_autoscale_degenerate_span_falls_back_to_global_mapping(self):
        ramp = mono_icons.build_ramp(
            "#000000", "#ffffff", 0.5,
            autoscale=True, src_min=0.5, src_max=0.5, linear=True,
        )
        value = ramp(128, 128, 128)
        self.assertTrue(all(126 <= channel <= 130 for channel in value))

    def test_comments_and_protected_elements_are_preserved(self):
        source = (
            '<svg xmlns="http://www.w3.org/2000/svg">'
            '<!-- fill: #ffffff; <path d="M0 0h1v1z"/> -->'
            '<defs><path d="M0 0h1v1z"/></defs>'
            '<style>/* fill: #ffffff; */ .shape { fill: #ffffff; }</style>'
            '<path class="shape" d="M0 0h1v1z"/>'
            '</svg>'
        )
        ramp = mono_icons.build_ramp("#000000", "#c9bfff", 0.5, linear=True)
        recolored, _ = mono_icons.recolor_content(source, ramp)
        self.assertIn('<!-- fill: #ffffff; <path d="M0 0h1v1z"/> -->', recolored)
        self.assertIn('<defs><path d="M0 0h1v1z"/></defs>', recolored)
        self.assertIn('/* fill: #ffffff; */', recolored)
        self.assertIn('.shape { fill:#c9bfff; }', recolored)
        self.assertIn('<path class="shape" d="M0 0h1v1z" fill="#000000"/>', recolored)
        quoted_source = """<svg><path fill='#ffffff'/><path stroke="#ffffff"/></svg>"""
        quoted_result, quoted_count = mono_icons.recolor_content(quoted_source, ramp)
        self.assertEqual(quoted_count, 2)
        self.assertIn("fill='#c9bfff'", quoted_result)
        self.assertIn('stroke="#c9bfff"', quoted_result)

    def test_prefixed_svg_namespace_is_normalized_to_default(self):
        # Regression: sources serialized with a prefixed default namespace
        # (<ns0:svg xmlns:ns0="...">) crash GTK4 apps at window-icon
        # realization. Generation must emit a plain default xmlns while
        # leaving unrelated namespaces untouched.
        source = (
            '<ns0:svg xmlns:ns0="http://www.w3.org/2000/svg" '
            'xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape" width="64" height="64">'
            '<ns0:rect x="10" y="10" width="44" height="44" fill="#000000"/>'
            '<ns0:g><ns0:path inkscape:label="glyph" fill="#ffffff" d="M0 0h1v1z"/></ns0:g>'
            '</ns0:svg>'
        )
        ramp = mono_icons.build_ramp("#000000", "#c9bfff", 0.5, linear=True)
        recolored, count = mono_icons.recolor_content(source, ramp)
        self.assertEqual(count, 2)
        self.assertNotIn("ns0:", recolored)
        self.assertIn('<svg xmlns="http://www.w3.org/2000/svg"', recolored)
        self.assertIn('<path inkscape:label="glyph" fill="#c9bfff"', recolored)
        self.assertIn('xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape"', recolored)

    def test_named_and_modern_colors_are_reported_as_unsupported(self):
        source = (
            '<svg><path fill="red"/><path fill="rgba(1, 2, 3, 0.5)"/>'
            '<path fill="hsl(120, 50%, 50%)"/>'
            '<!-- fill: blue -->'
            '</svg>'
        )
        unsupported = mono_icons.unsupported_color_values(source)
        self.assertIn("red", unsupported)
        self.assertIn("hsl(120, 50%, 50%)", unsupported)
        # rgba() is supported now, so it must not be reported unsupported.
        self.assertNotIn("rgba(1, 2, 3, 0.5)", unsupported)
        self.assertNotIn("blue", unsupported)

    def test_rgba_alpha_is_preserved(self):
        source = (
            '<svg><path fill="rgba(255, 255, 255, 0.5)" d="M0 0h1v1z"/>'
            '<path fill="rgba(0, 0, 0, 50%)" d="M0 0h1v1z"/></svg>'
        )
        ramp = mono_icons.build_ramp("#000000", "#ffffff", 0.5, linear=True)
        recolored, count = mono_icons.recolor_content(source, ramp)
        self.assertEqual(count, 2)
        self.assertIn("rgba(255, 255, 255, 0.5)", recolored)
        self.assertIn("rgba(0, 0, 0, 50%)", recolored)

    def test_alpha_hex_is_preserved(self):
        source = (
            '<svg><path fill="#ffffff80" d="M0 0h1v1z"/>'
            '<path fill="#0008" d="M0 0h1v1z"/></svg>'
        )
        ramp = mono_icons.build_ramp("#000000", "#ffffff", 0.5, linear=True)
        recolored, count = mono_icons.recolor_content(source, ramp)
        self.assertEqual(count, 2)
        self.assertIn("#ffffff80", recolored)
        self.assertIn("#00000088", recolored)

    def test_parse_job_flags_strict(self):
        self.assertEqual(mono_icons.parse_job_flags(""), {})
        self.assertEqual(
            mono_icons.parse_job_flags("invert min-t 0.30 max-t 0.88"),
            {"invert": True, "min_t": 0.30, "max_t": 0.88},
        )
        self.assertEqual(
            mono_icons.parse_job_flags("--invert --min-t=0.3"),
            {"invert": True, "min_t": 0.3},
        )
        piecewise = mono_icons.parse_job_flags("piecewise 0.2:0.3,1.0:0.9")["piecewise"]
        self.assertEqual(piecewise, [(0.2, 0.3), (1.0, 0.9)])
        for bad in ("bogus", "--bogus", "min-t", "min-t nope", "min-t 2",
                    "min-t 0.3 min-t 0.4", "invert=1", "piecewise broken",
                    "min-t 0.9 max-t 0.1"):
            with self.assertRaises(ValueError, msg=bad):
                mono_icons.parse_job_flags(bad)

    def test_missing_inputs_show_usage_instead_of_traceback(self):
        result = subprocess.run(
            [sys.executable, str(ROOT / "mono-icons.py")],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(result.returncode, 2)
        self.assertNotIn("Traceback", result.stderr)
        self.assertIn("provide SVG input files", result.stderr)

    def test_invalid_numeric_ranges_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "icon.svg"
            source.write_text('<svg xmlns="http://www.w3.org/2000/svg"><path fill="#ffffff" d="M0 0h1v1z"/></svg>')
            result = subprocess.run(
                [sys.executable, str(ROOT / "mono-icons.py"), "--min-t", "0.8", "--max-t", "0.2", str(source)],
                capture_output=True, text=True, check=False,
            )
        self.assertEqual(result.returncode, 2)
        self.assertNotIn("Traceback", result.stderr)
        self.assertIn("less than or equal to", result.stderr)

    def test_invalid_color_is_reported_without_traceback(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "icon.svg"
            source.write_text('<svg xmlns="http://www.w3.org/2000/svg"><path fill="#ffffff" d="M0 0h1v1z"/></svg>')
            result = subprocess.run(
                [sys.executable, str(ROOT / "mono-icons.py"), "--dark", "not-a-color", str(source)],
                capture_output=True, text=True, check=False,
            )
        self.assertEqual(result.returncode, 2)
        self.assertNotIn("Traceback", result.stderr)
        self.assertIn("valid #rgb or #rrggbb", result.stderr)

    def test_invalid_piecewise_is_reported_without_traceback(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "icon.svg"
            source.write_text('<svg xmlns="http://www.w3.org/2000/svg"><path fill="#ffffff" d="M0 0h1v1z"/></svg>')
            result = subprocess.run(
                [sys.executable, str(ROOT / "mono-icons.py"), "--piecewise", "broken", str(source)],
                capture_output=True, text=True, check=False,
            )
        self.assertEqual(result.returncode, 1)
        self.assertNotIn("Traceback", result.stderr)
        self.assertIn("invalid --piecewise", result.stderr)

    def test_hook_restores_icon_theme_and_keeps_state_on_generator_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            bin_dir = home / "bin"
            bin_dir.mkdir()
            theme = home / ".icons" / "Material-Grad"
            (theme / "apps" / "scalable").mkdir(parents=True)
            (theme / "places").mkdir(parents=True)
            colors = home / ".config" / "matugen" / "matugen-colors.css"
            colors.parent.mkdir(parents=True)
            colors.write_text("--primary: #333333;\n--on_primary: #eeeeee;\n")
            state = home / ".local" / "share" / "matugen-icon-themes" / "state"
            state.parent.mkdir(parents=True)
            state.write_text("#111111\n#222222\n")
            (bin_dir / "rg").write_text("#!/bin/sh\nexit 1\n")
            (bin_dir / "python3").write_text("#!/bin/sh\nexit 1\n")
            (bin_dir / "gtk-update-icon-cache").write_text("#!/bin/sh\nexit 0\n")
            (bin_dir / "gsettings").write_text(
                "#!/bin/sh\n"
                "if [ \"$1\" = \"get\" ]; then printf \"'CustomTheme'\\n\"; exit 0; fi\n"
                'printf "%s\\n" "$*" >> "$HOME/gsettings.log"\n'
            )
            for executable in bin_dir.iterdir():
                executable.chmod(0o755)
            environment = {
                **__import__("os").environ,
                "HOME": str(home),
                "PATH": f"{bin_dir}:/usr/bin:/bin",
                "MATERICIOUS_PROJECT": str(ROOT),
            }
            result = subprocess.run(
                ["bash", str(ROOT / "grad_icon.sh")],
                capture_output=True, text=True, check=False, env=environment, timeout=30,
            )
            log = (home / "gsettings.log").read_text()
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("icon-theme Adwaita", log)
            self.assertIn("icon-theme CustomTheme", log)
            self.assertEqual(state.read_text(), "#111111\n#222222\n")
            self.assertIn("generation failed", result.stderr)

    def test_mixed_batch_inputs_generate_valid_file_and_fail_overall(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "valid.svg"
            source.write_text('<svg xmlns="http://www.w3.org/2000/svg"><path fill="#ffffff" d="M0 0h1v1z"/></svg>')
            jobs = root / "jobs.txt"
            jobs.write_text(f"{source}\n{root / 'missing.svg'}\n")
            output = root / "output"
            result = subprocess.run(
                [sys.executable, str(ROOT / "mono-icons.py"), "--jobs", str(jobs), "--outdir", str(output)],
                capture_output=True, text=True, check=False,
            )
            # Assert before TemporaryDirectory cleans up the generated output.
            self.assertEqual(result.returncode, 1)
            self.assertTrue((output / "valid.mono.svg").is_file(), result.stdout + result.stderr)
            self.assertIn("missing input", result.stderr)
            self.assertNotIn("Traceback", result.stderr)
            self.assertIn("1 generated, 1 failed, 0 skipped", result.stdout + result.stderr)
            self.assertIn(str(root / "missing.svg"), result.stdout + result.stderr)

    def _run_mono(self, *argv):
        return subprocess.run(
            [sys.executable, str(ROOT / "mono-icons.py"), *argv],
            capture_output=True, text=True, check=False,
        )

    def test_existing_output_not_overwritten_without_force(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "icon.svg"
            source.write_text('<svg xmlns="http://www.w3.org/2000/svg"><path fill="#ffffff" d="M0 0h1v1z"/></svg>')
            outdir = root / "out"
            outdir.mkdir()
            existing = outdir / "icon.mono.svg"
            existing.write_text("SENTINEL")

            refused = self._run_mono("--outdir", str(outdir), str(source))
            self.assertNotEqual(refused.returncode, 0)
            self.assertEqual(existing.read_text(), "SENTINEL")
            self.assertIn("--force", refused.stderr)

            forced = self._run_mono("--force", "--outdir", str(outdir), str(source))
            self.assertEqual(forced.returncode, 0, forced.stderr)
            self.assertNotEqual(existing.read_text(), "SENTINEL")
            self.assertIn("<svg", existing.read_text())

    def test_help_documents_force_and_check(self):
        result = self._run_mono("--help")
        self.assertEqual(result.returncode, 0)
        self.assertIn("--force", result.stdout)
        self.assertIn("--check", result.stdout)

    def test_outdir_validation_fails_before_processing(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "icon.svg"
            source.write_text('<svg xmlns="http://www.w3.org/2000/svg"><path fill="#ffffff" d="M0 0h1v1z"/></svg>')
            outdir_file = root / "outdir-is-a-file"
            outdir_file.write_text("not a directory")

            result = self._run_mono("--outdir", str(outdir_file), str(source))
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("output directory", result.stderr)
            self.assertNotIn("Traceback", result.stderr)
            self.assertFalse((root / "icon.mono.svg").exists())

            # An existing valid directory is preserved, contents intact.
            valid = root / "valid-out"
            valid.mkdir()
            keeper = valid / "keep.txt"
            keeper.write_text("keep")
            ok = self._run_mono("--outdir", str(valid), str(source))
            self.assertEqual(ok.returncode, 0, ok.stderr)
            self.assertEqual(keeper.read_text(), "keep")

    def test_jobs_strict_flags_and_summary(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            valid = root / "valid.svg"
            valid.write_text('<svg xmlns="http://www.w3.org/2000/svg"><path fill="#ffffff" d="M0 0h1v1z"/></svg>')
            nocolor = root / "plain.svg"
            nocolor.write_text('<svg xmlns="http://www.w3.org/2000/svg"></svg>')
            jobs = root / "jobs.txt"
            jobs.write_text(
                f"{valid}\tmin-t 0.10\n"
                f"{valid}\t--bogus-flag\n"
                f"{valid}\tmax-t 2\n"
                f"{nocolor}\n"
            )
            outdir = root / "out"
            result = self._run_mono("--jobs", str(jobs), "--outdir", str(outdir))
            combined = result.stdout + result.stderr
            self.assertEqual(result.returncode, 1)
            self.assertIn(f"{jobs}:2", combined)
            self.assertIn("unknown flag", combined)
            self.assertIn(f"{jobs}:3", combined)
            self.assertIn("1 generated, 2 failed, 1 skipped", combined)
            self.assertTrue((outdir / "valid.mono.svg").is_file())

    def test_deterministic_regeneration_and_check_mode(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "icon.svg"
            source.write_text(
                '<svg xmlns="http://www.w3.org/2000/svg">'
                '<path fill="#ffffff" d="M0 0h1v1z"/><path fill="rgba(10, 20, 30, 0.7)" d="M0 0h1v1z"/></svg>'
            )
            out1, out2 = root / "one", root / "two"
            first = self._run_mono("--outdir", str(out1), str(source))
            second = self._run_mono("--outdir", str(out2), str(source))
            self.assertEqual(first.returncode, 0, first.stderr)
            self.assertEqual(second.returncode, 0, second.stderr)
            bytes1 = (out1 / "icon.mono.svg").read_bytes()
            self.assertEqual(bytes1, (out2 / "icon.mono.svg").read_bytes())

            fresh = self._run_mono("--check", "--outdir", str(out1), str(source))
            self.assertEqual(fresh.returncode, 0, fresh.stdout + fresh.stderr)
            self.assertIn("unchanged", fresh.stdout + fresh.stderr)

            (out1 / "icon.mono.svg").write_bytes(b"tampered")
            stale = self._run_mono("--check", "--outdir", str(out1), str(source))
            self.assertEqual(stale.returncode, 1)
            self.assertIn("would change", stale.stdout + stale.stderr)
            # --check must not write.
            self.assertEqual((out1 / "icon.mono.svg").read_bytes(), b"tampered")


if __name__ == "__main__":
    unittest.main()
