#!/usr/bin/env bash
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# Tailscale (from Tailscale's own repo) + mosh. The master is only reached
# over the tailnet; nothing is port-forwarded on the router.
if [[ $DISTRO == fedora ]]; then
  add_repo_fedora tailscale https://pkgs.tailscale.com/stable/fedora/tailscale.repo
else
  add_repo_apt tailscale "https://pkgs.tailscale.com/stable/ubuntu/$CODENAME.noarmor.gpg" \
    "https://pkgs.tailscale.com/stable/ubuntu $CODENAME main"
fi
pkg_install tailscale mosh

if systemctl is-enabled tailscaled >/dev/null 2>&1 && systemctl is-active tailscaled >/dev/null 2>&1; then
  ok "tailscaled enabled and running"
else
  log "enabling tailscaled"
  sudo systemctl enable --now tailscaled
fi

# Sign-in is interactive, so it's left to you.
if tailscale status >/dev/null 2>&1; then
  ok "tailscale is up as $(tailscale status --json | jq -r '.Self.DNSName' | sed 's/\.$//')"
else
  warn "Tailscale isn't signed in. Run: sudo tailscale up"
fi
