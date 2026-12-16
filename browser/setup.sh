#!/usr/bin/env bash
set -euo pipefail

find_firefox_profile_dirs() {
  local roots=()
  if [[ "$OS" == "macos" ]]; then
    roots=("$HOME/Library/Application Support/Firefox")
  else
    roots=(
      "$HOME/.config/mozilla/firefox"
      "$HOME/.mozilla/firefox"
      "$HOME/.var/app/org.mozilla.firefox/config/mozilla/firefox"
      "$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox"
    )
  fi

  local root ini section line rel_path candidate found_any
  for root in "${roots[@]}"; do
    ini="$root/profiles.ini"
    [[ -r "$ini" ]] || continue

    found_any=false
    section=""
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line%$'\r'}"
      if [[ "$line" == \[*\] ]]; then
        section="$line"
        continue
      fi
      if [[ "$section" == \[Install*\] && "$line" == Default=* ]]; then
        rel_path="${line#Default=}"
        if [[ "$rel_path" == /* ]]; then
          candidate="$rel_path"
        else
          candidate="$root/$rel_path"
        fi
        if [[ -d "$candidate" ]]; then
          printf '%s\n' "$candidate"
          found_any=true
        fi
      fi
    done <"$ini"

    if [[ "$found_any" == true ]]; then
      continue
    fi

    for candidate in "$root"/*.default-release "$root"/*.default "$root"/Profiles/*.default-release "$root"/Profiles/*.default; do
      if [[ -d "$candidate" ]]; then
        printf '%s\n' "$candidate"
        break
      fi
    done
  done
}

auto_rules_outdated() {
  local src="$ROOT/browser/tabgroups_rules.json"
  local converter="$ROOT/browser/convert_tabgroups.py"
  local dest="$ROOT/browser/auto_tab_groups_rules.json"
  [[ -r "$src" && -r "$converter" ]] || return 1
  command -v python3 >/dev/null 2>&1 || return 1
  ! python3 "$converter" --check "$src" "$dest" >/dev/null 2>&1
}

generate_auto_rules() {
  local src="$ROOT/browser/tabgroups_rules.json"
  local converter="$ROOT/browser/convert_tabgroups.py"
  local dest="$ROOT/browser/auto_tab_groups_rules.json"

  if [[ ! -r "$src" || ! -r "$converter" ]]; then
    status_line "SKIP" "Auto Tab Groups rules" "converter or source rules missing"
    return
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    status_line "WARN" "Auto Tab Groups rules" "python3 not found; using the committed file as-is"
    return
  fi

  if [[ "$DRY_RUN" == true ]]; then
    if auto_rules_outdated; then
      status_line "PLAN" "Auto Tab Groups rules" "would regenerate $dest from $src"
    else
      status_line "OK" "Auto Tab Groups rules" "generated file is up to date"
    fi
    return
  fi

  # The converter preserves timestamps and only rewrites when rule content
  # actually changes, so this stays a no-op on normal setup runs.
  python3 "$converter" "$src" "$dest" >/dev/null
}

ensure_firefox_user_js() {
  local src="$ROOT/browser/firefox/user.js"
  [[ -r "$src" ]] || return

  local profile_dir found=false
  while IFS= read -r profile_dir; do
    [[ -n "$profile_dir" ]] || continue
    found=true
    link_or_copy "$src" "$profile_dir/user.js"
  done < <(find_firefox_profile_dirs | awk '!seen[$0]++')

  if [[ "$found" == false ]]; then
    status_line "SKIP" "Firefox user.js" "no Firefox profile found"
  fi
}

setup_module() {
  link_or_copy "$ROOT/browser/tabgroups_rules.json" "$HOME/.config/tabgroups_rules.json"
  generate_auto_rules
  if [[ -r "$ROOT/browser/auto_tab_groups_rules.json" ]]; then
    link_or_copy "$ROOT/browser/auto_tab_groups_rules.json" "$HOME/.config/auto_tab_groups_rules.json"
  fi
  ensure_firefox_user_js
}

check_module() {
  local auto_rules="$ROOT/browser/auto_tab_groups_rules.json"

  check_path "$ROOT/browser/tabgroups_rules.json" "Tab Groups rules (source)"
  check_path "$HOME/.config/tabgroups_rules.json" "Tab Groups rules (Chrome)"

  if [[ -r "$auto_rules" ]]; then
    if ! command -v python3 >/dev/null 2>&1; then
      status_line "WARN" "Auto Tab Groups rules (Firefox)" "python3 not found; cannot verify generated file"
    elif auto_rules_outdated; then
      status_line "MISS" "Auto Tab Groups rules (Firefox)" "generated file is out of date (run ./browser/setup.sh or ./setup.sh)"
    else
      status_line "OK" "Auto Tab Groups rules (Firefox)" "$auto_rules"
    fi
  else
    status_line "MISS" "Auto Tab Groups rules (Firefox)" "generated file missing"
  fi
  check_path "$HOME/.config/auto_tab_groups_rules.json" "Auto Tab Groups rules (linked)"

  local ff_profile ff_found=false
  while IFS= read -r ff_profile; do
    [[ -n "$ff_profile" ]] || continue
    ff_found=true
    check_path "$ff_profile/user.js" "Firefox user.js"
  done < <(find_firefox_profile_dirs | awk '!seen[$0]++')
  if [[ "$ff_found" == false ]]; then
    status_line "SKIP" "Firefox user.js" "no Firefox profile found"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  # shellcheck source=../lib/common.sh
  source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"
  run_standalone_module "$@"
fi
