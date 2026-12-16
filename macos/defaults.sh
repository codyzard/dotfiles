#!/usr/bin/env bash
# macOS system defaults, captured from a working machine.
#
# Only settings that differ from stock macOS (or that this workflow depends on)
# are listed, so applying them is idempotent and free of opinionated magic.
# Each entry is: domain|key|type|value
#
# Sourced by macos/setup.sh; also usable directly:
#   source macos/defaults.sh && apply_defaults

MACOS_DEFAULTS=(
  # Fast key repeat (stock macOS is noticeably slower when navigating CLI/editors)
  "NSGlobalDomain|KeyRepeat|int|2"
  "NSGlobalDomain|InitialKeyRepeat|int|15"

  # Dock sizing with magnification
  "com.apple.dock|tilesize|int|40"
  "com.apple.dock|magnification|bool|true"
  "com.apple.dock|largesize|int|55"

  # Screenshots: instant area capture straight to the clipboard
  "com.apple.screencapture|target|string|clipboard"
  "com.apple.screencapture|showsCursor|bool|true"
  "com.apple.screencapture|style|string|selection"

  # Trackpad: tap to click
  "com.apple.AppleMultitouchTrackpad|Clicking|bool|true"
)

# Convert the human-readable value into what `defaults read` prints back.
defaults_expected() {
  local type="$1" value="$2"
  case "$type" in
    bool)
      if [[ "$value" == "true" || "$value" == "1" ]]; then
        echo "1"
      else
        echo "0"
      fi
      ;;
    *) echo "$value" ;;
  esac
}

defaults_current() {
  defaults read "$1" "$2" 2>/dev/null || true
}

apply_defaults() {
  if ! command -v defaults >/dev/null 2>&1; then
    status_line "SKIP" "macOS defaults" "defaults command not available"
    return
  fi

  local spec domain key type value current expected changed=false failed=false
  for spec in "${MACOS_DEFAULTS[@]}"; do
    IFS='|' read -r domain key type value <<<"$spec"
    current="$(defaults_current "$domain" "$key")"
    expected="$(defaults_expected "$type" "$value")"
    if [[ "$current" == "$expected" ]]; then
      continue
    fi

    if [[ "$DRY_RUN" == true ]]; then
      status_line "PLAN" "$domain $key" "would set $type to $value (currently ${current:-unset})"
      changed=true
      continue
    fi

    if defaults write "$domain" "$key" "-$type" "$value"; then
      status_line "ACTION" "$domain $key" "set to $value"
      changed=true
    else
      status_line "FAIL" "$domain $key" "could not write default"
      failed=true
    fi
  done

  if [[ "$changed" == true && "$DRY_RUN" != true ]]; then
    # The Dock and Finder cache these preferences in memory.
    killall Dock 2>/dev/null || true
    killall Finder 2>/dev/null || true
  fi

  if [[ "$changed" == false && "$failed" == false ]]; then
    status_line "OK" "macOS defaults" "all ${#MACOS_DEFAULTS[@]} settings already applied"
  fi
}

check_defaults() {
  local spec domain key type value current expected
  for spec in "${MACOS_DEFAULTS[@]}"; do
    IFS='|' read -r domain key type value <<<"$spec"
    current="$(defaults_current "$domain" "$key")"
    expected="$(defaults_expected "$type" "$value")"
    if [[ "$current" == "$expected" ]]; then
      status_line "OK" "macOS default $domain $key" "$value"
    else
      status_line "MISS" "macOS default $domain $key" "expected $value, got ${current:-unset}"
    fi
  done
}
