#!/bin/sh
# Reload the Reason Network LaunchAgent so launchd applies the plist's new environment, then make
# sure the service daemon holds the engine's lock (coding-agent Q1470, Q1471). launchd reads a
# plist's environment only when the job is loaded, so a kickstart would keep the old one.
# While the job is unloaded, an agent's MCP client can start an on-demand daemon that takes the
# lock with the agent's environment (no DO_NOT_TRACK). The service daemon then waits on the lock,
# so that stray is stopped. The lock file alone never decides a signal: its PID must be this
# user's live `~/.reason/bin/reason-network daemon` process. restart-daemon-test.sh checks this.
p="$HOME/Library/LaunchAgents/com.reasonmachines.network.plist"
[ -f "$p" ] || exit 0
d="gui/$(id -u)"; j="$d/com.reasonmachines.network"; l="$HOME/.reason/network/daemon.lock"
e="$HOME/.reason/bin/reason-network daemon"
launchctl bootout "$j" 2>/dev/null || true
n=0
until launchctl bootstrap "$d" "$p" 2>/dev/null; do
  n=$((n + 1))
  [ "$n" -lt 10 ] || { echo "reason-network: launchctl bootstrap $p failed" >&2; exit 1; }
  sleep 1
done
for _ in $(seq 30); do
  s=$(launchctl print "$j" 2>/dev/null | awk '/^\tpid = /{print $3}')
  o=$(cat "$l" 2>/dev/null)
  [ -n "$s" ] && [ "$o" = "$s" ] && exit 0
  if [ -n "$s" ] && [ -n "$o" ]; then
    u=$(ps -o uid= -p "$o" 2>/dev/null | tr -d ' ')
    c=$(ps -o command= -p "$o" 2>/dev/null)
    case "$c" in
      "$e" | "$e "*) [ "$u" = "$(id -u)" ] && kill -TERM "$o" 2>/dev/null ;;
    esac
  fi
  sleep 1
done
echo "reason-network: service daemon ${s:-not running} does not hold $l (lock: ${o:-empty})" >&2
exit 1
