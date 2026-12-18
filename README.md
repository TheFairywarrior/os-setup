# os-setup

Sets up a Fedora or Ubuntu (or Ubuntu-based) machine with my apps, dev environments and dotfiles. It's safe to re-run: each step checks whether its work is already done and skips it if so.

```sh
git clone <this repo> ~/Documents/os-setup
cd ~/Documents/os-setup
./setup.sh                  # everything for this box's role
./setup.sh helix go         # just these modules
./setup.sh --role client    # set the role (asked on first run if not given)
./setup.sh --list
```

## Roles: Master Box and Client Boxes

Every box gets the full dev setup. The role adds:

- **Master Box** (`workspaces`, `remote`): hosts the dev profiles (personal, hornet, cm, ...). Each one is its own tmux session with its own Claude Code account, Podman storage and git identity. You reach the master over Tailscale by SSH, mosh or RDP.
- **Client Box** (`client`): Remmina, plus `ws`/`mws` and per-profile aliases that open a profile on the master.

The role and other machine-specific answers live in `~/.config/os-setup/host.conf`, which is untracked (see `host.conf.example`). setup.sh asks for anything missing before it starts.

### Profiles (`ws`)

```sh
ws new hornet               # asks for git name, email, SSH key, commit signing
ws hornet                   # start or attach (or just: hornet)
ws ls                       # list profiles and running sessions
ws new hornet --email x@y   # change a profile (restart its session afterwards)
ws rm hornet                # unregister; keeps ~/ws/hornet, its Claude dir and containers
ws rm --purge hornet        # also deletes its Claude dir and containers (asks first)
```

| Per profile | Path |
|---|---|
| Projects (the git identity applies here) | `~/ws/<name>/` |
| Claude Code config (`CLAUDE_CONFIG_DIR`) | `~/.claude-<name>/` |
| Podman storage (`CONTAINERS_STORAGE_CONF`) | `~/.config/containers/storage-<name>.conf`, data in `~/.local/share/containers/<name>/` |
| Git identity + SSH key | `~/.gitconfig-<name>`, included for `gitdir:~/ws/<name>/` |
| The profile itself | `~/.config/ws/profiles/<name>.conf` |

The separation comes from environment variables and folders. It isn't a security boundary, since every profile runs as the same user. The session's environment is set when it starts, so after changing a profile run `tmux kill-session -t <name>`.

On a client the same commands run on the master over SSH: `ws hornet` (or `hornet`), plus `mws hornet` (or `mhornet`) for mosh. `ws ls` refreshes the client's per-profile aliases.

After setting up the master, run `bash tests/acceptance.sh`. It also prints the checks to do from a client and the checklist for moving over from the old two-account setup.

Notes:
- tmux keeps its default prefix (`C-b`). If you change it, pick something that doesn't clash with Helix bindings.
- Helix copies through OSC 52 (`clipboard-provider = "termcode"`), which tmux passes on. Some terminals turn OSC 52 off by default; kitty allows clipboard writes out of the box.
- `tailscale up` (sign-in) and turning on remote desktop sharing are left to you; setup prints how to do both.

You're asked for your sudo password once, at the start. Each module runs separately, so a failure in one doesn't stop the rest. At the end you get a summary of what passed and failed and the log path (`~/.cache/os-setup/`). It also prints the command to re-run only the failed modules.

## Modules

| Module | What it does |
|---|---|
| `base` | Compilers, build headers, curl/git/jq/ripgrep/fd/bat/fzf/tmux/zsh/flatpak, and the `~/Documents/apps/bin` folder |
| `git` | Sets git name, email, default branch and editor. Values that are already set are left alone |
| `shell` | oh-my-zsh, starship, symlinks `~/.zshrc` and `~/.my_profile`, makes zsh the login shell |
| `fonts` | 0xProto Nerd Font |
| `python` | uv, the latest CPython (`uv python install --default`), ruff, pyright and pre-commit |
| `go` | Latest Go in `~/Documents/apps/go`, plus gopls, golangci-lint (+ langserver) and dlv |
| `rust` | rustup (stable) with rust-analyzer, clippy and rustfmt, plus lldb (`lldb-dap`) for debugging |
| `node` | nvm and the Node LTS release |
| `java` | SDKMAN with java, kotlin and gradle |
| `flutter` | Flutter SDK (pinned version) in `~/Documents/apps/flutter`, plus clang/cmake/ninja/GTK/mpv headers for `flutter build linux` |
| `helix` | helix, symlinks `~/.config/helix`, prints `hx --health` for python/go/rust |
| `tmux` | tmux (3.2 or later), symlinks `~/.tmux.conf` (no Esc delay, true colour, OSC 52 clipboard, extended keys) |
| `podman` | rootless Podman + podman-compose, checks subuid/subgid, aliases `docker` to podman. An existing Docker install is left alone, and the command to remove it is printed |
| `tailscale` | Tailscale from its own repo, enables `tailscaled`, plus mosh |
| `workspaces` | *master*: installs `ws` to `~/.local/bin` and re-syncs every profile's generated files |
| `remote` | *master*: sshd with key-only login, which is enabled only if `authorized_keys` has keys and `sshd -t` passes. Optionally limits ssh/mosh to tailscale0 in the firewall. Installs the remote desktop server for your desktop environment |
| `client` | *client*: Remmina, prints this box's public key to add on the master |
| `apps` | DBeaver, VS Code, kitty (+ symlinks `~/.config/kitty`), lazygit, gh, glab, gitleaks, 1Password, Chrome |
| `flatpak` | Slack, Discord, Zoom, Thunderbird, VLC, ONLYOFFICE, draw.io |

## Dotfiles

`dotfiles/` is symlinked into `$HOME`, so editing `~/.config/helix/config.toml` edits the file in this repo. Commit the change to sync it to other machines. When a symlink replaces an existing file, the file is first moved to `<name>.bak-<timestamp>`.

Machine-specific shell config (work tools, gcloud and so on) goes in `~/.zshrc.local`. That file isn't tracked. `~/.zshenv` only puts `~/.local/bin` on `PATH`, so `ssh master ws <name>` works.

## Layout

```
setup.sh          entrypoint: module order, logging, summary
lib/common.sh     helpers: pkg_install, add_repo_fedora/add_repo_apt, install_remote_pkg, link,
                  write_if_changed, require_var (host.conf), ...
modules/*.sh      one file per area; each can also be run on its own: bash modules/go.sh
dotfiles/         helix + kitty + tmux + zsh config, and bin/ws
tests/            acceptance.sh for the master
```

## Adding things

- **A distro package**: add it to `pkg_install` in `modules/apps.sh`. If the names differ between distros, add it inside the `$DISTRO` branch.
- **A package from a vendor repo**: add the repo with `add_repo_fedora` / `add_repo_apt`, then call `pkg_install`.
- **A flatpak**: add its id to `apps` in `modules/flatpak.sh`. Append `:command` to skip it when a native install exists.
- **A new module**: create `modules/<name>.sh` starting with the same `source .../lib/common.sh` line, then add `<name>` to `COMMON_MODULES` (or `MASTER_MODULES`/`CLIENT_MODULES`) in `setup.sh`.

## Git hooks

`.pre-commit-config.yaml` runs gitleaks, shellcheck and some whitespace/YAML/TOML checks on each commit. Enable it once per clone with `pre-commit install` (pre-commit comes from the `python` module).
