#!/usr/bin/env bash
# Offline tests for update-routerboard.sh. Uses a fake ssh and a no-op sleep,
# so no router is contacted and nothing is rebooted.
set -uo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
script=$here/update-routerboard.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/state"

cat >"$tmp/bin/ssh" <<'EOF'
#!/usr/bin/env bash
cmd=${!#}
dest=${@: -2:1}
printf '%s\n' "$dest" >>"$FAKE_STATE/dest"
case $cmd in
  *"system reboot")
    [[ -n ${FAKE_REBOOT_FAIL:-} ]] && { echo "  failure: no permission"; exit 0; }
    : >"$FAKE_STATE/rebooted"; exit 0 ;;
  *"routerboard/print")
    [[ -n ${FAKE_PRINT_FAIL:-} ]] && { echo "  failure: not enough permissions"; exit 0; }
    if [[ -f $FAKE_STATE/rebooted ]]; then cur=${FAKE_AFTER:-7.22.2}; else cur=${FAKE_CURRENT:-7.22.2}; fi
    # RouterOS shows the success notice as a menu comment, not as command output.
    [[ -f $FAKE_STATE/staged ]] && echo '                ;;; Firmware upgraded successfully, please reboot for changes to take effect!'
    printf '       routerboard: %s\r\n             model: RB5009UG+S+\r\n  current-firmware: %s\r\n  upgrade-firmware: %s\r\n' \
      "${FAKE_IS_RB:-yes}" "$cur" "${FAKE_UPGRADE:-7.22.2}"
    exit 0 ;;
  *"routerboard/upgrade")
    [[ -n ${FAKE_UPGRADE_FAIL:-} ]] && { echo "  failure: not enough permissions"; exit 0; }
    [[ -n ${FAKE_SSH_FAIL:-} ]] && { echo "Permission denied (publickey)." >&2; exit 255; }
    read -r answer || answer=
    printf 'Do you really want to upgrade firmware? [y/n] %s\n' "$answer"
    [[ -n ${FAKE_REQUIRE_Y:-} && $answer != y ]] && { echo "  failure: not confirmed"; exit 0; }
    [[ -z ${FAKE_NO_CONFIRM:-} ]] && : >"$FAKE_STATE/staged"
    exit 0 ;;
esac
exit 0
EOF
printf '#!/bin/sh\nexit 0\n' >"$tmp/bin/sleep"
chmod +x "$tmp/bin/ssh" "$tmp/bin/sleep"

fail=0
check() { # name expected_exit expected_text env...
  local name=$1 want=$2 text=$3
  shift 3
  local out rc
  out=$(env PATH="$tmp/bin:$PATH" FAKE_STATE="$tmp/state" "$@" 2>&1)
  rc=$?
  rm -f "$tmp/state/rebooted" "$tmp/state/staged"
  if [[ $rc -ne $want ]] || ! grep -qF -- "$text" <<<"$out"; then
    echo "FAIL: $name (exit $rc, wanted $want; wanted text: $text)"
    printf '%s\n' "$out" | sed 's/^/    /'
    fail=1
  else
    echo "ok: $name"
  fi
}

check "up to date" 0 "Firmware is up to date (7.22.2)." \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.22.2 bash "$script"
check "upgrade staged" 0 "Firmware 7.23.1 staged." \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.23.1 bash "$script"
check "upgrade prompt answered y" 0 "Firmware 7.23.1 staged." \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.23.1 FAKE_REQUIRE_Y=1 bash "$script"
check "older upgrade-firmware is not a downgrade" 0 "Firmware is up to date (7.22.2)." \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.20.1 bash "$script"
check "two-digit minor version compares numerically" 0 "Firmware is up to date (7.10.0)." \
  FAKE_CURRENT=7.10.0 FAKE_UPGRADE=7.9.1 bash "$script"
check "not a routerboard" 1 "Not a RouterBOARD device" \
  FAKE_IS_RB=no bash "$script"
check "print permission denied is not 'not a routerboard'" 1 "failure: not enough permissions" \
  FAKE_PRINT_FAIL=1 bash "$script"
check "upgrade failure" 1 "/system/routerboard/upgrade failed:" \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.23.1 FAKE_UPGRADE_FAIL=1 bash "$script"
check "ssh failure during upgrade fails" 1 "/system/routerboard/upgrade failed:" \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.23.1 FAKE_SSH_FAIL=1 bash "$script"
check "unconfirmed upgrade fails" 1 "Router did not confirm the upgrade" \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.23.1 FAKE_NO_CONFIRM=1 bash "$script"
check "reboot applies firmware" 0 "Firmware: 7.23.1" \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.23.1 FAKE_AFTER=7.23.1 bash "$script" --reboot
check "reboot without upgrade fails" 1 "expected 7.23.1" \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.23.1 FAKE_AFTER=7.22.2 bash "$script" --reboot
check "reboot denied fails" 1 "/system reboot failed:" \
  FAKE_CURRENT=7.22.2 FAKE_UPGRADE=7.23.1 FAKE_REBOOT_FAIL=1 bash "$script" --reboot
check "help exits 0" 0 "Usage:" bash "$script" --help
check "unknown option exits 2" 2 "Unknown option: --nope" bash "$script" --nope

if ! grep -qx 'admin@192.168.0.1' "$tmp/state/dest"; then
  echo "FAIL: default user is not admin (got: $(sort -u "$tmp/state/dest" | tr '\n' ' '))"
  fail=1
fi

exit $fail
