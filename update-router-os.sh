#!/usr/bin/env bash
# Download RouterOS updates over SSH. The update is applied on the next reboot.
set -euo pipefail

HOST=192.168.0.1
USER=admin
PORT=22
KEY=
REBOOT=0

usage() {
  cat <<EOF
Usage: ${0##*/} [options]

  --host HOST   router address (default: $HOST)
  --user USER   ssh user (default: $USER)
  --port PORT   ssh port (default: $PORT)
  --key FILE    ssh private key (default: ssh agent / ~/.ssh)
  --reboot      reboot after downloading, and wait for the router to come back
  -h, --help    show this help
EOF
}

while (( $# )); do
  case $1 in
    --host)   HOST=${2:?--host needs a value}; shift 2 ;;
    --user)   USER=${2:?--user needs a value}; shift 2 ;;
    --port)   PORT=${2:?--port needs a value}; shift 2 ;;
    --key)    KEY=${2:?--key needs a value}; shift 2 ;;
    --reboot) REBOOT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

SSH=(ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -p "$PORT")
if [[ -n $KEY ]]; then SSH+=(-i "$KEY"); fi
ros() { "${SSH[@]}" "$USER@$HOST" "$*"; }

reboot_and_wait() {
  ros "/system reboot" || true   # SSH drops when the router reboots
  sleep 30
  for _ in {1..120}; do
    if v=$(ros "/system resource print" 2>/dev/null | grep -m1 version); then
      echo "Running: $v"
      return 0
    fi
    sleep 5
  done
  echo "Router did not come back" >&2
  return 1
}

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
  echo "Downloaded ${installed} -> ${latest}."
elif grep -q "Downloaded, please reboot" <<<"$out"; then
  echo "Update already downloaded."
else
  echo "Already up to date."
  exit 0
fi

if (( REBOOT )); then
  reboot_and_wait
else
  echo "Reboot manually or run '${0##*/} --reboot' to apply it."
fi
