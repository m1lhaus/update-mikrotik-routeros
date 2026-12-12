#!/usr/bin/env bash
# Upgrade RouterBOOT firmware over SSH. The new firmware is applied on the next reboot.
set -euo pipefail

source "$(dirname "$0")/common.sh"

# Read one "key: value" field from RouterOS print output.
rb_field() {
  awk -v k="$1:" '$1 == k { print $2; exit }'
}

# Fail loudly on a "failure:" reply, which RouterOS sends with exit code 0.
no_failure() {
  if grep -qi '^[[:space:]]*failure' <<<"$1"; then
    printf '%s\n' "$1" >&2
    return 1
  fi
}

reboot_and_wait() {
  local target=$1 msg after
  msg=$(ros "/system reboot" 2>&1 || true)   # SSH drops when the router reboots
  if grep -qi '^[[:space:]]*failure' <<<"$msg"; then
    echo "/system reboot failed:" >&2
    printf '%s\n' "$msg" >&2
    return 1
  fi
  sleep 30
  for _ in {1..120}; do
    if after=$(ros "/system/routerboard/print" 2>/dev/null | tr -d '\r' | rb_field current-firmware) && [[ -n $after ]]; then
      if [[ $after == "$target" ]]; then
        echo "Firmware: $after"
        return 0
      fi
      echo "Router is back but firmware is $after, expected $target." >&2
      return 1
    fi
    sleep 5
  done
  echo "Router did not come back" >&2
  return 1
}

out=$(ros "/system/routerboard/print" | tr -d '\r')
echo "$out"
no_failure "$out" || exit 1

if [[ $(rb_field routerboard <<<"$out") != yes ]]; then
  echo "Not a RouterBOARD device (routerboard: no); nothing to upgrade." >&2
  exit 1
fi

current=$(rb_field current-firmware <<<"$out")
upgrade=$(rb_field upgrade-firmware <<<"$out")
if [[ -z $current || -z $upgrade ]]; then
  echo "Could not read current/upgrade firmware from the output above." >&2
  exit 1
fi

# upgrade-firmware is the newest RouterBOOT file on the device; it can also be older.
# Numeric sort, because "sort -V" is GNU-only and missing on macOS.
if [[ $(printf '%s\n%s\n' "$current" "$upgrade" | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1) == "$current" ]]; then
  echo "Firmware is up to date ($current)."
  exit 0
fi

echo "Upgrading firmware $current -> $upgrade."
# The command asks "Do you really want to upgrade firmware? [y/n]"; answer it.
if ! msg=$(printf 'y\n' | "${SSH[@]}" -- "$USER@$HOST" "/system/routerboard/upgrade" 2>&1) \
   || grep -qi '^[[:space:]]*failure' <<<"$msg"; then
  echo "/system/routerboard/upgrade failed:" >&2
  printf '%s\n' "$msg" >&2
  exit 1
fi
printf '%s\n' "$msg"
# The success notice is a comment in the routerboard menu, not on the command output.
after=$(ros "/system/routerboard/print" 2>&1 | tr -d '\r') || true
if ! grep -qi 'Firmware upgraded successfully' <<<"$after"; then
  echo "Router did not confirm the upgrade; firmware was not staged." >&2
  printf '%s\n' "$after" >&2
  exit 1
fi
echo "Firmware $upgrade staged."

if (( REBOOT )); then
  reboot_and_wait "$upgrade"
else
  echo "Reboot manually or run '${0##*/} --reboot' to apply it."
fi
