#!/usr/bin/env python3
"""Verify Linkpoint/Linkpoint.xcodeproj/project.pbxproj parity with Swift files on disk.

Checks:
  1. Zero duplicate defined object IDs in project.pbxproj.
  2. Zero dangling object ID references in project.pbxproj.
  3. Every Linkpoint/**/*.swift file (excluding Linkpoint/Frameworks/) has a
     PBXFileReference, belongs to Linkpoint group A1B2C3D4E5F60041, and
     belongs to app sources build phase A1B2C3D4E5F60032.
  4. Every LinkpointTests/**/*.swift file has a PBXFileReference, belongs to
     LinkpointTests group A1B2C3D4E5F6020C, and belongs to test sources build
     phase A1B2C3D4E5F6020D.
  5. Zero Swift files referenced in project.pbxproj or either sources build
     phase are missing on disk.
"""

from collections import Counter
import pathlib
import re
import sys

APP_GROUP_ID = "A1B2C3D4E5F60041"
TEST_GROUP_ID = "A1B2C3D4E5F6020C"
APP_SOURCES_PHASE_ID = "A1B2C3D4E5F60032"
TEST_SOURCES_PHASE_ID = "A1B2C3D4E5F6020D"


def extract_block_ids(pbx: str, object_id: str, isa: str, list_key: str) -> list[str]:
    pattern = re.compile(
        rf"{object_id}\s*/\*[^*]*\*/\s*=\s*\{{\s*isa\s*=\s*{isa};.*?"
        rf"{list_key}\s*=\s*\((.*?)\);",
        re.S,
    )
    match = pattern.search(pbx)
    if not match:
        raise ValueError(f"Missing {isa} block for object ID {object_id}")
    return re.findall(r"\b([0-9A-F]{16}|[0-9A-F]{24})\b", match.group(1))


def scan_disk_swift(directory: pathlib.Path, exclude_parts: set[str] | None = None) -> set[str]:
    excluded = exclude_parts or set()
    return {
        path.name
        for path in directory.rglob("*.swift")
        if not (excluded & set(path.parts))
    }


