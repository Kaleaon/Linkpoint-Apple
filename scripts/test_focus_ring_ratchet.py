#!/usr/bin/env python3
"""Unit tests for scripts/check-focus-rings.sh focus-ring and plain-button ratchet."""

from __future__ import annotations

import pathlib
import subprocess
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
CHECK_SCRIPT = REPO_ROOT / "scripts" / "check-focus-rings.sh"


def _seed_repo(
    root: pathlib.Path,
    *,
    files: dict[str, str],
    ceilings_content: str | None = "# Plain-button ceilings\n",
) -> None:
    (root / "Linkpoint").mkdir(parents=True, exist_ok=True)
    (root / "scripts").mkdir(parents=True, exist_ok=True)
    for rel, content in files.items():
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
    if ceilings_content is not None:
        (root / "scripts" / "plain-button-ceilings.txt").write_text(
            ceilings_content,
            encoding="utf-8",
        )


def _run_check(
    root: pathlib.Path,
    *,
    previous_ceilings: pathlib.Path | None = None,
) -> subprocess.CompletedProcess[str]:
    cmd = ["sh", str(CHECK_SCRIPT), str(root)]
    if previous_ceilings is not None:
        cmd.extend(["--previous-ceilings", str(previous_ceilings)])
    return subprocess.run(cmd, capture_output=True, text=True, check=False)


