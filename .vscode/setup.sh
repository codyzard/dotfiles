#!/usr/bin/env bash
set -euo pipefail

vscode_dest() {
  if [[ "$OS" == "macos" ]]; then
    echo "$HOME/Library/Application Support/Code/User/settings.json"
  else
    echo "${XDG_CONFIG_HOME:-$HOME/.config}/Code/User/settings.json"
  fi
}

install_rscode_linux() (
  local package_type package_dir package
  if command -v dnf >/dev/null 2>&1; then
    package_type=rpm
  elif command -v apt-get >/dev/null 2>&1; then
    package_type=deb
  else
    status_line "SKIP" "RSCode" "install manually on systems without dnf or apt-get"
    return 0
  fi

  if ! command -v python3 >/dev/null 2>&1; then
    status_line "FAIL" "RSCode" "Python 3.9 or newer is required for the package download"
    return 1
  fi
  package_dir="$(mktemp -d)"
  package="$package_dir/rscode.$package_type"
  trap 'rm -f "$package"; rmdir "$package_dir"' EXIT
  status_line "ACTION" "RSCode" "downloading and checking the latest Linux $package_type"
  python3 "$ROOT/.vscode/download-rscode.py" "$package" "$package_type"
  if [[ "$package_type" == rpm ]]; then
    run_sudo dnf install -y "$package"
  else
    run_sudo apt-get install -y "$package"
  fi
)

missing_rscode_extensions() {
  local installed
  if ! installed="$(rscode --list-extensions)"; then
    status_line "FAIL" "RSCode" "could not list installed extensions" >&2
    return 1
  fi
  awk 'NR == FNR { installed[tolower($0)] = 1; next }
       NF && !installed[tolower($0)] { print; installed[tolower($0)] = 1 }' \
    - "$ROOT/.vscode/extensions.txt" <<< "$installed"
}

restore_rscode_extensions() {
  local missing extension
  missing="$(missing_rscode_extensions)" || return 1
  if [[ -n "$missing" && "$CHECK_ONLY" != true ]]; then
    while IFS= read -r extension; do
      status_line "ACTION" "RSCode" "installing $extension"
      if ! rscode --install-extension "$extension" </dev/null; then
        status_line "WARN" "RSCode" "install command failed for $extension"
      fi
    done <<< "$missing"
    missing="$(missing_rscode_extensions)" || return 1
  fi

  if [[ -z "$missing" ]]; then
    status_line "OK" "RSCode extensions" "all listed extensions installed"
  elif [[ "$CHECK_ONLY" == true ]]; then
    status_line "MISS" "RSCode extensions" "$missing"
  else
    status_line "FAIL" "RSCode extensions still missing" "$missing"
    return 1
  fi
}

setup_module() {
  link_or_copy "$ROOT/.vscode/settings.json" "$(vscode_dest)"
  if [[ "$INSTALL_MISSING" == true ]] && ! command -v rscode >/dev/null 2>&1; then
    case "$OS" in
      linux) install_rscode_linux ;;
      macos) pkg_install "RSCode" "--cask rscode" "-" "-" ;;
    esac
  fi
  if ! command -v rscode >/dev/null 2>&1; then
    status_line "SKIP" "RSCode" "run ./setup.sh --only .vscode --install-missing"
    return 0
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
  check_cmd "rscode" "RSCode (optional)"
  if command -v rscode >/dev/null 2>&1; then
    check_path "$HOME/.rscode/User/settings.json" "RSCode settings.json"
    restore_rscode_extensions
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/common.sh"
  run_standalone_module "$@"
fi
