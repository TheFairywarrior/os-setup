#!/usr/bin/env bash
# shellcheck source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

# Rootless Podman instead of Docker. Each ws profile points
# CONTAINERS_STORAGE_CONF at its own storage, so images, containers and
# volumes stay separate. podman.socket is deliberately not enabled: a single
# socket would use the default storage and bypass that separation.
pkg_install podman podman-compose

# Rootless containers need subordinate uid/gid ranges for this user.
for f in subuid subgid; do
  if grep -q "^$USER:" "/etc/$f"; then
    ok "/etc/$f has an entry for $USER"
  else
    log "adding a /etc/$f range for $USER (needed for rootless podman)"
    flag=--add-subuids; [[ $f == subgid ]] && flag=--add-subgids
    # Pick the next free 65536 block above any existing range.
    start="$(awk -F: '{ e = $2 + $3; if (e > m) m = e } END { print (m > 100000 ? m : 100000) }' "/etc/$f")"
    sudo usermod "$flag" "$start-$((start + 65535))" "$USER"
  fi
done

if systemctl --user is-enabled podman.socket >/dev/null 2>&1; then
  warn "podman.socket is enabled; it bypasses per-profile storage. Disable it with: systemctl --user disable --now podman.socket"
fi

# Docker is no longer installed by this repo. Leave an existing install alone,
# but say how to remove it.
docker_pkgs=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)
installed=()
for p in "${docker_pkgs[@]}"; do pkg_installed "$p" && installed+=("$p"); done
if ((${#installed[@]})); then
  [[ $DISTRO == fedora ]] && pm="sudo dnf remove" || pm="sudo apt-get purge"
  warn "Docker is still installed. \`docker\` is aliased to podman in new shells. To remove Docker:"
  warn "  sudo systemctl disable --now docker.service docker.socket"
  warn "  $pm ${installed[*]}"
  id -nG "$USER" | grep -qw docker && warn "  sudo gpasswd -d $USER docker"
fi
ok "podman $(podman --version | awk '{print $3}')"
