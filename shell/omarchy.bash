# Personal shell habits for Omarchy.
# Sourced from the bottom of ~/.bashrc by omarchy/install.sh.
# That file stays Omarchy's. Nothing here replaces Starship or Omarchy aliases.

[[ $- != *i* ]] && return

# ── History ──────────────────────────────────────────────────────────────────
HISTSIZE=50000
HISTFILESIZE=100000
HISTCONTROL=erasedups:ignoredups:ignorespace
HISTTIMEFORMAT="%F %T  "
shopt -s histappend
shopt -s cmdhist
shopt -s checkwinsize
shopt -s globstar
shopt -s autocd
shopt -s cdspell

# ── Editor and clipboard ─────────────────────────────────────────────────────
export EDITOR=nvim
export VISUAL=nvim

if command -v wl-copy >/dev/null 2>&1; then
  alias pbcopy='wl-copy'
  alias pbpaste='wl-paste'
fi

# Git shortcuts Omarchy does not already define (g and gcm stay Omarchy's).
alias gs='git status -sb'
alias ga='git add'
alias gaa='git add -A'
alias gc='git commit -v'
alias gpl='git pull --rebase'
alias glog='git log --oneline --graph --decorate --all'
alias gd='git diff'
alias gds='git diff --staged'
alias gco='git checkout'
alias gcb='git checkout -b'
alias grb='git rebase'
alias gst='git stash'
alias gstp='git stash pop'

mkdirg() { mkdir -p "$1" && cd "$1"; }

up() {
  local d
  for ((i = 0; i < ${1:-1}; i++)); do d="../$d"; done
  cd "${d:-.}"
}

extract() {
  local f
  for f in "$@"; do
    if [[ ! -f "$f" ]]; then
      echo "'$f' is not a file"
      continue
    fi
    case "$f" in
      *.tar.bz2 | *.tbz2) tar xvjf "$f" ;;
      *.tar.gz | *.tgz) tar xvzf "$f" ;;
      *.tar.xz) tar xvJf "$f" ;;
      *.tar) tar xvf "$f" ;;
      *.bz2) bunzip2 "$f" ;;
      *.gz) gunzip "$f" ;;
      *.zip) unzip "$f" ;;
      *.7z) 7z x "$f" ;;
      *.rar) unrar x "$f" ;;
      *) echo "Don't know how to extract '$f'" ;;
    esac
  done
}

# ── WezTerm DECSTBM workaround for Bubble Tea v2 / Ultraviolet TUIs ──────────
# WezTerm ignores DECSTBM with an empty trailing parameter (CSI ; r), leaving
# scroll regions stuck after scroll-optimized updates (wezterm/wezterm#8353).
# Wrap interactive agy sessions inside WezTerm through wezterm-decstbm-fix.
# Defined above ssh-add so Ctrl+C on an SSH passphrase prompt still keeps it.
agy() {
  local bin fix arg
  bin="$(type -P agy)" || { command agy "$@"; return; }
  fix="$HOME/.local/bin/wezterm-decstbm-fix"
  if [[ -t 0 && -t 1 && -x "$fix" && -z "${TMUX:-}" && ( -n "${WEZTERM_EXECUTABLE:-}" || "${TERM_PROGRAM:-}" == "WezTerm" ) ]]; then
    case "${1:-}" in
      acp|update|install|help)
        command "$bin" "$@"
        return
        ;;
    esac
    for arg in "$@"; do
      case "$arg" in
        -p|--print|-h|--help|--version)
          command "$bin" "$@"
          return
          ;;
      esac
    done
    "$fix" "$bin" "$@"
  else
    command "$bin" "$@"
  fi
}

# ed25519 only. A missing key must not hang the shell.
_ssh_agent_env="$HOME/.ssh/agent.env"
_ssh_add_keys() {
  local key="$HOME/.ssh/id_ed25519"
  # Only prompt when the agent holds no keys yet, so every new shell does not ask again.
  [[ -f "$key" ]] && { ssh-add -l >/dev/null 2>&1 || ssh-add "$key" 2>/dev/null; }
}
_start_agent() {
  mkdir -p "$HOME/.ssh"
  ssh-agent >"$_ssh_agent_env"
  chmod 600 "$_ssh_agent_env"
  # shellcheck disable=SC1090
  . "$_ssh_agent_env" >/dev/null
  _ssh_add_keys
}
if [[ -f "$_ssh_agent_env" ]]; then
  # shellcheck disable=SC1090
  . "$_ssh_agent_env" >/dev/null
  if ! kill -0 "${SSH_AGENT_PID:-}" 2>/dev/null; then
    _start_agent
  else
    _ssh_add_keys
  fi
else
  _start_agent
fi
unset _ssh_agent_env
