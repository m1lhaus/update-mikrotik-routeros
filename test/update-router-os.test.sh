#!/usr/bin/env bash
# Offline tests for update-router-os.sh. Uses a fake ssh and a no-op sleep,
# so no router is contacted and nothing is rebooted.
set -uo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
script=$here/update-router-os.sh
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
  *"resource print")
    if [[ -f $FAKE_STATE/rebooted ]]; then v=${FAKE_AFTER:-7.16.1}; else v=${FAKE_BEFORE:-7.15.3}; fi
    printf '                  version: %s\r\n' "$v"; exit 0 ;;
  *check-for-updates)
    [[ -n ${FAKE_CHECK_FAIL:-} ]] && { echo "  failure: not enough permissions"; exit 0; }
    exit 0 ;;
  *"update print") printf '%s\n' "$FAKE_PRINT"; exit 0 ;;
  *download)
    [[ -n ${FAKE_DL_FAIL:-} ]] && { echo "  failure: not enough permissions"; exit 0; }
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
  rm -f "$tmp/state/rebooted"
  if [[ $rc -ne $want ]] || ! grep -qF -- "$text" <<<"$out"; then
    echo "FAIL: $name (exit $rc, wanted $want; wanted text: $text)"
    printf '%s\n' "$out" | sed 's/^/    /'
    fail=1
  else
    echo "ok: $name"
  fi
}

up='  installed-version: 7.15.3
  latest-version: 7.16.1
  status: New version is available'
major='  installed-version: 7.15.3
  latest-version: 8.0.0
  status: New version is available'
done_='  installed-version: 7.15.3
  latest-version: 7.16.1
  status: Downloaded, please reboot'
current='  installed-version: 7.16.1
  latest-version: 7.16.1
  status: System is already up to date'

check "minor update downloads" 0 "Downloaded 7.15.3 -> 7.16.1." \
  FAKE_PRINT="$up" bash "$script"
check "major update refused" 1 "Major version change 7.15.3 -> 8.0.0" \
  FAKE_PRINT="$major" bash "$script"
check "already downloaded" 0 "Update already downloaded." \
  FAKE_PRINT="$done_" bash "$script"
check "already up to date" 0 "Already up to date." \
  FAKE_PRINT="$current" bash "$script"
check "unknown status fails" 1 "Unexpected update status:" \
  FAKE_PRINT='  status: something new' bash "$script"
check "missing versions fail" 1 "Could not read installed/latest version" \
  FAKE_PRINT='  status: New version is available' bash "$script"
check "check-for-updates failure" 1 "check-for-updates failed:" \
  FAKE_PRINT="$up" FAKE_CHECK_FAIL=1 bash "$script"
check "download failure" 1 "download failed:" \
  FAKE_PRINT="$up" FAKE_DL_FAIL=1 bash "$script"
check "reboot applies update" 0 "Running: 7.16.1 (was 7.15.3)" \
  FAKE_PRINT="$done_" FAKE_AFTER=7.16.1 bash "$script" --reboot
check "reboot without update fails" 1 "update was not applied" \
  FAKE_PRINT="$done_" FAKE_AFTER=7.15.3 bash "$script" --reboot
check "reboot denied fails" 1 "/system reboot failed:" \
  FAKE_PRINT="$done_" FAKE_REBOOT_FAIL=1 bash "$script" --reboot
check "help exits 0" 0 "Usage:" bash "$script" --help
check "unknown option exits 2" 2 "Unknown option: --nope" bash "$script" --nope

# The default user must match the README (admin).
check "default user is admin" 0 "Already up to date." \
  FAKE_PRINT="$current" bash "$script"
if ! grep -qx 'admin@192.168.0.1' "$tmp/state/dest"; then
  echo "FAIL: default user is not admin (got: $(sort -u "$tmp/state/dest" | tr '\n' ' '))"
  fail=1
fi

exit $fail
