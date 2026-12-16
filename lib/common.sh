#!/usr/bin/env bash
# Shared helpers for root setup.sh orchestrator and colocated <app>/setup.sh modules.

if [[ -n "${DOTFILES_COMMON_LOADED:-}" ]]; then
  return 0 2>/dev/null || true
fi
DOTFILES_COMMON_LOADED=1

ROOT="${ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
MODE="${MODE:-symlink}"
CHECK_ONLY="${CHECK_ONLY:-false}"
INSTALL_MISSING="${INSTALL_MISSING:-false}"
DRY_RUN="${DRY_RUN:-false}"

UNAME_S=$(uname -s 2>/dev/null || echo "unknown")
case "$UNAME_S" in
  Darwin) OS="macos" ;;
  Linux) OS="linux" ;;
  *) OS="other" ;;
esac

# Status counters shared by every sourced module (macOS ships bash 3.2: no associative arrays).
COUNT_OK=0
COUNT_MISS=0
COUNT_WARN=0
COUNT_FAIL=0
COUNT_SKIP=0
COUNT_ACTION=0
COUNT_INFO=0
COUNT_PLAN=0

status_line() {
  local state="$1" label="$2" detail="${3:-}"

  case "$state" in
    OK) COUNT_OK=$((COUNT_OK + 1)) ;;
    MISS) COUNT_MISS=$((COUNT_MISS + 1)) ;;
    WARN) COUNT_WARN=$((COUNT_WARN + 1)) ;;
    FAIL) COUNT_FAIL=$((COUNT_FAIL + 1)) ;;
    SKIP) COUNT_SKIP=$((COUNT_SKIP + 1)) ;;
    ACTION) COUNT_ACTION=$((COUNT_ACTION + 1)) ;;
    PLAN) COUNT_PLAN=$((COUNT_PLAN + 1)) ;;
    *) COUNT_INFO=$((COUNT_INFO + 1)) ;;
  esac

  if [[ -n "$detail" ]]; then
    printf "[%s] %s - %s\n" "$state" "$label" "$detail"
  else
    printf "[%s] %s\n" "$state" "$label"
  fi
}

# Print a run summary. Returns 1 when something needs attention, so callers can
# do: print_summary || exit 1
print_summary() {
  local problems=$((COUNT_MISS + COUNT_FAIL))

  printf '\n== Summary ==\n'
  printf 'ok=%d missing=%d warnings=%d failed=%d skipped=%d actions=%d planned=%d\n' \
    "$COUNT_OK" "$COUNT_MISS" "$COUNT_WARN" "$COUNT_FAIL" "$COUNT_SKIP" "$COUNT_ACTION" "$COUNT_PLAN"

  if [[ "$problems" -gt 0 ]]; then
    printf 'Result: %d item(s) need attention\n' "$problems"
    return 1
  fi

  printf 'Result: all good\n'
  return 0
}

run_sudo() {
  if [[ "$DRY_RUN" == true ]]; then
    status_line "PLAN" "sudo $*" "dry run; command not executed"
    return 0
  fi
  if [[ -t 0 ]]; then
    sudo "$@"
  else
    sudo -n "$@"
  fi
}

# Install a package using the available OS package manager.
# Pass "-" to skip a package manager; prefix brew_pkg with "--cask " for casks.
pkg_install() {
  local label="$1" brew_pkg="$2" dnf_pkg="$3" apt_pkg="$4"

  if [[ "$DRY_RUN" == true ]]; then
    status_line "PLAN" "$label" "would install (brew: $brew_pkg, dnf: $dnf_pkg, apt: $apt_pkg)"
    return 0
  fi

  if [[ "$OS" == "macos" && "$brew_pkg" != "-" ]] && command -v brew >/dev/null 2>&1; then
    status_line "ACTION" "$label" "installing via Homebrew ($brew_pkg)"
    # shellcheck disable=SC2086
    if brew install $brew_pkg >/dev/null 2>&1; then
      status_line "OK" "$label" "installed via Homebrew"
      return 0
    fi
    status_line "FAIL" "$label" "Homebrew install failed"
    return 1
  fi

  if [[ "$dnf_pkg" != "-" ]] && command -v dnf >/dev/null 2>&1; then
    status_line "ACTION" "$label" "installing via dnf ($dnf_pkg)"
    if run_sudo dnf install -y "$dnf_pkg"; then
      status_line "OK" "$label" "installed via dnf"
      return 0
    fi
    status_line "FAIL" "$label" "dnf install failed"
    return 1
  fi

  if [[ "$apt_pkg" != "-" ]] && command -v apt-get >/dev/null 2>&1; then
    status_line "ACTION" "$label" "installing via apt-get ($apt_pkg)"
    if run_sudo apt-get update -y && run_sudo apt-get install -y "$apt_pkg"; then
      status_line "OK" "$label" "installed via apt-get"
      return 0
    fi
    status_line "FAIL" "$label" "apt-get install failed"
    return 1
  fi

  return 1
}

