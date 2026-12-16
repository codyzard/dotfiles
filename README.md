# Dotfiles

Personal dotfiles supporting both **macOS** and **Linux** (Fedora `dnf` and Debian/Ubuntu `apt-get`). Each app owns its own colocated `setup.sh`, orchestrated by the root [setup.sh](setup.sh). The module list is selected from the current OS, and OS-specific modules are skipped when run directly on the wrong platform.

## Structure & Modules

| Module | Config / Files | Destination | Platforms |
|---|---|---|---|
| `git/` | `git/.gitconfig`, `git/setup.sh` | `~/.gitconfig` | macOS, Linux |
| `zsh/` | `zsh/.zshrc`, `zsh/my_custom.zsh`, `zsh/work.zsh` *(gitignored)*, `zsh/setup.sh` | `~/.zshrc`, `~/.oh-my-zsh/custom/*` | macOS, Linux |
| `ghostty/` | `ghostty/config`, `ghostty/setup.sh` | `~/.config/ghostty/config` | macOS, Linux |
| `herdr/` | `herdr/config.toml`, `herdr/setup.sh` | `~/.config/herdr/config.toml` | macOS, Linux |
| `wezterm/` | `wezterm/.wezterm.lua`, `wezterm/setup.sh` | `~/.wezterm.lua` | macOS, Linux |
| `aerospace/` | `aerospace/aerospace.toml`, `aerospace/setup.sh` | `~/.config/aerospace/aerospace.toml` | macOS only |
| `browser/` | `browser/tabgroups_rules.json`, `browser/auto_tab_groups_rules.json` *(generated)*, `browser/convert_tabgroups.py`, `browser/firefox/user.js`, `browser/setup.sh` | `~/.config/tabgroups_rules.json`, `~/.config/auto_tab_groups_rules.json`, Firefox profiles | macOS, Linux |
| `gnome/` | `gnome/ghostshot-extension.js`, `gnome/monitors.xml`, `gnome/setup.sh` | GNOME Wayland (Vicinae, GhostShot, power shortcuts, `~/.config/monitors.xml` + GDM `/etc/xdg/monitors.xml`) | Linux only |
| `macos/` | `macos/Brewfile`, `macos/defaults.sh`, `macos/setup.sh` | Homebrew bundle + system `defaults` | macOS only |
| `.vscode/` | `.vscode/settings.json`, `.vscode/extensions.txt`, `.vscode/setup.sh` | macOS: `~/Library/Application Support/Code/User/settings.json`<br>Linux: `~/.config/Code/User/settings.json`<br>RSCode: `~/.rscode/User/settings.json` | macOS, Linux |
| `lib/` | `lib/common.sh` | Shared helpers (`pkg_install`, `link_or_copy`, counters/summary, `--dry-run` support) | macOS, Linux |
| `.github/` | `.github/workflows/ci.yml` | ShellCheck, shfmt, syntax, JSON, and `./setup.sh --check` smoke tests | CI only |

## Usage

1. Clone this repo:
   ```bash
   git clone https://github.com/codyzard/dotfiles.git ~/work/dotfiles
   cd ~/work/dotfiles
   ```
2. (Optional) Create local work-specific aliases/functions (gitignored):
   ```bash
   cp zsh/work.zsh.example zsh/work.zsh
   ```
3. Run checks or setup (full or per-module):
   ```bash
   ./setup.sh                      # run all modules (symlink mode, idempotent)
   ./setup.sh --check              # check environment without modifying anything
   ./setup.sh --dry-run            # print planned changes without applying them
   ./setup.sh --copy               # copy files instead of symlinking
   ./setup.sh --install-missing    # also install/guide optional CLIs (ghostty, claude, codex, gemini, lms)
   ./setup.sh --only zsh           # run a single module (repeatable: --only zsh --only gnome)
   ./setup.sh --list               # list modules for the current OS
   ./setup.sh --list-all           # list modules for every OS
   ./gnome/setup.sh --check        # run any colocated module standalone
   ```
   - Modules are chosen from the current OS (`--list` shows the exact list), so macOS never runs `gnome/` and Linux never runs `aerospace/` or `macos/`.
   - `--check` prints a summary and exits `1` when anything is missing or failed, so it can gate CI or a fresh machine. It never modifies anything, so `--check` and `--dry-run` are mutually exclusive.
   - `--dry-run` reports planned changes and exits `0` unless a check inside it failed; it touches no files at all (no directories, no Homebrew cache, no RSCode storage).
   - Files are replaced atomically: the new link/copy is built next to the destination first, the old file is backed up only after that succeeds, and the backup is restored if the final move fails.
   - Automatically installs `zsh`, Oh My Zsh, and Zsh autocomplete/highlighting plugins (`zsh-autosuggestions`, `zsh-completions`, `zsh-syntax-highlighting`), then sets `zsh` as your default login shell (`chsh -s`).
   - Existing files are backed up with a timestamped `.bak.*` suffix.
   - Missing **Fira Code** font is auto-installed via Homebrew (macOS), `dnf` (Fedora), or `apt-get` (Debian/Ubuntu).

## macOS — `macos/setup.sh`

Skipped on Linux. Two independent pieces:

