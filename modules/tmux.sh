#!/usr/bin/env bash
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# tmux runs the ws profile sessions. `new -e` (per-session env) needs 3.2.
pkg_install tmux
version="$(tmux -V | grep -oE '[0-9]+\.[0-9]+' | head -n1)"
version_ge "$version" 3.2 || die "tmux $version is too old; ws needs 3.2 or later"
ok "tmux $version"

link "$REPO_DIR/dotfiles/tmux/tmux.conf" "$HOME/.tmux.conf"
