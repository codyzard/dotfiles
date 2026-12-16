#!/usr/bin/env bash
set -euo pipefail

# List up to three missing Brewfile entries as "a, b, c".
bundle_missing_list() {
  { brew bundle check --no-upgrade --file="$1" --verbose 2>&1 || true; } |
    grep -F '→' |
    sed -E 's/^[^→]*→ //; s/ (needs|does not exist).*$//' |
    head -n 3 |
    tr '\n' ' ' |
    sed -E 's/ +$//' || true
}

ensure_brewfile() {
  local brewfile="$ROOT/macos/Brewfile"

  if [[ ! -r "$brewfile" ]]; then
    status_line "FAIL" "macOS Brewfile" "missing $brewfile"
    return
  fi
  if ! command -v brew >/dev/null 2>&1; then
    status_line "WARN" "Homebrew" "not installed; install from https://brew.sh"
    return
  fi

  # --dry-run stays free of side effects (brew writes to ~/Library/Caches), so it
  # reports what the real run would do instead of checking the Brewfile.
  if [[ "$DRY_RUN" == true ]]; then
    if [[ "$INSTALL_MISSING" == true ]]; then
      status_line "PLAN" "Homebrew bundle" "would install missing entries from $brewfile"
    else
      status_line "PLAN" "Homebrew bundle" "would only report missing entries from $brewfile (add --install-missing to install)"
    fi
    return
  fi

  if brew bundle check --no-upgrade --file="$brewfile" >/dev/null 2>&1; then
    status_line "OK" "Homebrew bundle" "all Brewfile entries installed"
    return
  fi

  if [[ "$INSTALL_MISSING" != true ]]; then
    local missing
    missing="$(bundle_missing_list "$brewfile")"
    status_line "MISS" "Homebrew bundle" "missing: ${missing:-unknown entries} (run ./setup.sh --only macos --install-missing)"
    return
  fi

  status_line "ACTION" "Homebrew bundle" "installing from $brewfile"
  if brew bundle install --no-upgrade --file="$brewfile"; then
    status_line "OK" "Homebrew bundle" "installed from $brewfile"
  else
    status_line "FAIL" "Homebrew bundle" "brew bundle install failed"
  fi
}

setup_module() {
  if [[ "$OS" != "macos" ]]; then
    status_line "SKIP" "macOS defaults & Homebrew bundle" "macos only"
    return
  fi

  # shellcheck source=defaults.sh
  source "$ROOT/macos/defaults.sh"
  ensure_brewfile
  apply_defaults
}

check_module() {
  if [[ "$OS" != "macos" ]]; then
    status_line "SKIP" "macOS defaults & Homebrew bundle" "macos only"
    return
  fi

  local brewfile="$ROOT/macos/Brewfile"

  check_path "$brewfile" "macOS Brewfile"
  check_cmd "brew"

  if command -v brew >/dev/null 2>&1; then
    if brew bundle check --no-upgrade --file="$brewfile" >/dev/null 2>&1; then
      status_line "OK" "Homebrew bundle" "all Brewfile entries installed"
    else
      local missing
      missing="$(bundle_missing_list "$brewfile")"
      status_line "MISS" "Homebrew bundle" "missing: ${missing:-unknown entries} (run ./setup.sh --only macos --install-missing)"
    fi
  fi

  # shellcheck source=defaults.sh
  source "$ROOT/macos/defaults.sh"
  check_defaults
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  # shellcheck source=../lib/common.sh
  source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"
  run_standalone_module "$@"
fi
