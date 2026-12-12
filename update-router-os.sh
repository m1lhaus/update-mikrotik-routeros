#!/usr/bin/env bash
# Download RouterOS updates over SSH. The update is applied on the next reboot.
# Usage: ./update-router-os.sh [IP] [SSH_KEY]          download only
#        ./update-router-os.sh --reboot [IP] [SSH_KEY] reboot and wait
set -euo pipefail

REBOOT=0
if [[ ${1:-} == --reboot ]]; then REBOOT=1; shift; fi
HOST=${1:-192.168.0.1}
KEY=${2:-}
USER=windmill
PORT=22

SSH=(ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -p "$PORT")
if [[ -n $KEY ]]; then SSH+=(-i "$KEY"); fi
ros() { "${SSH[@]}" "$USER@$HOST" "$*"; }

ros "/system package update check-for-updates" >/dev/null
for _ in {1..10}; do
  out=$(ros "/system package update print" | tr -d '\r')
  grep -q "checking for updates" <<<"$out" || break
  sleep 3
done
echo "$out"

if grep -q "New version is available" <<<"$out"; then
  installed=$(sed -n 's/^ *installed-version: *\([^ ]*\).*/\1/p' <<<"$out")
  latest=$(sed -n 's/^ *latest-version: *\([^ ]*\).*/\1/p' <<<"$out")
  if [[ ${installed%%.*} != "${latest%%.*}" ]]; then
    echo "Major version change ${installed} -> ${latest}; not downloading." >&2
    echo "Upgrade manually if intended." >&2
    exit 1
  else
    echo "Only minor version change ${installed} -> ${latest}; downloading update."
  fi
  ros "/system package update download"
  echo "Downloaded. Run '$0 --reboot $HOST' to apply it."
elif grep -q "Downloaded, please reboot" <<<"$out"; then
  echo "Update already downloaded. Run '$0 --reboot $HOST' to apply it."
else
  echo "Already up to date."
  exit 0
fi

if (( REBOOT )); then
  ros "/system reboot" || true   # SSH drops when the router reboots
  sleep 30
  for _ in {1..120}; do
    if v=$(ros "/system resource print" 2>/dev/null | grep -m1 version); then
      echo "Running: $v"
      exit 0
    fi
    sleep 5
  done
  echo "Router did not come back" >&2
  exit 1
fi