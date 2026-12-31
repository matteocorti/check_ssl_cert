#!/bin/sh
set -e
case "${1:-unit}" in
    unit) suite=./unit_tests.sh ;;
    integration) suite=./integration_tests.sh ;;
    *) echo "Unknown test suite: $1" >&2; exit 1 ;;
esac
if [ "${2:-false}" = true ]; then
    # Check from inside the test environment, including VM port forwarding.
    export http_proxy=127.0.0.1:8888
    curl --noproxy '' -fsS --max-time 5 http://tinyproxy.stats/ >/dev/null || {
        echo "The test proxy is unreachable at $http_proxy" >&2
        exit 1
    }
    echo "Verified test proxy at $http_proxy"
fi
if [ "$suite" = ./integration_tests.sh ]; then
    case "$(uname -s)" in
        OpenBSD | SunOS)
            export PERL5LIB="$PWD/ci-timedate/usr/share/perl5${PERL5LIB:+:$PERL5LIB}"
            perl -MDate::Parse -e 1
            ;;
    esac
    # SunOS guests cannot capture packets on net0.
    if [ "$(uname -s)" = SunOS ]; then
        export NMAP_UNPRIVILEGED=1
    fi
fi
uname -a
openssl version
export LC_ALL=C SHUNIT2="${SHUNIT2:-$PWD/ci-shunit2/shunit2}"
cd test
command -v xargs >/dev/null || { echo "shUnit2 requires xargs" >&2; exit 1; }
command -v awk >/dev/null || { echo "check_ssl_cert requires awk" >&2; exit 1; }
command -v cmp >/dev/null || { echo "Issuer tests require cmp" >&2; exit 1; }
work=$(mktemp -d "${TMPDIR:-/tmp}/check-tests.XXXXXX")
trap 'rm -rf "$work"' EXIT

check_result() {
    cat "$1"
    [ "$2" -eq 0 ] || return "$2"
    # Some shells return zero even when shUnit2 reports failures.
    if grep -q '^FAILED (failures=' "$1"; then
        return 1
    fi
    count=$(awk '/^Ran [1-9][0-9]* tests?[.]$/ {print $2}' "$1")
    if [ -z "$count" ] || [ "$count" != "${3:-$count}" ]; then
        echo "Unexpected shUnit2 test count: ${count:-missing} (expected ${3:-a positive count})" >&2
        return 1
    fi
}

export SHUNIT_COLOR=none
# Run the suite executable directly so CI's choice of shell is preserved.
# Alternate tests in source order, including functions with subshell bodies.
start_group() {
    group=$1
    mkdir "$work/$group"
    set --
    while IFS= read -r name; do
        set -- "$@" "$name"
    done <"$work/$group.list"
    group_count=$#
    [ "$group_count" -gt 0 ] || exit 1
    TMPDIR="$work/$group" "$suite" -- "$@" >"$work/$group.log" 2>&1 &
    group_pid=$!
}

if [ "$suite" = ./unit_tests.sh ] && [ "${UNIT_TEST_JOBS:-2}" = 2 ]; then
    awk '/^test[[:alnum:]_]+[[:space:]]*[(][)]/ {
        sub(/[[:space:]]*[(].*/, "")
        if (n++ % 2) print > second
        else print > first
    }' first="$work/1.list" second="$work/2.list" "$suite"

    start_group 1
    first_pid=$group_pid
    first_count=$group_count
    start_group 2
    trap 'kill "$first_pid" "$group_pid" 2>/dev/null || :; exit 1' HUP INT TERM

    # Always collect both logs and fail on missing tests or either failure.
    first_status=0
    second_status=0
    wait "$first_pid" || first_status=$?
    wait "$group_pid" || second_status=$?
    trap - HUP INT TERM
    result=0
    echo 'Unit test group 1/2'
    check_result "$work/1.log" "$first_status" "$first_count" || result=1
    echo 'Unit test group 2/2'
    check_result "$work/2.log" "$second_status" "$group_count" || result=1
    exit "$result"
fi

status=0
"$suite" >"$work/suite.log" 2>&1 || status=$?
check_result "$work/suite.log" "$status"
