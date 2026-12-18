#!/usr/bin/env bash
# Sets up a Fedora or Ubuntu machine. Safe to re-run.
#   ./setup.sh                       run every module for this box's role
#   ./setup.sh helix go              run only these modules
#   ./setup.sh --role master|client  set the role (saved in ~/.config/os-setup/host.conf)
#   ./setup.sh --list                list modules
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"

# Run order matters: base first, helix after the language servers exist.
COMMON_MODULES=(base git shell fonts python go rust node java flutter helix tmux podman tailscale apps flatpak)
MASTER_MODULES=("${COMMON_MODULES[@]}" workspaces remote)  # hosts the ws profiles
CLIENT_MODULES=("${COMMON_MODULES[@]}" client)             # connects to the master

usage() {
  sed -n '2,6s/^# \{0,1\}//p' "$0"
  echo
  echo "Master modules (in run order): ${MASTER_MODULES[*]}"
  echo "Client modules (in run order): ${CLIENT_MODULES[*]}"
}

role_arg='' list=0 selected=()
while (($#)); do
  case $1 in
    -h | --help) usage; exit 0 ;;
    -l | --list) list=1 ;;
    --role) role_arg=${2:-}; shift ;;
    --role=*) role_arg=${1#--role=} ;;
    -*) echo "Unknown option '$1'. Try --help." >&2; exit 1 ;;
    *) selected+=("$1") ;;
  esac
  shift
done

[[ $EUID -ne 0 ]] || { echo "Run as your normal user, not root. sudo is used where needed." >&2; exit 1; }

# The role decides the module list. --role overrides and updates host.conf.
load_host_conf
if [[ -n $role_arg ]]; then
  [[ $role_arg == master || $role_arg == client ]] || { echo "--role must be master or client" >&2; exit 1; }
  if [[ ${ROLE:-} != "$role_arg" ]]; then
    mkdir -p "$(dirname "$HOST_CONF")"
    touch "$HOST_CONF"
    sed -i '/^ROLE=/d' "$HOST_CONF"
    echo "ROLE=$role_arg" >>"$HOST_CONF"
    ROLE=$role_arg
  fi
fi
require_var ROLE "Is this the Master Box (hosts the ws profiles) or a Client Box (connects to it)?" "master|client"
if [[ $ROLE == master ]]; then MODULES=("${MASTER_MODULES[@]}"); else MODULES=("${CLIENT_MODULES[@]}"); fi

if ((list)); then printf '%s\n' "${MODULES[@]}"; exit 0; fi

((${#selected[@]})) || selected=("${MODULES[@]}")
for m in "${selected[@]}"; do
  [[ -f "$REPO_DIR/modules/$m.sh" ]] || { echo "Unknown module '$m'. Try --list." >&2; exit 1; }
done

# Ask role-specific questions now, so no module prompts halfway through a run.
in_selected() { local m; for m in "${selected[@]}"; do [[ $m == "$1" ]] && return 0; done; return 1; }
if in_selected remote; then
  require_var FIREWALL_TAILSCALE_ONLY "Allow ssh/mosh only over Tailscale (firewall)?" "yes|no"
fi
if in_selected client; then
  require_var MASTER_HOST "Master Box's Tailscale (MagicDNS) name"
fi

LOG_DIR="$HOME/.cache/os-setup"
LOG="$LOG_DIR/setup-$(date +%Y%m%d-%H%M%S).log"
mkdir -p "$LOG_DIR"
[[ -t 1 ]] && export OS_SETUP_COLOR=1
exec > >(tee -a "$LOG") 2>&1

# Ask for the sudo password once and keep it fresh until we exit.
sudo -v
( while kill -0 $$ 2>/dev/null; do sudo -n true; sleep 50; done ) 2>/dev/null &
SUDO_KEEPALIVE=$!
trap 'kill $SUDO_KEEPALIVE 2>/dev/null || true; rm -rf "$WORKDIR"' EXIT

passed=() failed=()
for m in "${selected[@]}"; do
  printf '\n\e[1m━━━ %s ━━━\e[0m\n' "$m"
  # Each module is its own process so `set -e` works and one failure
  # doesn't stop the rest.
  if bash "$REPO_DIR/modules/$m.sh"; then
    passed+=("$m")
  else
    failed+=("$m")
  fi
done

printf '\n\e[1m━━━ summary ━━━\e[0m\n'
for m in "${passed[@]}"; do printf '  \e[32m✔\e[0m %s\n' "$m"; done
for m in "${failed[@]}"; do printf '  \e[31m✘\e[0m %s\n' "$m"; done
echo "Log: $LOG"
((${#failed[@]} == 0)) || { echo "Re-run failed modules with: ./setup.sh ${failed[*]}"; exit 1; }
echo "Done ($ROLE box). Open a new terminal (or log out and back in for login shell changes)."