link_or_copy() {
  local src="$1" dest="$2"
  local dest_dir tmp backup=""

  # Idempotent: skip if already symlinked to src (avoids .bak clutter on re-runs)
  if [[ "$MODE" == "symlink" && "$(readlink "$dest" 2>/dev/null || true)" == "$src" ]]; then
    echo "Already linked: $dest"
    return 0
  fi
  if [[ "$MODE" == "copy" && -f "$dest" ]] && cmp -s "$src" "$dest"; then
    echo "Already copied: $dest"
    return 0
  fi

  if [[ "$DRY_RUN" == true ]]; then
    if [[ "$MODE" == "copy" ]]; then
      status_line "PLAN" "$dest" "would copy from $src"
    else
      status_line "PLAN" "$dest" "would link to $src"
    fi
    return 0
  fi

  if [[ ! -e "$src" ]]; then
    status_line "FAIL" "$dest" "source $src is missing"
    return 0
  fi

  dest_dir="$(dirname "$dest")"
  if ! mkdir -p "$dest_dir"; then
    status_line "FAIL" "$dest" "could not create $dest_dir"
    return 0
  fi

  # Build the new entry next to the destination first, so a failed link/copy can
  # never leave the user without a working config.
  tmp="$dest.tmp.$$"
  rm -f "$tmp"
  if [[ "$MODE" == "copy" ]]; then
    if ! cp -R "$src" "$tmp"; then
      rm -f "$tmp"
      status_line "FAIL" "$dest" "copy failed; the existing config was left untouched"
      return 0
    fi
  else
    if ! ln -s "$src" "$tmp"; then
      rm -f "$tmp"
      status_line "FAIL" "$dest" "symlink creation failed; the existing config was left untouched"
      return 0
    fi
  fi

  if [[ -e "$dest" || -L "$dest" ]]; then
    backup="${dest}.bak.$(date +%s)"
    if ! mv "$dest" "$backup"; then
      rm -f "$tmp"
      status_line "FAIL" "$dest" "could not back up the existing config"
      return 0
    fi
    echo "Backed up $dest -> $backup"
  fi

  if ! mv "$tmp" "$dest"; then
    if [[ -n "$backup" ]]; then
      mv "$backup" "$dest" 2>/dev/null || true
    fi
    rm -f "$tmp"
    status_line "FAIL" "$dest" "could not move the new config into place"
    return 0
  fi

  if [[ "$MODE" == "copy" ]]; then
    echo "Copied $src -> $dest"
  else
    echo "Linked $src -> $dest"
  fi
  return 0
}

check_cmd() {
  local cmd="$1" label="${2:-$1}" optional="${3:-false}"
  if command -v "$cmd" >/dev/null 2>&1; then
    status_line "OK" "$label" "$(command -v "$cmd")"
  elif [[ "$OS" == "macos" && "$cmd" == "ghostty" && -d "/Applications/Ghostty.app" ]]; then
    status_line "OK" "$label" "/Applications/Ghostty.app"
  elif [[ "$OS" == "macos" && "$cmd" == "wezterm" && -d "/Applications/WezTerm.app" ]]; then
    status_line "OK" "$label" "/Applications/WezTerm.app"
  elif [[ "$optional" == true ]]; then
    status_line "SKIP" "$label" "not installed (optional)"
  else
    status_line "MISS" "$label" "not found"
  fi
}

check_path() {
  local path="$1" label="${2:-$1}" optional="${3:-false}"
  if [[ -e "$path" ]]; then
    status_line "OK" "$label" "$path"
  elif [[ "$optional" == true ]]; then
    status_line "SKIP" "$label" "missing (optional)"
  else
    status_line "MISS" "$label" "missing"
  fi
}

