#!/usr/bin/env bash
# Shared options and SSH setup for update-router-os.sh and update-routerboard.sh.
# Source this file, it parses "$@" and defines ros().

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
  --reboot      reboot after updating, and wait for the router to come back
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
ros() { "${SSH[@]}" -- "$USER@$HOST" "$*"; }
