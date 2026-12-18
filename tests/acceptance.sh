#!/usr/bin/env bash
# Acceptance checks for the Master Box. Run after ./setup.sh:
#   bash tests/acceptance.sh
# Uses a throwaway profile `wstest` (removed at the end). Needs sudo for the
# sshd checks. Pulls docker.io/library/alpine once.
set -uo pipefail

WS="$HOME/.local/bin/ws"
pass=0 fail=0
check() { # check <n> <description> <command...>
  local n=$1 desc=$2; shift 2
  if out="$("$@" 2>&1)"; then
    printf '  \e[32mPASS\e[0m %2s %s\n' "$n" "$desc"; pass=$((pass + 1))
  else
    printf '  \e[31mFAIL\e[0m %2s %s\n' "$n" "$desc"; fail=$((fail + 1))
    [[ -z $out ]] || tail -n 5 <<<"$out" | while IFS= read -r l; do printf '          %s\n' "$l"; done
  fi
}

t_tmux() { local v; v="$(tmux -V | grep -oE '[0-9]+\.[0-9]+')"; [[ "$(printf '3.2\n%s\n' "$v" | sort -V | head -n1)" == 3.2 ]]; }

t_session_env() {
  tmux new-session -d -s wstest-env -c "$HOME" -e CLAUDE_CONFIG_DIR="$HOME/.claude-wstest" || return 1
  local got; got="$(tmux show-environment -t =wstest-env CLAUDE_CONFIG_DIR)"
  tmux kill-session -t =wstest-env
  [[ $got == "CLAUDE_CONFIG_DIR=$HOME/.claude-wstest" ]]
}

t_ws_syntax() { bash -n "$WS"; }
t_ws_bogus() { local rc=0; "$WS" bogus-profile-xyz >/dev/null 2>&1 || rc=$?; [[ $rc == 1 ]]; }

t_profile() {
  "$WS" new wstest --email wstest@example.invalid --key "$HOME/.ssh/wstest-nonexistent" --git-name "WS Test" --no-sign --force >/dev/null &&
    [[ -f $HOME/.config/containers/storage-wstest.conf && -d $HOME/ws/wstest && -d $HOME/.claude-wstest ]]
}

t_sync_idempotent() { ! "$WS" sync wstest | grep -v -e '^wstest:$' -e 'warning:'; }

t_session_ws() {
  # Run `ws wstest` inside a throwaway tmux session: it creates the wstest
  # session, then switch-client fails harmlessly as nothing is attached.
  tmux new-session -d -s wstest-outer "$WS wstest; sleep 3" || return 1
  local got=''
  for _ in 1 2 3 4 5 6 7 8 9 10; do tmux has-session -t =wstest 2>/dev/null && break; sleep 0.3; done
  got="$(tmux show-environment -t =wstest CONTAINERS_STORAGE_CONF 2>&1)"
  tmux kill-session -t =wstest 2>/dev/null; tmux kill-session -t =wstest-outer 2>/dev/null
  [[ $got == "CONTAINERS_STORAGE_CONF=$HOME/.config/containers/storage-wstest.conf" ]] || { echo "got: $got"; return 1; }
}

t_podman() {
  local conf="$HOME/.config/containers/storage-wstest.conf" root
  root="$(CONTAINERS_STORAGE_CONF="$conf" podman info --format '{{.Store.GraphRoot}}')" || return 1
  [[ $root == "$HOME/.local/share/containers/wstest" ]] || { echo "wstest graphroot is $root"; return 1; }
  [[ "$(podman info --format '{{.Store.GraphRoot}}')" != "$root" ]] || { echo "default storage uses the same graphroot"; return 1; }
  had_default="$(podman images -q docker.io/library/alpine)"
  CONTAINERS_STORAGE_CONF="$conf" podman pull -q docker.io/library/alpine >/dev/null || return 1
  [[ -n "$(CONTAINERS_STORAGE_CONF="$conf" podman images -q docker.io/library/alpine)" ]] || { echo "alpine missing in wstest"; return 1; }
  [[ "$(podman images -q docker.io/library/alpine)" == "$had_default" ]] || { echo "pull leaked into default storage"; return 1; }
}

t_git_identity() {
  local d="$HOME/ws/wstest/acceptance-repo"
  rm -rf "$d"; git init -q "$d" || return 1
  local got; got="$(git -C "$d" config user.email)"
  rm -rf "$d"
  [[ $got == wstest@example.invalid ]] || { echo "got '$got'"; return 1; }
}

t_git_outside() { [[ "$(git -C "$HOME" config user.email 2>/dev/null)" != wstest@example.invalid ]]; }

t_sshd() { sudo sshd -t && sudo sshd -T | grep -qx 'passwordauthentication no'; }
t_services() {
  local unit=sshd; systemctl list-unit-files ssh.service >/dev/null 2>&1 && ! systemctl list-unit-files sshd.service >/dev/null 2>&1 && unit=ssh
  systemctl is-enabled "$unit" tailscaled
}

t_cleanup() {
  # rm without --purge, then purge the leftovers non-interactively.
  "$WS" rm wstest >/dev/null || return 1
  [[ ! -f $HOME/.config/ws/profiles/wstest.conf ]] && ! git config --global --get 'includeIf.gitdir:~/ws/wstest/.path' >/dev/null
}

echo "Acceptance checks (master)"
check 2  "tmux is 3.2 or later"                t_tmux
check 3  "tmux new -e sets session env"        t_session_env
check 4a "ws has no syntax errors"             t_ws_syntax
check 4b "ws <unknown> exits 1"                t_ws_bogus
check P1 "ws new creates a profile"            t_profile
check P2 "ws sync re-run changes nothing"      t_sync_idempotent
check P3 "ws session gets profile env"         t_session_ws
check 5  "podman storage is per profile"       t_podman
check 6  "git identity under ~/ws/<profile>"   t_git_identity
check 7  "git identity not applied outside"    t_git_outside
check 8  "sshd config valid, no passwords"     t_sshd
check 9  "sshd and tailscaled enabled"         t_services
check P4 "ws rm unregisters the profile"       t_cleanup

# Remove the test profile's data (what `ws rm --purge` would do).
podman unshare rm -rf "$HOME/.local/share/containers/wstest" "/run/user/$(id -u)/containers-wstest" 2>/dev/null
rm -rf "$HOME/.claude-wstest" "$HOME/ws/wstest"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
cat <<'TXT'

For you to check from another machine (Client Box):
  10  `ws <profile>`, detach (prefix d), then another profile: each opens in ~/ws/<profile>
  11  In Helix over SSH, select text and `space y`, then paste on the client
  12  Remmina (RDP) to the master's Tailscale name shows the desktop

Moving from the two old user accounts (by hand; setup never touches them):
  [ ] Pick the account to keep
  [ ] ws new <profile> for each, then copy projects into ~/ws/<profile>/
  [ ] Copy each old ~/.claude to ~/.claude-<profile> (keeps logins/history), or log in again per profile
  [ ] Copy SSH keys into ~/.ssh/ (private keys mode 0600) and point profiles at them: ws new <profile> --key <path>
  [ ] Re-pull container images under Podman in each profile (Docker images don't move over)
  [ ] sudo chown -R "$USER": on anything copied from the other account
  [ ] Separate browser profiles per profile
  [ ] Once all is checked, remove the old account
TXT
((fail == 0))