check_font() {
  local font_name="$1" dir found
  if [[ "$OS" == "macos" ]]; then
    for dir in "$HOME/Library/Fonts" "/Library/Fonts"; do
      [[ -d "$dir" ]] || continue
      found="$(find "$dir" -maxdepth 2 -iname "*fira*code*" -print -quit 2>/dev/null || true)"
      if [[ -n "$found" ]]; then
        status_line "OK" "Font $font_name" "$dir"
        return 0
      fi
    done
  else
    if command -v fc-list >/dev/null 2>&1; then
      # Captured instead of piped into `grep -q`: the early exit races with
      # pipefail and can make a present font look missing.
      found="$(fc-list : family 2>/dev/null || true)"
      if grep -qi "$font_name" <<<"$found"; then
        status_line "OK" "Font $font_name" "found via fc-list"
        return 0
      fi
    fi
    for dir in "$HOME/.local/share/fonts" "/usr/share/fonts" "/usr/local/share/fonts"; do
      [[ -d "$dir" ]] || continue
      found="$(find "$dir" -maxdepth 3 -iname "*fira*code*" -print -quit 2>/dev/null || true)"
      if [[ -n "$found" ]]; then
        status_line "OK" "Font $font_name" "$dir"
        return 0
      fi
    done
  fi
  status_line "WARN" "Font $font_name" "not found (install recommended)"
  return 1
}

ensure_fira_code() {
  if check_font "Fira Code"; then
    return
  fi
  if [[ "$CHECK_ONLY" == true ]]; then
    return
  fi
  if ! pkg_install "Font Fira Code" "--cask font-fira-code" "fira-code-fonts" "fonts-firacode"; then
    status_line "WARN" "Font Fira Code" "install manually: https://fonts.google.com/specimen/Fira+Code"
  fi
}

install_optional_cli() {
  local cmd="$1" friendly="$2" brew_arg="$3" linux_hint="$4"
  if command -v "$cmd" >/dev/null 2>&1 || [[ "$OS" == "macos" && "$cmd" == "ghostty" && -d "/Applications/Ghostty.app" ]]; then
    return
  fi
  if [[ "$CHECK_ONLY" == true || "$INSTALL_MISSING" != true ]]; then
    return
  fi
  if [[ "$DRY_RUN" == true ]]; then
    status_line "PLAN" "$friendly" "would install (brew: $brew_arg, linux: $linux_hint)"
    return
  fi
  if [[ "$OS" == "macos" ]] && command -v brew >/dev/null 2>&1 && [[ "$brew_arg" != "manual" ]]; then
    status_line "ACTION" "$friendly" "installing via Homebrew"
    # shellcheck disable=SC2086
    if brew install $brew_arg >/dev/null 2>&1; then
      status_line "OK" "$friendly" "installed via Homebrew"
      return
    else
      status_line "FAIL" "$friendly" "Homebrew install failed; install manually ($linux_hint)"
      return
    fi
  fi

  # Linux: prefer npm for the Node-based CLIs, then fall back to a manual hint.
  if [[ "$OS" == "linux" ]] && [[ "$linux_hint" == npm\ install\ -g\ * ]] && command -v npm >/dev/null 2>&1; then
    status_line "ACTION" "$friendly" "installing via npm"
    # shellcheck disable=SC2086
    if $linux_hint >/dev/null 2>&1; then
      status_line "OK" "$friendly" "installed via npm"
      return
    fi
    status_line "FAIL" "$friendly" "npm install failed; install manually ($linux_hint)"
    return
  fi

  status_line "INFO" "$friendly" "install manually: $linux_hint"
}

# Allows any colocated <app>/setup.sh to be executed directly as a standalone script.
run_standalone_module() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      --copy) MODE="copy" ;;
      --check) CHECK_ONLY=true ;;
      --install-missing) INSTALL_MISSING=true ;;
      --dry-run) DRY_RUN=true ;;
      --help)
        echo "Usage: $0 [--copy] [--check] [--install-missing] [--dry-run]"
        exit 0
        ;;
      *)
        echo "Unknown option: $arg" >&2
        exit 1
        ;;
    esac
  done

  if [[ "$CHECK_ONLY" == true && "$DRY_RUN" == true ]]; then
    echo "--check and --dry-run are mutually exclusive" >&2
    exit 1
  fi

  if [[ "$CHECK_ONLY" == true ]]; then
    check_module
  else
    setup_module
  fi

  print_summary || exit 1
}
