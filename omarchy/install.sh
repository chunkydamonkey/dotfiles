#!/usr/bin/env bash
# Omarchy config linker.
#
# Does not replace Omarchy's ~/.bashrc, tmux config, or terminal configs.
# Appends a marked source block and a git include. Links nvim only with --nvim.
# Re-running is safe. Pass --dry-run to print actions without writing.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dry_run=0
do_nvim=0
begin="# >>> dotfiles omarchy >>>"
end="# <<< dotfiles omarchy <<<"

usage() {
  echo "usage: $0 [--dry-run] [--nvim]" >&2
  exit 2
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    -n|--dry-run) dry_run=1; shift ;;
    --nvim) do_nvim=1; shift ;;
    -h|--help) usage ;;
    *) usage ;;
  esac
done

say() { printf '%s\n' "$*"; }
run() {
  if [ "$dry_run" -eq 1 ]; then
    say "  DRY-RUN> $*"
  else
    eval "$@"
  fi
}

# upsert_block <file> <block-file>
# Insert or replace the marked region. The block file includes the markers.
upsert_block() {
  local file="$1" block_file="$2" tmp
  if [ ! -e "$file" ]; then
    if [ "$dry_run" -eq 1 ]; then
      say "  DRY-RUN> create $file with dotfiles omarchy block"
      return 0
    fi
    mkdir -p "$(dirname "$file")"
    cp "$block_file" "$file"
    say "create $file"
    return 0
  fi
  if grep -qF "$begin" "$file"; then
    if [ "$dry_run" -eq 1 ]; then
      say "  DRY-RUN> refresh dotfiles omarchy block in $file"
      return 0
    fi
    tmp="$(mktemp)"
    awk -v begin="$begin" -v end="$end" -v block_file="$block_file" '
      $0 == begin {
        while ((getline line < block_file) > 0) print line
        close(block_file)
        skip = 1
        next
      }
      skip && $0 == end { skip = 0; next }
      skip { next }
      { print }
    ' "$file" >"$tmp"
    mv "$tmp" "$file"
    say "refresh $file"
    return 0
  fi
  if [ "$dry_run" -eq 1 ]; then
    say "  DRY-RUN> append dotfiles omarchy block to $file"
    return 0
  fi
  printf '\n' >>"$file"
  cat "$block_file" >>"$file"
  say "append $file"
}

link_one() {
  local src="$1" dst="$2" current backup
  if [ ! -e "$src" ]; then
    say "SKIP  $dst  (source missing: $src)"
    return 0
  fi
  if [ -L "$dst" ]; then
    current="$(readlink "$dst")"
    if [ "$current" = "$src" ]; then
      say "ok    $dst  ->  $src"
      return 0
    fi
    say "relink $dst  (was -> $current)"
    run "rm -f \"$dst\""
    run "ln -s \"$src\" \"$dst\""
    return 0
  fi
  if [ -e "$dst" ]; then
    backup="$dst.pre-dotfiles.$(date +%Y%m%d-%H%M%S)"
    say "backup $dst  ->  $backup"
    run "mv \"$dst\" \"$backup\""
    run "ln -s \"$src\" \"$dst\""
    return 0
  fi
  run "mkdir -p \"$(dirname "$dst")\""
  run "ln -s \"$src\" \"$dst\""
  say "link  $dst  ->  $src"
}

snippet="$repo/shell/omarchy.bash"
git_extra="$repo/shell/gitconfig.omarchy"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

say "== Omarchy shell snippet =="
cat >"$work/bashrc.block" <<EOF
$begin
# Personal shell habits from ~/dotfiles. Re-run omarchy/install.sh to refresh.
[ -f "$snippet" ] && . "$snippet"
$end
EOF
upsert_block "$HOME/.bashrc" "$work/bashrc.block"

if ! command -v git-lfs >/dev/null 2>&1; then
  say "warn  git-lfs is not installed; shell/gitconfig.omarchy marks the LFS filter required"
fi

say "== Omarchy git include =="
cat >"$work/git.block" <<EOF
$begin
[include]
	path = $git_extra
$end
EOF
if [ ! -e "$HOME/.config/git/config" ] && [ "$dry_run" -eq 0 ]; then
  mkdir -p "$HOME/.config/git"
fi
upsert_block "$HOME/.config/git/config" "$work/git.block"

say "== nvim =="
if [ "$do_nvim" -eq 1 ]; then
  link_one "$repo/nvim" "$HOME/.config/nvim"
