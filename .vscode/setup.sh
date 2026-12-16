#!/usr/bin/env bash
set -euo pipefail

vscode_dest() {
  if [[ "$OS" == "macos" ]]; then
    echo "$HOME/Library/Application Support/Code/User/settings.json"
  else
    echo "${XDG_CONFIG_HOME:-$HOME/.config}/Code/User/settings.json"
  fi
}

# Download and install RSCode on Linux.
# Kept in a subshell so its EXIT trap can clean the temp dir; therefore it
# returns an exit code instead of recording status, because counters and
# status lines updated in a subshell never reach the summary.
download_rscode_linux() (
  local package_type package_dir package

  if command -v dnf >/dev/null 2>&1; then
    package_type=rpm
  elif command -v apt-get >/dev/null 2>&1; then
    package_type=deb
  else
    return 2
  fi

  command -v python3 >/dev/null 2>&1 || return 3

  package_dir="$(mktemp -d)" || return 4
  package="$package_dir/rscode.$package_type"
  trap 'rm -f "$package"; rmdir "$package_dir"' EXIT

  python3 "$ROOT/.vscode/download-rscode.py" "$package" "$package_type" || return 4

  if [[ "$package_type" == rpm ]]; then
    run_sudo dnf install -y "$package" || return 5
  else
    run_sudo apt-get install -y "$package" || return 5
  fi
)

# Install RSCode on Linux and report the result from the parent shell, so the
# counters and the FAIL status survive.
install_rscode_linux() {
  local rc=0

  status_line "ACTION" "RSCode" "downloading and installing the latest Linux package"
  download_rscode_linux || rc=$?

  case "$rc" in
    0) return 0 ;;
    2) status_line "SKIP" "RSCode" "install manually on systems without dnf or apt-get" ;;
    3) status_line "FAIL" "RSCode" "Python 3.9 or newer is required for the package download" ;;
    4) status_line "FAIL" "RSCode" "package download or checksum verification failed" ;;
    *) status_line "FAIL" "RSCode" "package installation failed" ;;
  esac
  return 1
}

install_rscode() {
  case "$OS" in
    linux) install_rscode_linux ;;
    macos) pkg_install "RSCode" "--cask rscode" "-" "-" ;;
    *)
      status_line "SKIP" "RSCode" "install manually on this platform"
      return 0
      ;;
  esac
}

missing_rscode_extensions() {
  local installed
  installed="$(rscode --list-extensions)" || return 1
  awk 'NR == FNR { installed[tolower($0)] = 1; next }
       NF && !installed[tolower($0)] { print; installed[tolower($0)] = 1 }' \
    - "$ROOT/.vscode/extensions.txt" <<<"$installed"
}

restore_rscode_extensions() {
  local missing extension

  # Querying the CLI creates ~/.rscode global storage, so keep --dry-run free of
  # side effects and just report the plan.
  if [[ "$DRY_RUN" == true ]]; then
    status_line "PLAN" "RSCode extensions" "would verify and install missing extensions"
    return 0
  fi

  # Report the failure here (not inside the command substitution) so the counter
  # lives in the parent shell, and return 0 so the run reaches the summary.
  if ! missing="$(missing_rscode_extensions)"; then
    status_line "FAIL" "RSCode" "could not list installed extensions"
    return 0
  fi

  if [[ -n "$missing" && "$CHECK_ONLY" != true ]]; then
    while IFS= read -r extension; do
      status_line "ACTION" "RSCode" "installing $extension"
      if ! rscode --install-extension "$extension" </dev/null; then
        status_line "WARN" "RSCode" "install command failed for $extension"
      fi
    done <<<"$missing"
    if ! missing="$(missing_rscode_extensions)"; then
      status_line "FAIL" "RSCode" "could not re-check installed extensions"
      return 0
    fi
  fi

  if [[ -z "$missing" ]]; then
    status_line "OK" "RSCode extensions" "all listed extensions installed"
  elif [[ "$CHECK_ONLY" == true ]]; then
    status_line "MISS" "RSCode extensions" "$missing"
  else
    status_line "FAIL" "RSCode extensions still missing" "$missing"
  fi
  return 0
}

setup_module() {
  link_or_copy "$ROOT/.vscode/settings.json" "$(vscode_dest)"

  if ! command -v rscode >/dev/null 2>&1; then
    if [[ "$DRY_RUN" == true ]]; then
      if [[ "$INSTALL_MISSING" == true ]]; then
        status_line "PLAN" "RSCode" "would download and install the latest package"
      else
        status_line "SKIP" "RSCode" "run ./setup.sh --only .vscode --install-missing"
      fi
      return 0
    fi
    if [[ "$INSTALL_MISSING" != true ]]; then
      status_line "SKIP" "RSCode" "run ./setup.sh --only .vscode --install-missing"
      return 0
    fi
    # install_rscode records its own [FAIL]/[SKIP]; stop here when it did not
    # work instead of printing a second, misleading hint.
    install_rscode || return 0
  fi

  link_or_copy "$ROOT/.vscode/settings.json" "$HOME/.rscode/User/settings.json"
  restore_rscode_extensions
}

check_module() {
  local dest
  dest="$(vscode_dest)"
  check_path "$(dirname "$dest")" "VS Code user dir"
  check_path "$dest" "VS Code settings.json"
  check_cmd "code"
  check_cmd "rscode" "RSCode (optional)" true
  if command -v rscode >/dev/null 2>&1; then
    check_path "$HOME/.rscode/User/settings.json" "RSCode settings.json"
    restore_rscode_extensions
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  # shellcheck source=../lib/common.sh
  source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"
  run_standalone_module "$@"
fi
