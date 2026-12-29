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
export LC_ALL=C SHUNIT2="$PWD/ci-shunit2/shunit2"
cd test
command -v xargs >/dev/null || { echo "shUnit2 requires xargs" >&2; exit 1; }
command -v awk >/dev/null || { echo "check_ssl_cert requires awk" >&2; exit 1; }
command -v cmp >/dev/null || { echo "Issuer tests require cmp" >&2; exit 1; }
log=$(mktemp)
trap 'rm -f "$log"' EXIT
status=0
SHUNIT_COLOR=none "$suite" >"$log" 2>&1 || status=$?
cat "$log"
[ "$status" -eq 0 ] || exit "$status"
# Some shells return zero even when shUnit2 reports failures.
if grep -q '^FAILED (failures=' "$log"; then
  exit 1
fi
if ! grep -E '^Ran [1-9][0-9]* tests?[.]$' "$log" >/dev/null; then
  echo "shUnit2 did not report a positive test count" >&2
  exit 1
fi
