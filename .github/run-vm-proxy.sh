#!/usr/bin/env bash
# Run on the Ubuntu runner. Keep forwarded connections out of the test session.
set -euo pipefail

: "${VM:?}" "${GITHUB_WORKSPACE:?}"
case "${TEST_SUITE:-}" in
    unit | integration) ;;
    *) echo "Invalid test suite" >&2; exit 1 ;;
esac

start=$SECONDS
log() {
    printf '[VM proxy %s +%ds] %s\n' "$VM" "$((SECONDS - start))" "$*"
}

control_dir=$(mktemp -d)
socket=$control_dir/ssh
tunnel_pid=''
test_pid=''
# Called by the EXIT trap, including after a cancellation signal.
# shellcheck disable=SC2317,SC2329
cleanup() {
    local status=$? cleanup_start=$SECONDS
    trap - EXIT
    trap '' INT TERM HUP
    if [[ -n "$test_pid" ]]; then
        kill "$test_pid" 2>/dev/null || :
        wait "$test_pid" 2>/dev/null || :
    fi
    if [[ -n "$tunnel_pid" ]]; then
        log "Stopping tunnel"
        kill "$tunnel_pid" 2>/dev/null || :
        wait "$tunnel_pid" 2>/dev/null || :
    fi
    rm -f "$socket" || :
    rmdir "$control_dir" || :
    log "Cleanup took $((SECONDS - cleanup_start))s, exit status $status"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

log "Starting dedicated SSH tunnel"
ssh -MNn -S "$socket" -o ControlPersist=no -o BatchMode=yes "$VM" &
tunnel_pid=$!
# The control socket signals master startup. The forward command then waits
# for the guest to confirm the loopback listener before starting any tests.
until ssh -S "$socket" -O check "$VM" >/dev/null 2>&1; do
    if ! kill -0 "$tunnel_pid" 2>/dev/null || (( SECONDS - start >= 30 )); then
        log "SSH control socket unavailable" >&2
        exit 1
    fi
    sleep 0.1
done
ssh -S "$socket" -O forward -o BatchMode=yes -o ExitOnForwardFailure=yes \
    -R 127.0.0.1:8888:127.0.0.1:8888 "$VM"
log "Forward ready, starting $TEST_SUITE tests"
test_start=$SECONDS
status=0
ssh -S none -o BatchMode=yes -o ClearAllForwardings=yes "$VM" \
    "cd '$GITHUB_WORKSPACE' && /bin/sh -s -- '$TEST_SUITE'" <<'EOF' &
case "$(uname -s)" in
    SunOS) export PATH="/usr/xpg4/bin:/usr/bin:/usr/sbin:/opt/csw/bin:/opt/csw/sbin:/usr/gnu/bin:$PATH" ;;
esac
echo "[VM guest] Starting test command"
result=0
/bin/sh ci-tests.sh "$1" true || result=$?
echo "[VM guest] Test command finished with status $result"
exit "$result"
EOF
test_pid=$!
wait "$test_pid" || status=$?
test_pid=''
log "Test SSH returned $status after $((SECONDS - test_start))s"
if ! kill -0 "$tunnel_pid" 2>/dev/null; then
    log "Tunnel exited before test session completed" >&2
    if (( status == 0 )); then status=1; fi
fi
if command -v ss >/dev/null && count=$(ss -Htn state established 'sport = :8888' | wc -l); then
    log "Established proxy connections before cleanup: $count"
fi
exit "$status"
