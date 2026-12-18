#!/usr/bin/env bash
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# Master Box: SSH server, optional Tailscale-only firewall, remote desktop.
# Each step that could lock you out says what it's about to do and checks first.
require_var FIREWALL_TAILSCALE_ONLY "Allow ssh/mosh only over Tailscale (firewall)?" "yes|no"

# ---------------------------------------------------------------- sshd

if [[ $DISTRO == fedora ]]; then
  pkg_install openssh-server; sshd_unit=sshd
else
  pkg_install openssh-server; sshd_unit=ssh
fi

dropin=/etc/ssh/sshd_config.d/50-dev-desktop.conf
log "sshd: key-only logins, no root ($dropin)"
write_if_changed --sudo --mode 0644 "$dropin" "# Managed by os-setup (modules/remote.sh)
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
PubkeyAuthentication yes"

# Don't start or reload sshd unless a key login will work and the config is valid.
auth="$HOME/.ssh/authorized_keys"
keys_ok=0
if [[ -s $auth ]] && ssh-keygen -lf "$auth" >/dev/null 2>&1; then
  keys_ok=1
  ok "authorized_keys has these keys:"
  ssh-keygen -lf "$auth" | sed 's/^/     /'
else
  warn "$auth has no keys. Add your other machines' public keys, then re-run: ./setup.sh remote"
fi
if sudo sshd -t; then
  ok "sshd config is valid"
else
  warn "sudo sshd -t failed; not touching the running sshd"
  keys_ok=0
fi

if ((keys_ok)); then
  if systemctl is-enabled "$sshd_unit" >/dev/null 2>&1 && systemctl is-active "$sshd_unit" >/dev/null 2>&1; then
    log "reloading $sshd_unit to apply the config"
    sudo systemctl reload "$sshd_unit"
  else
    log "enabling and starting $sshd_unit"
    sudo systemctl enable --now "$sshd_unit"
  fi
else
  warn "sshd left as it was ($(systemctl is-enabled "$sshd_unit" 2>/dev/null || echo not installed))"
fi

# ---------------------------------------------------------------- firewall

ts_up() { tailscale status >/dev/null 2>&1; }

if [[ $FIREWALL_TAILSCALE_ONLY != yes ]]; then
  ok "firewall left alone (FIREWALL_TAILSCALE_ONLY=no)"
elif have firewall-cmd && sudo firewall-cmd --state >/dev/null 2>&1; then
  changed=0
  if ! sudo firewall-cmd --permanent --get-zones | tr ' ' '\n' | grep -qx tailscale; then
    log "firewall: new zone 'tailscale' for tailscale0, allowing ssh and mosh"
    sudo firewall-cmd --permanent --new-zone=tailscale >/dev/null
    changed=1
  fi
  if [[ "$(sudo firewall-cmd --permanent --get-zone-of-interface=tailscale0 2>/dev/null || true)" != tailscale ]]; then
    sudo firewall-cmd --permanent --zone=tailscale --change-interface=tailscale0 >/dev/null
    changed=1
  fi
  for svc in ssh mosh; do
    if ! sudo firewall-cmd --permanent --zone=tailscale --query-service=$svc >/dev/null; then
      sudo firewall-cmd --permanent --zone=tailscale --add-service=$svc >/dev/null
      changed=1
    fi
  done
  # Only close ssh on the other interfaces once Tailscale is actually up,
  # so a box that's only reachable over the LAN isn't locked out.
  default_zone="$(sudo firewall-cmd --get-default-zone)"
  if sudo firewall-cmd --permanent --zone="$default_zone" --query-service=ssh >/dev/null; then
    if ts_up; then
      log "firewall: removing ssh from the '$default_zone' zone (ssh now only over Tailscale)"
      sudo firewall-cmd --permanent --zone="$default_zone" --remove-service=ssh >/dev/null
      changed=1
    else
      warn "Tailscale isn't up, so ssh stays open in the '$default_zone' zone. Run 'sudo tailscale up', then ./setup.sh remote"
    fi
  fi
  if ((changed)); then
    sudo firewall-cmd --reload >/dev/null
    ok "firewall updated"
  else
    ok "firewall already set (ssh/mosh on tailscale0)"
  fi
  if [[ $default_zone == FedoraWorkstation ]]; then
    warn "Fedora Workstation's default zone also allows ports 1025-65535 from the LAN; that's left as is."
  fi
elif have ufw && sudo ufw status | grep -q 'Status: active'; then
  rules="$(sudo ufw status)"
  if ! grep -q '22/tcp on tailscale0' <<<"$rules"; then
    log "ufw: allowing ssh on tailscale0"
    sudo ufw allow in on tailscale0 to any port 22 proto tcp
  fi
  if ! grep -q '60000:61000/udp on tailscale0' <<<"$rules"; then
    log "ufw: allowing mosh (UDP 60000-61000) on tailscale0"
    sudo ufw allow in on tailscale0 to any port 60000:61000 proto udp
  fi
  ok "ufw allows ssh/mosh on tailscale0"
else
  ok "no active host firewall; nothing to change"
fi

# ---------------------------------------------------------------- remote desktop

# Installed only. Turning sharing on and setting credentials is left to you.
case "${XDG_CURRENT_DESKTOP:-}" in
  *GNOME*)
    pkg_install gnome-remote-desktop
    log "Remote desktop: Settings > System > Remote Desktop. Turn on Desktop Sharing or Remote Login and set the RDP username/password there." ;;
  *KDE*)
    pkg_install krdp
    log "Remote desktop: System Settings > Remote Desktop. Enable it and add a user there." ;;
  *)
    pkg_install xrdp
    log "Remote desktop: xrdp is installed but not enabled. Start it with: sudo systemctl enable --now xrdp" ;;
esac
log "Connect from other machines with Remmina (RDP) to this box's Tailscale name."
ok "remote done"
