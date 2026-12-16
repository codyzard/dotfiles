#!/usr/bin/env python3
"""Convert Chrome "Tab Groups Extension" rules (browser/tabgroups_rules.json)
into Firefox/Chrome "Auto Tab Groups" (nitzanpap/auto-tab-groups) import JSON.

The output is deterministic: timestamps are preserved from the existing output
file whenever a rule is unchanged, and the file is only rewritten when its
content actually changes. This keeps `git status` clean across setup runs.

Usage:
    convert_tabgroups.py [--check] [SOURCE] [DEST]

    --check   Compare SOURCE-derived rules with DEST without writing anything.
              Exits 0 when up to date, 1 when DEST is out of date.
"""

from __future__ import annotations

import json
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

VALID_COLORS = ("blue", "green", "yellow", "purple", "cyan", "orange", "pink", "red", "grey")
DEFAULT_COLOR_BY_NAME = {
    "jira": "blue",
    "dic": "green",
    "google": "yellow",
    "dev": "cyan",
    "notion": "grey",
    "fig": "pink",
    "ai": "purple",
    "git": "orange",
    "blog": "cyan",
    "cloud": "orange",
    "youtube": "red",
    "stg": "yellow",
    "sns": "pink",
    "prtimes": "blue",
}


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


def convert_match(match: dict) -> list[str]:
    method = match.get("method", "includes")
    val = (match.get("value") or "").strip()
    if not val:
        return []

    if method == "regex":
        # Special-case negative lookahead on *.google.com into Auto Tab Groups'
        # fast O(1) hostname wildcard + !exclusion syntax (avoids regex backtracking on long URLs)
        if "google\\.com" in val and "calendar\\.google\\.com" in val:
            return [
                "*.google.com",
                "google.com",
                "!calendar.google.com",
                "!translate.google.com",
            ]
        # Auto Tab Groups expects regex wrapped in /.../
        if not (val.startswith("/") and val.endswith("/")):
            val = f"/{val}/"
        return [val]

    # Strip scheme and trailing slash for URL/href matches
    cleaned = re.sub(r"^https?://", "", val, flags=re.IGNORECASE).strip("/")
    if not cleaned:
        return []

    if cleaned == "localhost":
        return ["localhost", "localhost:*"]
    return [cleaned]


def rule_content(rule: dict) -> dict:
    """Rule fields that define behaviour (timestamps excluded)."""
    return {k: v for k, v in rule.items() if k != "createdAt"}


def convert_rules(src: dict, previous: dict | None = None) -> dict:
    previous_rules = (previous or {}).get("rules", {})
    out_rules: dict[str, dict] = {}
    color_idx = 0
    changed = False

    for rule_id, rule in src.items():
        if rule_id == "meta" or not isinstance(rule, dict):
            continue

        matches = rule.get("urlMatches") or []
        domains: list[str] = []
        has_regex = False
        for m in matches:
            if m.get("method") == "regex":
                has_regex = True
            for pat in convert_match(m):
                pat_norm = pat.strip()
                if pat_norm and pat_norm not in domains:
                    domains.append(pat_norm)

        if not domains:
            continue

        name = (rule.get("groupName") or rule.get("ruleName") or rule_id).strip()
        color = rule.get("groupColor")
        if color not in VALID_COLORS:
            color = DEFAULT_COLOR_BY_NAME.get(name.lower()) or VALID_COLORS[color_idx % len(VALID_COLORS)]
            color_idx += 1

        # Specific domain rules get higher priority (2) than catch-all regex rules (1)
        # so e.g. aistudio.google.com -> AI and console.cloud.google.com -> Cloud win over Google regex.
        priority = 1 if has_regex else 2

        out_rules[rule_id] = {
            "id": rule_id,
            "name": name,
            "domains": domains,
            "color": color,
            "enabled": rule.get("enabled", True) is not False,
            "priority": priority,
            "isBlacklist": False,
        }

    # Reuse createdAt for rules whose behaviour did not change.
    previous_ids = set(previous_rules)
    for rule_id, rule in out_rules.items():
        old = previous_rules.get(rule_id)
        if old is not None and rule_content(old) == rule_content(rule):
            rule["createdAt"] = old.get("createdAt") or now_iso()
        else:
            rule["createdAt"] = now_iso()
            changed = True

    if previous_ids != set(out_rules):
        changed = True

    if not changed and previous:
        export_date = previous.get("exportDate") or now_iso()
    else:
        export_date = now_iso()

    return {
        "version": "1.0",
        "exportDate": export_date,
        "rules": out_rules,
        "totalRules": len(out_rules),
    }


def normalise(data: dict) -> dict:
    """Drop the fields that legitimately differ between runs."""
    return {
        "version": data.get("version"),
        "rules": {rid: rule_content(rule) for rid, rule in (data.get("rules") or {}).items()},
        "totalRules": data.get("totalRules"),
    }


def load(path: Path) -> dict | None:
    try:
        with path.open("r", encoding="utf-8") as f:
            return json.load(f)
    except FileNotFoundError:
        return None
    except json.JSONDecodeError as exc:
        print(f"warning: {path} is not valid JSON ({exc}); regenerating", file=sys.stderr)
        return None


def main(argv: list[str]) -> int:
    args = [a for a in argv[1:] if a != "--check"]
    check_only = "--check" in argv[1:]

    if any(a in ("-h", "--help") for a in args):
        print(__doc__.strip())
        return 0

    repo_browser_dir = Path(__file__).resolve().parent
    src_path = Path(args[0]) if len(args) > 0 else repo_browser_dir / "tabgroups_rules.json"
    dest_path = Path(args[1]) if len(args) > 1 else repo_browser_dir / "auto_tab_groups_rules.json"

    with src_path.open("r", encoding="utf-8") as f:
        src_data = json.load(f)

    previous = load(dest_path)
    converted = convert_rules(src_data, previous)

    if previous is not None and normalise(previous) == normalise(converted):
        if not check_only:
            print(f"Up to date: {dest_path} ({converted['totalRules']} rules)")
        return 0

    if check_only:
        print(f"Out of date: {dest_path} ({converted['totalRules']} rules from {src_path})")
        return 1

    with dest_path.open("w", encoding="utf-8") as f:
        json.dump(converted, f, indent=2, ensure_ascii=False)
        f.write("\n")

    print(f"Converted {converted['totalRules']} rules -> {dest_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