else
  say "skip  ~/.config/nvim (pass --nvim to replace LazyVim with the repo config)"
fi

say "skip  tmux (Omarchy keeps ~/.config/tmux/tmux.conf)"

say "== hyprland =="
if [ "$dry_run" -eq 0 ]; then
  mkdir -p "$HOME/.config/hypr"
fi
link_one "$repo/omarchy/hypr/bindings.lua" "$HOME/.config/hypr/bindings.lua"
link_one "$repo/omarchy/hypr/input.lua" "$HOME/.config/hypr/input.lua"

say "== omarchy shell =="
# Workspace buttons with an icon per window and an underline on the focused one.
workspaces_id="chuche.workspaces"
if [ "$dry_run" -eq 0 ]; then
  mkdir -p "$HOME/.config/omarchy/plugins"
fi
workspaces_src="$repo/omarchy/shell/plugins/$workspaces_id"
workspaces_dst="$HOME/.config/omarchy/plugins/$workspaces_id"
# A running shell keeps the widget it loaded and does not reload a linked
# plugin, so it is restarted below whenever the link or the bar changes.
shell_changed=0
if [ "$(readlink "$workspaces_dst" 2>/dev/null)" != "$workspaces_src" ]; then
  shell_changed=1
fi
# A backup left in the plugins folder would load as a second copy of the
# plugin, so an existing real folder is moved out of it first.
if [ -d "$workspaces_dst" ] && [ ! -L "$workspaces_dst" ]; then
  workspaces_backup="$HOME/.config/omarchy/plugins-backup/$workspaces_id.pre-dotfiles.$(date +%Y%m%d-%H%M%S)"
  say "backup $workspaces_dst  ->  $workspaces_backup"
  run "mkdir -p \"$(dirname "$workspaces_backup")\""
  run "mv \"$workspaces_dst\" \"$workspaces_backup\""
fi
if [ "$dry_run" -eq 1 ] && [ -d "$workspaces_dst" ] && [ ! -L "$workspaces_dst" ]; then
  say "  DRY-RUN> ln -s \"$workspaces_src\" \"$workspaces_dst\""
else
  link_one "$workspaces_src" "$workspaces_dst"
fi
shell_json="$HOME/.config/omarchy/shell.json"
if [ -f "$shell_json" ] && grep -qF "\"$workspaces_id\"" "$shell_json"; then
  say "ok    bar uses $workspaces_id"
elif [ "$dry_run" -eq 1 ]; then
  say "  DRY-RUN> omarchy plugin enable $workspaces_id"
elif omarchy-shell shell rescanPlugins >/dev/null 2>&1 && omarchy plugin enable "$workspaces_id" >/dev/null 2>&1; then
  say "set   bar uses $workspaces_id"
  shell_changed=1
else
  say "warn  could not switch the bar; once the shell runs: omarchy plugin enable $workspaces_id"
fi
clock_format="dddd yyyy-MM-dd h:mm AP"
current_clock_format="$(omarchy bar get omarchy.clock format 2>/dev/null || true)"
if [ "$current_clock_format" = "$clock_format" ]; then
  say "ok    clock format is \"$clock_format\""
elif [ "$dry_run" -eq 1 ]; then
  say "  DRY-RUN> omarchy bar set omarchy.clock format \"$clock_format\""
elif omarchy bar set omarchy.clock format "$clock_format" >/dev/null 2>&1; then
  say "set   clock format to \"$clock_format\""
else
  say "warn  could not set clock format; once the shell runs: omarchy bar set omarchy.clock format \"$clock_format\""
fi
bar_background="none"
current_bar_background="$(omarchy bar background 2>/dev/null || true)"
if [ "$current_bar_background" = "$bar_background" ]; then
  say "ok    bar background is $bar_background"
elif [ "$dry_run" -eq 1 ]; then
  say "  DRY-RUN> omarchy bar background $bar_background"
elif omarchy bar background "$bar_background" >/dev/null 2>&1; then
  say "set   bar background to $bar_background"
else
  say "warn  could not set bar background; once the shell runs: omarchy bar background $bar_background"
fi
elsewhen_cities='[{"name":"Sydney","zone":"Australia/Sydney"},{"name":"Los Angeles","zone":"America/Los_Angeles"},{"name":"New York","zone":"America/New_York"},{"name":"London","zone":"Europe/London"},{"name":"Dubai","zone":"Asia/Dubai"}]'
current_elsewhen_cities="$(omarchy bar get omarchy.elsewhen cities 2>/dev/null | jq -cS . 2>/dev/null || true)"
if [ "$current_elsewhen_cities" = "$elsewhen_cities" ]; then
  say "ok    elsewhen cities are set"