class FocusRingRatchetTests(unittest.TestCase):
    def test_passes_with_focusable_button_shorthands_and_zero_plain_buttons(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/SampleView.swift": """
                    import SwiftUI
                    struct SampleView: View {
                        var body: some View {
                            VStack {
                                Button("A") {}.buttonStyle(.linkpointFocusable)
                                Button("B") {}.buttonStyle(.linkpointFocusableCapsule)
                                Button("C") {}.buttonStyle(.linkpointFocusableCircle)
                                Button("D") {}.buttonStyle(.linkpointFocusableRectangle)
                                Button("E") {}.buttonStyle(.linkpointFocusable(cornerRadius: 10))
                            }
                        }
                    }
                    """,
                },
            )
            res = _run_check(root)
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            self.assertIn("LinkpointFocusableButtonStyle=5", res.stdout)
            self.assertIn("plain-button ratchet: 0 legacy site(s) across 0 file(s)", res.stdout)

    def test_rejects_unlisted_file_with_plain_button_style(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/NewView.swift": """
                    import SwiftUI
                    struct NewView: View {
                        var body: some View {
                            Button("Tap") {}.buttonStyle(.plain)
                        }
                    }
                    """,
                },
            )
            res = _run_check(root)
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("Linkpoint/NewView.swift", res.stderr)
            self.assertIn("unlisted file", res.stderr)
            self.assertIn(".linkpointFocusable", res.stderr)

    def test_rejects_unlisted_file_with_multiline_plain_and_plain_button_style_init(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/MultilineView.swift": """
                    import SwiftUI
                    struct MultilineView: View {
                        var body: some View {
                            VStack {
                                Button("A") {}
                                    .buttonStyle(
                                        .plain
                                    )
                                Button("B") {}
                                    .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                    """,
                },
            )
            res = _run_check(root)
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("found 2 plain-button call site(s)", res.stderr)

    def test_ignores_comments_strings_and_focus_ring_policy_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/FocusRingPolicy.swift": """
                    // Allowed to mention .buttonStyle(.plain) and PlainButtonStyle()
                    let x = Button("A") {}.buttonStyle(.plain)
                    """,
                    "Linkpoint/CleanView.swift": '''
                    import SwiftUI
                    // Do not use .buttonStyle(.plain) or PlainButtonStyle()
                    /* Multi-line comment: .buttonStyle(.plain) */
                    struct CleanView: View {
                        let note = ".buttonStyle(.plain)"
                        let doc = """
                        PlainButtonStyle()
                        .buttonStyle(.plain)
                        """
                        var body: some View {
                            Button("OK") {}.buttonStyle(.linkpointFocusable)
                        }
                    }
                    ''',
                },
            )
            res = _run_check(root)
            self.assertEqual(res.returncode, 0, msg=res.stderr)

    def test_legacy_file_matching_exact_ceiling_passes(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/LegacyView.swift": """
                    import SwiftUI
                    struct LegacyView: View {
                        var body: some View {
                            VStack {
                                Button("A") {}.buttonStyle(.plain)
                                Button("B") {}.buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                    """,
                },
                ceilings_content="Linkpoint/LegacyView.swift 2\n",
            )
            res = _run_check(root)
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            self.assertIn("plain-button ratchet: 2 legacy site(s) across 1 file(s)", res.stdout)

    def test_legacy_file_exceeding_ceiling_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/LegacyView.swift": """
                    import SwiftUI
                    struct LegacyView: View {
                        var body: some View {
                            VStack {
                                Button("A") {}.buttonStyle(.plain)
                                Button("B") {}.buttonStyle(.plain)
                            }
                        }
                    }
                    """,
                },
                ceilings_content="Linkpoint/LegacyView.swift 1\n",
            )
            res = _run_check(root)
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("increased from ceiling 1 to 2", res.stderr)

    def test_legacy_file_below_ceiling_or_zero_fails_zero_slack(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/LegacyA.swift": "Button(\"A\") {}.buttonStyle(.plain)\n",
                    "Linkpoint/LegacyB.swift": "Button(\"B\") {}.buttonStyle(.linkpointFocusable)\n",
                },
                ceilings_content=(
                    "Linkpoint/LegacyA.swift 2\n"
                    "Linkpoint/LegacyB.swift 1\n"
                ),
            )
            res = _run_check(root)
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("below ceiling 2", res.stderr)
            self.assertIn("stale ceiling entry 'Linkpoint/LegacyB.swift'", res.stderr)

    def test_missing_or_malformed_or_unsorted_ceilings_fail_closed(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(root, files={"Linkpoint/A.swift": "struct A {}\n"}, ceilings_content=None)
            res_missing = _run_check(root)
            self.assertNotEqual(res_missing.returncode, 0)
            self.assertIn("Missing plain-button ceilings file", res_missing.stderr)

        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/A.swift": "Button(\"A\") {}.buttonStyle(.plain)\n",
                    "Linkpoint/B.swift": "Button(\"B\") {}.buttonStyle(.plain)\n",
                },
                ceilings_content=(
                    "Linkpoint/B.swift 1\n"
                    "Linkpoint/A.swift 1\n"
                ),
            )
            res_unsorted = _run_check(root)
            self.assertNotEqual(res_unsorted.returncode, 0)
            self.assertIn("sorted lexicographically", res_unsorted.stderr)

    def test_previous_ceilings_rejects_new_entry_and_raised_ceiling(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/LegacyA.swift": (
                        "Button(\"1\") {}.buttonStyle(.plain)\n"
                        "Button(\"2\") {}.buttonStyle(.plain)\n"
                    ),
                    "Linkpoint/LegacyB.swift": "Button(\"1\") {}.buttonStyle(.plain)\n",
                },
                ceilings_content=(
                    "Linkpoint/LegacyA.swift 2\n"
                    "Linkpoint/LegacyB.swift 1\n"
                ),
            )
            prev = root / "prev_ceilings.txt"
            prev.write_text("Linkpoint/LegacyA.swift 1\n", encoding="utf-8")

            res = _run_check(root, previous_ceilings=prev)
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("ceiling for 'Linkpoint/LegacyA.swift' rose from 1 to 2", res.stderr)
            self.assertIn("new ceiling entry 'Linkpoint/LegacyB.swift'", res.stderr)

    def test_previous_ceilings_allows_unchanged_lowered_and_removed_entries(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/LegacyA.swift": "Button(\"1\") {}.buttonStyle(.plain)\n",
                    "Linkpoint/LegacyB.swift": "Button(\"1\") {}.buttonStyle(.linkpointFocusable)\n",
                },
                ceilings_content="Linkpoint/LegacyA.swift 1\n",
            )
            prev = root / "prev_ceilings.txt"
            prev.write_text(
                "Linkpoint/LegacyA.swift 2\nLinkpoint/LegacyB.swift 1\n",
                encoding="utf-8",
            )

            res = _run_check(root, previous_ceilings=prev)
            self.assertEqual(res.returncode, 0, msg=res.stderr)

    def test_bare_focusable_and_focus_effect_disabled_still_enforced(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            _seed_repo(
                root,
                files={
                    "Linkpoint/BadFocus.swift": """
                    import SwiftUI
                    struct BadFocus: View {
                        var body: some View {
                            Text("Hi")
                                .focusable()
                                .focusEffectDisabled(true)
                        }
                    }
                    """,
                },
            )
            res = _run_check(root)
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("bare .focusable()", res.stderr)
            self.assertIn("WCAG F78", res.stderr)

    def test_comments_between_focus_effect_disabled_and_focus_ring_do_not_exhaust_window(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            comment_block = "\n".join(f"                                // comment line {i}" for i in range(25))
            _seed_repo(
                root,
                files={
                    "Linkpoint/CommentedFocus.swift": f"""
                    import SwiftUI
                    struct CommentedFocus: View {{
                        var body: some View {{
                            TextField("Code", text: .constant(""))
                                .focusEffectDisabled()
{comment_block}
                                .linkpointFocusRing(isFocused: true)
                        }}
                    }}
                    """,
                },
            )
            res = _run_check(root)
            self.assertEqual(res.returncode, 0, msg=res.stderr)


if __name__ == "__main__":
    unittest.main()
