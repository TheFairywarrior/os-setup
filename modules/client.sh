#!/usr/bin/env bash
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# Client Box: connects to the Master's ws profiles over Tailscale.
# `ws <name>` / `mws <name>` and per-profile aliases come from ~/.my_profile.
require_var MASTER_HOST "Master Box's Tailscale (MagicDNS) name"

# Remote desktop client.
pkg_install remmina

pub="$(find "$HOME/.ssh" -maxdepth 1 -name 'id_*.pub' 2>/dev/null | head -n1)"
if [[ -n $pub ]]; then
  log "The Master only accepts SSH keys. If it doesn't have this box's key yet, add this line to ~/.ssh/authorized_keys on $MASTER_HOST:"
  cat "$pub"
else
  warn "No SSH key in ~/.ssh. Create one (ssh-keygen -t ed25519) and add the .pub to ~/.ssh/authorized_keys on $MASTER_HOST."
fi
log "Then try: ws ls   (lists the Master's profiles and refreshes the local aliases)"
ok "client done (master: $MASTER_HOST)"
