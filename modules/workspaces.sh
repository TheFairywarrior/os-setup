#!/usr/bin/env bash
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# Master Box: installs `ws`, which manages the dev profiles (personal, hornet,
# cm, ...). Profiles themselves are added with `ws new <name>`; see `ws help`.
mkdir -p "$HOME/ws"
link "$REPO_DIR/dotfiles/bin/ws" "$HOME/.local/bin/ws"

# Rewrite every profile's generated files (storage conf, gitconfig, includeIf).
# Already-correct files are left alone, so a re-run changes nothing.
"$HOME/.local/bin/ws" sync

if [[ -z "$("$HOME/.local/bin/ws" ls --names)" ]]; then
  warn "No profiles yet. Add some, e.g.: ws new personal; ws new hornet; ws new cm"
fi
have claude || warn "Claude Code isn't installed; each profile gets its own CLAUDE_CONFIG_DIR once it is."
ok "workspaces done"
