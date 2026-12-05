#!/usr/bin/env python3
"""Apply the dots-managed OpenCode permissions array to the live config.

The live ~/.config/opencode/opencode.json is machine-specific (providers,
models, MCP servers), so it is not stowed. This script merges only the
`permissions` key from the versioned template and keeps a dated backup.

Usage:
    scripts/apply-opencode-permissions.py [--config PATH] [--check]

--check exits 1 when the live permissions differ from the template.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import sys
import tempfile
import time
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
TEMPLATE = REPO_ROOT / "common/opencode/.config/opencode/permissions.json"
DEFAULT_CONFIG = Path(
    os.environ.get("OPENCODE_CONFIG", Path.home() / ".config/opencode/opencode.json")
)


def load_json(path: Path) -> dict:
    with path.open(encoding="utf-8") as handle:
        return json.load(handle)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--config",
        default=str(DEFAULT_CONFIG),
        help=f"live OpenCode config (default: {DEFAULT_CONFIG})",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="exit 1 if the live permissions differ from the template",
    )
    args = parser.parse_args()

    template = load_json(TEMPLATE).get("permissions")
    if not isinstance(template, list):
        print(f"{TEMPLATE}: missing a top-level permissions array", file=sys.stderr)
        return 1

    config_path = Path(args.config).expanduser()
    if not config_path.is_file():
        print(f"{config_path}: not found", file=sys.stderr)
        return 1
    config = load_json(config_path)
    current = config.get("permissions")

    if args.check:
        if current != template:
            print(f"permissions drift: {config_path}", file=sys.stderr)
            return 1
        print("permissions match")
        return 0

    if current == template:
        print("permissions already current")
        return 0

    backup = config_path.with_name(
        config_path.name + ".bak-" + time.strftime("%Y%m%d-%H%M%S") + "-permissions"
    )
    shutil.copy2(config_path, backup)
    config["permissions"] = template

    temporary = tempfile.NamedTemporaryFile(
        "w",
        encoding="utf-8",
        dir=config_path.parent,
        prefix=config_path.name + ".",
        suffix=".tmp",
        delete=False,
    )
    try:
        json.dump(config, temporary, indent=2)
        temporary.write("\n")
        temporary.flush()
        os.fsync(temporary.fileno())
        os.replace(temporary.name, config_path)
    finally:
        if os.path.exists(temporary.name):
            os.unlink(temporary.name)

    print(f"updated {config_path}; backup {backup}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