def main() -> int:
    repo_root = pathlib.Path(__file__).resolve().parent.parent
    pbxproj_path = repo_root / "Linkpoint" / "Linkpoint.xcodeproj" / "project.pbxproj"
    linkpoint_dir = repo_root / "Linkpoint"
    tests_dir = repo_root / "LinkpointTests"
    test_contracts_dir = repo_root / "LinkpointTestContracts"

    if not pbxproj_path.is_file():
        print(f"ERROR: project.pbxproj not found at {pbxproj_path}", file=sys.stderr)
        return 1

    pbx = pbxproj_path.read_text(encoding="utf-8")

    defined_ids = re.findall(r"^\t\t([0-9A-F]{16,24})\b[^=]*=\s*\{", pbx, re.M)
    duplicates = sorted(k for k, count in Counter(defined_ids).items() if count > 1)

    defined_set = set(defined_ids)
    referenced_ids = set(re.findall(r"\b([0-9A-F]{16}|[0-9A-F]{24})\b", pbx))
    dangling = sorted(referenced_ids - defined_set)

    build_files: dict[str, str] = {}
    for match in re.finditer(
        r"^\t\t([0-9A-F]{16,24})\s*/\*[^*]*\*/\s*=\s*\{isa\s*=\s*PBXBuildFile;\s*fileRef\s*=\s*([0-9A-F]{16,24})\b",
        pbx,
        re.M,
    ):
        build_files[match.group(1)] = match.group(2)

    file_refs: dict[str, str] = {}
    for match in re.finditer(
        r"^\t\t([0-9A-F]{16,24})\s*/\*[^*]*\*/\s*=\s*\{isa\s*=\s*PBXFileReference;.*?path\s*=\s*([^;]+);",
        pbx,
        re.M,
    ):
        raw_path = match.group(2).strip().strip('"')
        file_refs[match.group(1)] = pathlib.PurePosixPath(raw_path).name

    project_swift = {name for name in file_refs.values() if name.endswith(".swift")}

    app_disk = scan_disk_swift(linkpoint_dir, exclude_parts={"Frameworks"})
    test_disk = scan_disk_swift(tests_dir)
    if test_contracts_dir.is_dir():
        test_disk |= scan_disk_swift(test_contracts_dir)
    all_disk = app_disk | test_disk

    app_group_ids = extract_block_ids(pbx, APP_GROUP_ID, "PBXGroup", "children")
    test_group_ids = extract_block_ids(pbx, TEST_GROUP_ID, "PBXGroup", "children")
    app_phase_ids = extract_block_ids(pbx, APP_SOURCES_PHASE_ID, "PBXSourcesBuildPhase", "files")
    test_phase_ids = extract_block_ids(pbx, TEST_SOURCES_PHASE_ID, "PBXSourcesBuildPhase", "files")

    app_group_swift = {
        file_refs[ref_id]
        for ref_id in app_group_ids
        if ref_id in file_refs and file_refs[ref_id].endswith(".swift")
    }
    test_group_swift = {
        file_refs[ref_id]
        for ref_id in test_group_ids
        if ref_id in file_refs and file_refs[ref_id].endswith(".swift")
    }
    app_phase_swift = {
        file_refs[build_files[bf_id]]
        for bf_id in app_phase_ids
        if bf_id in build_files
        and build_files[bf_id] in file_refs
        and file_refs[build_files[bf_id]].endswith(".swift")
    }
    test_phase_swift = {
        file_refs[build_files[bf_id]]
        for bf_id in test_phase_ids
        if bf_id in build_files
        and build_files[bf_id] in file_refs
        and file_refs[build_files[bf_id]].endswith(".swift")
    }

    errors: list[str] = []
    if duplicates:
        errors.append(f"duplicate object IDs: {duplicates}")
    if dangling:
        errors.append(f"dangling object ID references: {dangling}")

    missing_from_refs = sorted(all_disk - project_swift)
    orphan_refs = sorted(project_swift - all_disk)
    if missing_from_refs:
        errors.append(f"Swift files missing PBXFileReference: {missing_from_refs}")
    if orphan_refs:
        errors.append(f"PBXFileReference Swift files missing on disk: {orphan_refs}")

    app_missing_group = sorted(app_disk - app_group_swift)
    app_extra_group = sorted(app_group_swift - app_disk)
    if app_missing_group:
        errors.append(f"Linkpoint/ Swift files missing from Linkpoint group: {app_missing_group}")
    if app_extra_group:
        errors.append(f"Linkpoint group Swift files missing on disk: {app_extra_group}")

    test_missing_group = sorted(test_disk - test_group_swift)
    test_extra_group = sorted(test_group_swift - test_disk)
    if test_missing_group:
        errors.append(f"LinkpointTests/ Swift files missing from LinkpointTests group: {test_missing_group}")
    if test_extra_group:
        errors.append(f"LinkpointTests group Swift files missing on disk: {test_extra_group}")

    app_missing_phase = sorted(app_disk - app_phase_swift)
    app_extra_phase = sorted(app_phase_swift - app_disk)
    if app_missing_phase:
        errors.append(f"Linkpoint/ Swift files missing from app Sources phase ({APP_SOURCES_PHASE_ID}): {app_missing_phase}")
    if app_extra_phase:
        errors.append(f"App Sources phase Swift files missing on disk: {app_extra_phase}")

    test_missing_phase = sorted(test_disk - test_phase_swift)
    test_extra_phase = sorted(test_phase_swift - test_disk)
    if test_missing_phase:
        errors.append(f"LinkpointTests/ Swift files missing from test Sources phase ({TEST_SOURCES_PHASE_ID}): {test_missing_phase}")
    if test_extra_phase:
        errors.append(f"Test Sources phase Swift files missing on disk: {test_extra_phase}")

    print(
        f"app_disk={len(app_disk)} app_phase={len(app_phase_swift)} "
        f"test_disk={len(test_disk)} test_phase={len(test_phase_swift)} "
        f"duplicates={len(duplicates)} dangling={len(dangling)}"
    )

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
