"""Check the plugin source and build the developer and Plugin Hub ZIPs.

Use --candidate to keep test builds in dist/candidate/. The default writes
directly to dist/ and replaces archives with the same version. Neither mode
installs the plugin or uploads files.
"""

import argparse
import json
import re
import struct
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
FOLDER = "grim-gem-selector"  # Keep existing developer installs discoverable.
SOURCE = ROOT / "plugins" / FOLDER
DIST = ROOT / "dist"
# Both ZIPs use this exact set. Keep the listing artwork, support tools,
# local review notes and developer fixtures outside the installed plugin.
FILES = (
    "plugin.json", "resources/ribbon.png", "main.lua",
    # Read and match native choices.
    "reader.lua", "portal.lua", "native_rows.lua", "assignment.lua",
    # Search, sort and remember preferences.
    "model.lua", "boss_search.lua", "sort_order.lua", "task_options.lua", "portal_options.lua",
    # Lay out the two pickers and their portraits.
    "task_window.lua", "frames.lua", "drag.lua", "task_list.lua", "view.lua",
    "icons.lua", "portraits.lua", "model_profiles.lua",
    # Settings, boss visibility and local diagnostics.
    "settings.lua", "task_manager.lua", "manager_window.lua", "diagnostics.lua", "log_panel.lua",
)


def png_info(path):
    """Read the dimensions and colour type from the PNG header."""
    header = path.read_bytes()[:26]
    if not header.startswith(b"\x89PNG\r\n\x1a\n") or header[12:16] != b"IHDR":
        raise ValueError(f"Expected a PNG at {path}")
    width, height, _, colour = struct.unpack(">IIBB", header[16:26])
    return width, height, colour


def validate_listing(path, manifest):
    """Check name, contact and summary. The full mod.io description needs human review."""
    name = manifest["name"]
    listing = path.read_text(encoding="utf-8")
    if not listing.startswith(f"# {name}\n") or manifest["contactEmailAddress"] not in listing:
        raise ValueError("Keep the listing name and email in sync with the manifest")
    summary = listing.partition("## Summary\n\n")[2].partition("\n")[0]
    if not re.fullmatch(r"[ -~]{10,150}", summary) or name in summary or summary.lower().startswith("this plugin"):
        raise ValueError("Invalid Hub summary")


def validate(manifest):
    """Check the release metadata, art and module list before writing either ZIP."""
    name, version = manifest["name"], manifest["version"]
    if not re.fullmatch(r"[ -~]{1,50}", name) or not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", version):
        raise ValueError("Invalid Hub name or version")
    # Strings, including quoted numbers, would resolve to developer folders.
    optional = {"prettyui": 6398181}
    if manifest["requiredDependencies"] != {"rsprite": 6486459} or manifest["optionalDependencies"] != optional:
        raise ValueError("Unexpected Hub dependencies")
    if manifest["requiredPermissions"] or manifest["optionalPermissions"]:
        raise ValueError("Review new permissions before packaging")
    diagnostics = (SOURCE / "diagnostics.lua").read_text(encoding="utf-8")
    if f'local version = "{version}"' not in diagnostics or name not in diagnostics:
        raise ValueError("Diagnostic version or name mismatch")
    if not manifest["hasSettingsIcon"] or not manifest["hasRibbonIcon"]:
        raise ValueError("Missing sidebar or settings entry")
    width, height, colour = png_info(SOURCE / "resources/ribbon.png")
    if width != height or width < 18 or colour not in (4, 6):
        raise ValueError("Expected a square ribbon icon with an alpha channel")
    width, height, _ = png_info(ROOT / "submission/listing.png")
    if width < 512 or height < 288 or 9 * width != 16 * height:
        raise ValueError("Expected a 16:9 listing image of at least 512 by 288 pixels")
    if {p.name for p in SOURCE.glob("*.lua")} != {p for p in FILES if p.endswith(".lua")}:
        raise ValueError("Review Lua files against the runtime allowlist")


def package(destination, entries):
    """Build a reproducible archive and verify the extracted bytes against the source."""
    with ZipFile(destination, "w") as archive:
        for path, data in sorted(entries.items()):
            info = ZipInfo(path)  # Fixed timestamp, no machine-specific metadata.
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data, compress_type=ZIP_DEFLATED)
    with ZipFile(destination) as archive:
        if archive.testzip() or archive.namelist() != sorted(entries):
            raise ValueError(f"Invalid archive {destination}")
        for path, data in entries.items():
            if archive.read(path) != data:
                raise ValueError(f"Contents differ for {path}")
    print(destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--listing", type=Path, help="Also check a local Hub listing draft")
    parser.add_argument("--candidate", action="store_true", help="Write both ZIPs to dist/candidate/")
    args = parser.parse_args()
    runtime = {name: (SOURCE / name).read_bytes() for name in FILES}
    manifest = json.loads(runtime["plugin.json"])
    validate(manifest)
    if args.listing:
        validate_listing(args.listing, manifest)
    output = DIST / "candidate" if args.candidate else DIST
    output.mkdir(parents=True, exist_ok=True)
    base = f"{FOLDER}-{manifest['version']}"
    developer = {f"{FOLDER}/{name}": data for name, data in runtime.items()}
    package(output / f"{base}.zip", developer)
    # Hub validation looks for main.lua and plugin.json directly at the root.
    package(output / f"{base}-submission.zip", runtime)


if __name__ == "__main__":
    main()