- **`macos/Brewfile`**: the machine's Homebrew manifest (formulae, casks, taps, `go`/`npm` tools). VS Code extensions are intentionally *not* duplicated here — they live in `.vscode/extensions.txt`.
  - `./setup.sh --only macos --install-missing` installs whatever is missing (`brew bundle install --no-upgrade`).
  - Refresh after installing something by hand: `brew bundle dump --file=macos/Brewfile --force`, then drop any `vscode` lines before committing.
- **`macos/defaults.sh`**: a small, curated list of `defaults` values captured from a working machine (fast key repeat, Dock sizing, screenshot-to-clipboard, tap-to-click). Each entry is `domain|key|type|value`; applying only writes values that differ and restarts Dock/Finder afterwards.
  - `./macos/setup.sh --check` compares the live values and reports drift.

## RSCode

Run `./setup.sh --only .vscode --install-missing` to install RSCode, share settings
with VS Code and restore extensions. With RSCode already on PATH, use
`./setup.sh --only .vscode`.

- macOS uses Homebrew.
- Linux uses Python 3.9+ to download the latest official [RSCode release](https://github.com/rokartur/rscode/releases)
  for x86_64 or ARM64, checks its SHA-256 digest, then installs the package with
  dnf (Fedora) or apt-get (Debian/Ubuntu). The current builds require glibc 2.39+.
  VS Code honors `XDG_CONFIG_HOME`. RSCode uses `~/.rscode/User/settings.json`.

Use `./setup.sh --only .vscode --check` to list missing IDs.
Rerun setup to retry failed installs. For extensions unavailable on Open VSX,
install a compatible VSIX with `rscode --install-extension path/to/extension.vsix`.

To refresh the list after changing extensions, run
`rscode --list-extensions | LC_ALL=C sort -fu > .vscode/extensions.txt`
and review the diff before committing.

Machine-specific settings (for example `window.zoomLevel`, terminal env vars tied
to a specific display) are intentionally not tracked. Because `settings.json` is
symlinked into the editor, changing settings from the VS Code UI writes back to
this repo; use `./setup.sh --only .vscode --copy` if you prefer a detached copy.

## Browser rules — `browser/`

`browser/tabgroups_rules.json` is the hand-edited source (Chrome "Tab Groups"
extension). `browser/auto_tab_groups_rules.json` is **generated** from it by
`browser/convert_tabgroups.py` for Firefox/Chrome "Auto Tab Groups".

- Generation is deterministic: unchanged rules keep their `createdAt`, and the
  file is only rewritten when rule content changes, so setup runs do not dirty
  `git status`.
- `python3 browser/convert_tabgroups.py --check` exits `1` when the committed
  generated file has drifted from the source (CI enforces this).
- `./setup.sh --check` reports the same drift as a `[MISS]` item.

## Linux (Fedora / GNOME Wayland) — `gnome/setup.sh`

Automatically handles on Linux (skipped on macOS):
1. **Vicinae Launcher & Clipboard**:
   - Installs `wl-clipboard` and **Vicinae** (Fedora Copr `scottames/vicinae` or fallback `https://vicinae.com/install`).
   - Enables `systemctl --user enable --now vicinae.service`.
   - Disables GNOME's default `Alt + Space` Window Menu and binds **`Alt + Space`** to `vicinae toggle`.
   - Installs & enables the **Vicinae GNOME Extension** (ID `8594`, required for Clipboard History & Auto-paste on Wayland).
2. **Instant Area Screenshot (GhostShot)**:
   - Installs & enables the **GhostShot** GNOME extension (ID `9786`, `auto-capture@deepan`) with the GNOME 51 / Mutter 51 compatibility patch (`gnome/ghostshot-extension.js`).
   - Binds **`Super + Shift + S`** (and `Print`) to GNOME's native screenshot UI — drag freely across any monitor and release to capture & copy straight to clipboard.
3. **Power Shortcuts**:
   - `Ctrl + Alt + Q` → Suspend, `Ctrl + Alt + L` → Log out.
4. **Display Layout & GDM Login Screen (`monitors.xml`)**:
   - Syncs `gnome/monitors.xml` with `~/.config/monitors.xml` (automatically capturing newer layouts saved by GNOME Settings) and installs it to `/etc/xdg/monitors.xml` so the GDM login screen uses the external monitor layout.

> After first-time GNOME extension installation on Wayland, **log out and log back in**, then run `systemctl --user restart vicinae.service`.

## Development

- CI (`.github/workflows/ci.yml`) runs on Ubuntu and macOS: `bash -n`, ShellCheck,
  `shfmt -d`, Python syntax, JSON validity, generated-rule sync, and `./setup.sh --check`.
  It discovers scripts with `git ls-files '*.sh'`, so hidden module directories
  (`.vscode/setup.sh`) and libraries (`macos/defaults.sh`) are covered too.
- Format shell scripts with `git ls-files -z '*.sh' | xargs -0 shfmt -w -i 2 -ci`.
- Lint with `git ls-files -z '*.sh' | xargs -0 shellcheck -x -S warning`.
- CI pins ShellCheck `v0.12.0` and shfmt `v3.15.0`; install the same versions
  locally so a newer release cannot fail the build with rules you cannot see.
- Do not pipe into `grep -q` under `set -o pipefail`: `grep` exits at the first
  match, the producer gets SIGPIPE and the pipeline reports failure. Capture the
  output first (`grep -q "$pat" <<<"$out"`).