elif [ "$dry_run" -eq 1 ]; then
  say "  DRY-RUN> omarchy bar set omarchy.elsewhen cities '$elsewhen_cities' --json"
elif omarchy bar set omarchy.elsewhen cities "$elsewhen_cities" --json >/dev/null 2>&1; then
  say "set   elsewhen cities"
else
  say "warn  could not set elsewhen cities; once the shell runs: omarchy bar set omarchy.elsewhen cities '$elsewhen_cities' --json"
fi
# A shell started before the widget's files last changed (a git pull, an
# edit) is still running the old widget.
shell_pid="$(pgrep -o -x quickshell 2>/dev/null || true)"
if [ "$shell_changed" -eq 0 ] && [ -n "$shell_pid" ] && [ -d "$workspaces_src" ]; then
  shell_started="$(date -d "$(ps -o lstart= -p "$shell_pid")" +%s 2>/dev/null || echo 0)"
  widget_changed="$(find "$workspaces_src" -type f -printf '%T@\n' | sort -n | tail -n 1 | cut -d. -f1)"
  if [ "${widget_changed:-0}" -gt "$shell_started" ]; then
    shell_changed=1
  fi
fi
if [ "$shell_changed" -eq 0 ]; then
  say "ok    shell already running $workspaces_id"
elif [ "$dry_run" -eq 1 ]; then
  say "  DRY-RUN> omarchy restart shell"
elif omarchy restart shell >/dev/null 2>&1; then
  say "restart omarchy shell (loads $workspaces_id)"
else
  say "warn  could not restart the shell; run: omarchy restart shell"
fi

say "== agent rules =="
# One rules file for every coding agent: Claude Code, Grok, Codex.
for dir in .claude .grok/rules .codex; do
  if [ "$dry_run" -eq 0 ]; then mkdir -p "$HOME/$dir"; fi
done
link_one "$repo/agents/AGENTS.md" "$HOME/.claude/CLAUDE.md"
link_one "$repo/agents/AGENTS.md" "$HOME/.grok/rules/AGENTS.md"
link_one "$repo/agents/AGENTS.md" "$HOME/.codex/AGENTS.md"

say "== wezterm =="
link_one "$repo/wezterm" "$HOME/.config/wezterm"
if [ "$dry_run" -eq 0 ]; then
  mkdir -p "$HOME/.local/share/applications"
fi
link_one "$repo/omarchy/org.wezfurlong.wezterm.desktop" \
  "$HOME/.local/share/applications/org.wezfurlong.wezterm.desktop"
desktop_id="org.wezfurlong.wezterm.desktop"
list="$HOME/.config/xdg-terminals.list"
first=""
if [ -f "$list" ]; then
  first="$(awk 'NF && $1 !~ /^#/ { print; exit }' "$list")"
fi
if [ "$first" = "$desktop_id" ]; then
  say "ok    $list starts with $desktop_id"
else
  if [ "$dry_run" -eq 1 ]; then
    say "  DRY-RUN> write $list with $desktop_id first"
  else
    cat >"$list" <<EOF
# Terminal emulator preference order for xdg-terminal-exec
# Written by omarchy/install.sh. The first found and valid terminal is used.
$desktop_id
EOF
    say "write $list"
    rm -f "${XDG_CACHE_HOME:-$HOME/.cache}/xdg-terminal-exec"
  fi
fi

say "== browser =="
browser_id="google-chrome.desktop"
current_browser="$(env -u BROWSER XDG_CURRENT_DESKTOP= xdg-settings get default-web-browser 2>/dev/null || true)"
if [ "$current_browser" = "$browser_id" ]; then
  say "ok    default browser is $browser_id"
else
  if [ "$dry_run" -eq 1 ]; then
    say "  DRY-RUN> set default browser to $browser_id"
  else
    if command -v xdg-settings >/dev/null 2>&1; then
      env -u BROWSER XDG_CURRENT_DESKTOP= xdg-settings set default-web-browser "$browser_id"
      say "set   default browser to $browser_id"
    fi
  fi
fi

say ""
if [ "$dry_run" -eq 1 ]; then
  say "Dry run complete — no changes made."
else
  say "Done. Open a new terminal so the shell snippet loads."
fi
