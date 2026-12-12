#!/usr/bin/env bash
# Offline tests for reboot-router.sh. Uses a fake ssh, so no router is contacted.
set -uo pipefail

here=$(cd "$(dirname "$0")/.." && pwd)
script=$here/reboot-router.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/state"

cat >"$tmp/bin/ssh" <<'EOF'
#!/usr/bin/env bash
cmd=${!#}
dest=${@: -2:1}
printf '%s %s\n' "$dest" "$cmd" >>"$FAKE_STATE/calls"
[[ -n ${FAKE_REBOOT_FAIL:-} ]] && { echo "  failure: no permission"; exit 0; }
exit 255   # real ssh drops the connection when the router reboots
EOF
chmod +x "$tmp/bin/ssh"

fail=0
check() { # name expected_exit expected_text env...
  local name=$1 want=$2 text=$3
  shift 3
  local out rc
  out=$(env PATH="$tmp/bin:$PATH" FAKE_STATE="$tmp/state" "$@" 2>&1)
  rc=$?
  if [[ $rc -ne $want ]] || ! grep -qF -- "$text" <<<"$out"; then
    echo "FAIL: $name (exit $rc, wanted $want; wanted text: $text)"
    printf '%s\n' "$out" | sed 's/^/    /'
    fail=1
  else
    echo "ok: $name"
  fi
}

check "reboot succeeds despite dropped ssh" 0 "Reboot sent to 192.168.0.1." bash "$script"
check "reboot failure reported" 1 "/system reboot failed:" FAKE_REBOOT_FAIL=1 bash "$script"
check "help exits 0" 0 "Usage:" bash "$script" --help
check "unknown option exits 2" 2 "Unknown option: --nope" bash "$script" --nope

rm -f "$tmp/state/calls"
check "--reboot has no effect" 0 "Reboot sent to 192.168.0.1." bash "$script" --reboot
if [[ $(wc -l <"$tmp/state/calls") -ne 1 ]]; then
  echo "FAIL: --reboot caused more than one ssh call"
  fail=1
fi

rm -f "$tmp/state/calls"
check "named args reach ssh" 0 "Reboot sent to 10.1.1.1." \
  bash "$script" --host 10.1.1.1 --user bob --port 2222 --key /tmp/k
if ! grep -qx 'bob@10.1.1.1 /system reboot' "$tmp/state/calls"; then
  echo "FAIL: unexpected ssh call: $(cat "$tmp/state/calls")"
  fail=1
fi

exit $fail
