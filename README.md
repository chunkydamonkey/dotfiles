# dotfiles

Cross-platform personal configs (shell, git, WezTerm) plus a **one-command
setup**. Plain git + bootstrap scripts — works on **Omarchy**, **Ubuntu**,
**WSL2**, and **Windows**.

Scaffolded from Kun Chen's
[`dotfiles-mac-nix`](https://github.com/kunchenguid/dotfiles-mac-nix) / maintained
[`dotfiles`](https://github.com/kunchenguid/dotfiles) (Neovim), then adapted away
from Nix so Windows/WSL2 work natively.

---

## Fresh Omarchy

Install Grok, then tell it:

> Follow https://github.com/chunkydamonkey/dotfiles/blob/main/.grok/skills/setup-env/SKILL.md

Any other agent (Claude Code, Codex): have it follow [`playbooks/omarchy.md`](playbooks/omarchy.md), which lists what to change and how to verify it.

Or run it yourself after a clone:

```bash
git clone https://github.com/chunkydamonkey/dotfiles.git ~/dotfiles
cd ~/dotfiles
./setup.sh
```

`./setup.sh` sees `ID=omarchy` and runs `omarchy/bootstrap.sh`. That installs missing `git`, `github-cli`, `git-lfs`, `wezterm`, and Tailscale, appends a shell snippet and a git include, and makes WezTerm the terminal Super+Return opens. It does **not** replace Omarchy's `~/.bashrc`, tmux config, or LazyVim. Omarchy themes do not recolor WezTerm; it keeps the rose-pine moon settings in `wezterm.lua`.

```bash
./setup.sh --dry-run     # preview
./setup.sh --nvim        # also switch Neovim to this repo's config
./setup.sh --no-skills   # skip the private agent-skills repo
```

If `gh` is not logged in, setup stops before the private repo and tells you to run `gh auth login`.

---

## Fresh Ubuntu (desktop or WSL2)

You're on a new machine. Open Terminal and run:

```bash
# 1. Just enough to clone
sudo apt update && sudo apt install -y git curl

# 2. Clone this repo
git clone https://github.com/chunkydamonkey/dotfiles.git ~/dotfiles
cd ~/dotfiles

# 3. One script — does everything
./setup.sh

# 4. Reload the shell
exec bash -l
```

Optional after that:

```bash
gh auth login    # GitHub login + git credential helper
```

### What `./setup.sh` does

| Step | Action |
|------|--------|
| 1 | `apt update` + `apt upgrade` |
| 2 | **Core** packages from `ubuntu/packages.txt` (always) |
| 3 | **Tailscale** — always on native Ubuntu; skipped on WSL (Windows host installs it) |
| 4 | **Optional** tools — interactive Y/n if missing (`ubuntu/optional.sh`) |
| 5 | Link configs via `install.sh` (shell, git, tmux, nvim, WezTerm) |
| 6 | Prompt for git name/email → `~/.gitconfig.local` if missing |
| 7 | **SSH key for this machine** — generate if missing; offer `gh` upload |
| 8 | Clone the private, pinned **agent-skills** repository; link its skills into each harness discovery root; run its doctor |

You do **not** need to run `install.sh` yourself on a new machine — `setup.sh`
calls it.

### Core vs optional

**Core** (no questions): git, curl, ssh client, build tools, nvim, tmux, rg, gh, Tailscale, …

**Optional** (asks if not installed; skips if already present):

| Optional | Default prompt | Notes |
|----------|----------------|--------|
| Docker (`docker.io`) | **Y** | enable on boot + add user to `docker` group |
| wl-clipboard | **Y** | Wayland `pbcopy` / `pbpaste` |
| WezTerm | **Y** | skipped on WSL |
| herdr, Claude Code, Codex, Grok, treehouse | **Y** | official curl installers |
| firstmate | **Y** | clones `~/firstmate` |

Already installed → printed as `ok` and not re-asked.  
Auth stays interactive later (`claude`, `gh auth login`, …) — no tokens in git.

```bash
./ubuntu/optional.sh            # re-run prompts anytime
./ubuntu/optional.sh --yes      # install all recommended defaults
./ubuntu/tools.sh               # non-interactive bulk vendor CLIs (legacy/helper)
```

### Useful flags

```bash
./setup.sh --dry-run          # preview only
./setup.sh --yes              # auto-accept recommended optionals (no Y/n)
./setup.sh --no-optional      # core + link + git/ssh only
./setup.sh --packages-only    # core apt only
./setup.sh --no-ssh-key       # skip SSH key step
./setup.sh --no-skills        # skip the private personal skills repository
```

Re-running is safe (apt idempotent; optionals skip installed; configs backup-first).

### Personal agent skills

`agent-skills.lock` pins the tested commit of the private
`chunkydamonkey/agent-skills` repository. The final setup step clones it to
`~/agent-skills`, links each canonical skill into the discovery roots declared by that
repository, and runs its doctor. GitHub SSH access must work first; use `--no-skills` when
bootstrapping before authentication.

The installer refuses an unexpected remote or a dirty `~/agent-skills` checkout. It will
not overwrite local skill work to satisfy the lock. To preview or repair only this layer:

```bash
./ubuntu/install-agent-skills.sh --dry-run
./ubuntu/install-agent-skills.sh
```

### SSH keys (per machine)

Private keys are **never** in the repo (see `.gitignore`). On a new box, step 6:

1. Creates `~/.ssh/id_ed25519` if you have no default key (empty passphrase)
2. Comment uses email from `~/.gitconfig.local` when set
3. If `gh` is logged in, uploads the pubkey (`hostname-YYYYMMDD` title)
4. If not logged in, offers `gh auth login` then upload

SSH-only re-run:

```bash
./ubuntu/setup-ssh.sh
```

---

## Fresh Windows (WezTerm)

```powershell
# 1. Install tools
winget install --id Git.Git -e --accept-package-agreements --accept-source-agreements
winget install --id GitHub.cli -e
winget install --id wez.wezterm -e

# 2. New terminal, then authenticate
gh auth login

# 3. Clone + link WezTerm config + install Tailscale if missing
gh repo clone chunkydamonkey/dotfiles "$HOME\dotfiles"
powershell -ExecutionPolicy Bypass -File "$HOME\dotfiles\install.ps1"

# 4. Launch WezTerm — config + Hack Nerd Font come from the repo
# 5. Open the Tailscale app and sign in (covers this PC and WSL)
```

---

## Layout

```
dotfiles/
├── setup.sh            # Omarchy or Ubuntu/Debian, picked from /etc/os-release
├── install.sh          # Linux/macOS symlinks; Omarchy uses omarchy/install.sh
├── install.ps1         # Windows: WezTerm junction + Tailscale via winget
├── agent-skills.lock   # private skill-repo URL + tested full commit
├── agents/
│   └── AGENTS.md       # rules for every agent → ~/.claude/CLAUDE.md, ~/.grok/rules/, ~/.codex/
├── playbooks/
│   └── omarchy.md      # what the agent may and may not change
├── omarchy/
│   ├── bootstrap.sh    # omarchy pkg + safe linker + agent-skills
│   ├── install.sh      # append bashrc snippet and git include
│   ├── hypr/
│   │   ├── bindings.lua  # → ~/.config/hypr/bindings.lua (vim focus/swap, recent Tab)
│   │   └── input.lua     # → ~/.config/hypr/input.lua (3-finger workspace swipe)
│   └── shell/plugins/
│       └── chuche.workspaces/  # → ~/.config/omarchy/plugins/ (app icons, underline on active workspace)
├── ubuntu/
│   ├── bootstrap.sh         # guts of setup.sh
│   ├── install-tailscale.sh # always-on Tailscale (skipped on WSL)
│   ├── packages.txt         # core apt packages (always)
│   ├── optional.sh          # interactive Docker / WezTerm / AI CLIs / …
│   ├── install-wezterm.sh   # WezTerm apt repo helper
│   ├── setup-ssh.sh         # per-machine ed25519 key + optional gh upload
│   ├── install-agent-skills.sh # clone pinned private skill registry + link/doctor
│   └── tools.sh             # non-interactive bulk vendor CLI helper
├── shell/
│   ├── bashrc          # → ~/.bashrc (Ubuntu/macOS)
│   ├── omarchy.bash    # sourced from Omarchy's ~/.bashrc
│   ├── profile         # → ~/.profile
│   ├── gitconfig       # → ~/.gitconfig (identity via ~/.gitconfig.local)
│   └── gitconfig.omarchy  # included from Omarchy's ~/.config/git/config
├── nvim/               # → ~/.config/nvim  (from kunchenguid/dotfiles)
├── tmux/
│   └── tmux.conf       # → ~/.tmux.conf
└── wezterm/
    ├── wezterm.lua     # OS-aware; fonts loaded from this folder
    └── fonts/          # Hack Nerd Font (bundled)
```

### Neovim

Adapted from [kunchenguid/dotfiles](https://github.com/kunchenguid/dotfiles):

- **lazy.nvim** plugin manager (bootstraps on first `nvim` launch — needs network once)
- **rose-pine moon** theme
- **oil.nvim** file browser (`<leader>e`), **snacks** picker (`<leader>f` / `s` / `b`)
- **neogit** + gitsigns (`<leader>g`)
- Space is leader; Esc saves; system clipboard; relative numbers

### tmux

Same link pattern as nvim/wezterm. Small config for long sessions: mouse, large
history, path-aware splits, vi keys. Prefix stays `C-b` (herdr-friendly).

### Safety notes

- **`install.sh`** never deletes real files. Anything in the way is moved to
  `*.pre-dotfiles.<timestamp>`, then replaced with a symlink. Re-running is safe.
- **On Omarchy**, `install.sh` does not replace `~/.bashrc` or tmux.
  It appends a marked block, links WezTerm, and writes `~/.config/xdg-terminals.list`.
  Neovim changes only with `./setup.sh --nvim`.
- **`~/.gitconfig.local`** holds your name/email and is **not** committed (so the
  public repo stays free of personal identity).
- **SSH keys** are generated per machine under `~/.ssh/` and never committed;
  setup can upload the **public** key via `gh` after you log in.
- Shell config is WSL-aware: Windows interop only under WSL. Optional WSL service
  auto-start is **off** unless you set `WSL_AUTO_START_SERVICES=1` (e.g. in
  `~/.bashrc.local`).

---

## Day to day

| Goal | What to do |
|------|------------|
| Pull latest configs | `cd ~/dotfiles && git pull` |
| Always install a new package on fresh machines | Add it to `ubuntu/packages.txt`, commit, then `./setup.sh` (or `./setup.sh --packages-only`) |
| Manage a new app config | Add a folder, wire it in `install.sh` (and `install.ps1` if Windows), run `./install.sh` once |
| Install/repair personal agent skills | `./ubuntu/install-agent-skills.sh` |
| Configs only (packages already OK) | `./install.sh` then `exec bash -l` |
| Omarchy shell snippet only | `./omarchy/install.sh` (does not replace `~/.bashrc`) |
| SSH key for GitHub | `ssh-keygen -t ed25519 -C "you@example.com"` then `gh auth login` or add the `.pub` on GitHub |

After the first setup, **pulling** updates live configs (they are symlinks into the
repo). Re-run `install.sh` only when you add a **new** managed path.

---

## WSL2 + Windows together

WezTerm runs on the **Windows host**. Under WSL, `install.sh` skips the WezTerm
link and only manages shell configs.

Keep two clones of the same repo — never put the WSL clone under `/mnt/c`
(DrvFs symlink/perf issues):

```
              GitHub: chunkydamonkey/dotfiles
                 ▲                     ▲
   C:\Users\…\dotfiles          ~/dotfiles   (Linux FS)
   install.ps1 → WezTerm        setup.sh / install.sh → shell
```

Edit and push on one side; `git pull` on the other before editing there
(`pull.rebase=true` is set in the shared gitconfig).

---

## Git identity

Created by `./setup.sh` when missing, or manually:

```ini
# ~/.gitconfig.local  (not tracked)
[user]
    name  = Your Name
    email = you@example.com
```

The tracked `shell/gitconfig` includes this file; a missing include is ignored
until you create it.
