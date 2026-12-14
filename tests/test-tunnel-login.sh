#!/usr/bin/env bash
set -euo pipefail

# Runs the k8s-api-tunnel xdg-open shim against stub notify-send, cloudflared,
# xdg-open and logger. Defaults to the tracked source; override with
# SCRIPT=~/.local/libexec/k8s-api-tunnel/xdg-open.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT=${SCRIPT:-$HERE/../home/profiles/bazzite/.local/libexec/k8s-api-tunnel/xdg-open}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

mkdir -p "$TMP/shim" "$TMP/stubs" "$TMP/run"
cp "$SCRIPT" "$TMP/shim/xdg-open"
chmod +x "$TMP/shim/xdg-open"

# notify-send: records its call, waits NOTIFY_SLEEP, hands out an activation
# token on fd 3, prints NOTIFY_ACTION and exits NOTIFY_EXIT.
cat >"$TMP/stubs/notify-send" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LOGDIR/notify"
[[ " $* " == *" --activation-token-fd=3 "* ]] && printf 'tok123' >&3
sleep "${NOTIFY_SLEEP:-0}"
[[ -n ${NOTIFY_ACTION:-} ]] && printf '%s\n' "$NOTIFY_ACTION"
exit "${NOTIFY_EXIT:-0}"
EOF
cat >"$TMP/stubs/cloudflared" <<'EOF'
#!/usr/bin/env bash
printf '%s|%s|%s\n' "$*" "$PATH" "${XDG_ACTIVATION_TOKEN:-}" >>"$LOGDIR/cloudflared"
EOF
cat >"$TMP/stubs/xdg-open" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LOGDIR/xdg-open"
EOF
printf '#!/bin/sh\n' >"$TMP/stubs/logger"
chmod +x "$TMP/stubs/"*

export LOGDIR=$TMP/log XDG_RUNTIME_DIR=$TMP/run CLOUDFLARED_DIR=$TMP/cf
mkdir -p "$CLOUDFLARED_DIR"
export PATH=$TMP/shim:$TMP/stubs:/usr/bin:/bin
login_url='https://k8s.example.test/cdn-cgi/access/cli?aud=abc&token=t1'

reset() {
  rm -rf "$LOGDIR"
  mkdir -p "$LOGDIR"
}
count() { [[ -f $LOGDIR/$1 ]] && wc -l <"$LOGDIR/$1" || echo 0; }
# Waits for the detached notifier to let go of the lock.
settle() {
  local i
  for ((i = 0; i < 50; i++)); do
    flock -n "$XDG_RUNTIME_DIR/k8s-api-tunnel-login.lock" true 2>/dev/null && { sleep 0.1; return; }
    sleep 0.1
  done
  fail "notifier still holds the lock"
}

# Anything other than an Access login passes straight through.
reset
xdg-open https://example.com/page
[[ $(cat "$LOGDIR/xdg-open") == https://example.com/page ]] || fail "plain URL not passed through"
[[ $(count notify) == 0 ]] || fail "plain URL notified"

# A burst with no login pending: returns at once, one notification, and the
# button starts a fresh login.
reset
export NOTIFY_SLEEP=1 NOTIFY_ACTION=login NOTIFY_EXIT=0
start=$(date +%s%N)
for i in $(seq 10); do xdg-open "${login_url/t1/t$i}"; done
elapsed_ms=$((($(date +%s%N) - start) / 1000000))
((elapsed_ms < 900)) || fail "callers waited on the notification (${elapsed_ms}ms)"
sleep 0.3
settle
[[ $(count notify) == 1 ]] || fail "expected 1 notification, got $(count notify)"
grep -q -- '--action=login=Open login' "$LOGDIR/notify" || fail "no login button"
grep -q 'k8s.example.test' "$LOGDIR/notify" || fail "host missing from notification"
[[ $(count cloudflared) == 1 ]] || fail "expected 1 login, got $(count cloudflared)"
IFS='|' read -r args path token <"$LOGDIR/cloudflared"
[[ $args == 'access login https://k8s.example.test' ]] || fail "login args: $args"
[[ :$path: != *":$TMP/shim:"* ]] || fail "shim still on PATH for cloudflared: $path"
[[ $token == tok123 ]] || fail "activation token not passed: '$token'"
[[ $(count xdg-open) == 0 ]] || fail "opened the stale URL"

# A login pending in a live cloudflared: the button opens its URL (the current
# one, not the one announced) and doesn't start another.
reset
token=$CLOUDFLARED_DIR/k8s.example.test-abc-token
pending='https://k8s.example.test/cdn-cgi/access/cli?aud=abc&token=current'
sleep 30 &
holder=$!
printf '{"pid":%s,"start_time":1,"id":"x"}' "$holder" >"$token.lock"
printf '%s\n' "$pending" >"$token.url"
NOTIFY_SLEEP=0 xdg-open "$login_url"
sleep 0.3
settle
[[ $(cat "$LOGDIR/xdg-open" 2>/dev/null) == "$pending" ]] || fail "pending login not opened"
[[ $(count cloudflared) == 0 ]] || fail "started a login while one was pending"

# A lock left by a dead process means nothing is pending: start a login.
reset
kill "$holder"
wait "$holder" 2>/dev/null || true
NOTIFY_SLEEP=0 xdg-open "$login_url"
sleep 0.3
settle
[[ $(count cloudflared) == 1 ]] || fail "stale lock: no fresh login"
[[ $(count xdg-open) == 0 ]] || fail "stale lock: opened the old URL"
rm -f "$token.lock" "$token.url"

# The lock is released afterwards: the next expiry notifies again.
reset
NOTIFY_SLEEP=0 xdg-open "$login_url"
sleep 0.3
settle
[[ $(count notify) == 1 ]] || fail "second expiry did not notify"

# Dismissed: nothing runs.
reset
NOTIFY_SLEEP=0 NOTIFY_ACTION='' xdg-open "$login_url"
sleep 0.3
settle
[[ $(count notify) == 1 ]] || fail "dismiss case did not notify"
[[ $(count cloudflared) == 0 ]] || fail "dismissed notification still logged in"

# No notification daemon: fall back to opening the URL itself.
reset
NOTIFY_SLEEP=0 NOTIFY_ACTION='' NOTIFY_EXIT=1 xdg-open "$login_url"
sleep 0.3
settle
[[ $(cat "$LOGDIR/xdg-open" 2>/dev/null) == "$login_url" ]] || fail "no fallback to the login URL"
[[ $(count cloudflared) == 0 ]] || fail "fallback ran a login"

printf 'ok\n'
