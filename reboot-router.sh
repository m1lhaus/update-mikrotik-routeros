#!/usr/bin/env bash
# Reboot a RouterOS device over SSH. Connects, reboots, exits.
set -euo pipefail

REBOOT_HELP="accepted for consistency with the other scripts; has no effect"
source "$(dirname "$0")/common.sh"

msg=$(ros "/system reboot" 2>&1 || true)   # SSH drops when the router reboots
if grep -qi '^[[:space:]]*failure' <<<"$msg"; then
  echo "/system reboot failed:" >&2
  printf '%s\n' "$msg" >&2
  exit 1
fi
echo "Reboot sent to $HOST."
