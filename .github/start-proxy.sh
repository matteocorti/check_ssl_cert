#!/bin/sh
# One loopback-only proxy per runner. Keep package installation off the proxy.
set -eu
conf="$PWD/test/tinyproxy.conf"
cd "$RUNNER_TEMP" || exit 1
if [ ! -x "$RUNNER_TEMP/proxy-bin/tinyproxy" ]; then
    curl -fsSL --retry 3 https://github.com/tinyproxy/tinyproxy/releases/download/1.11.3/tinyproxy-1.11.3.tar.gz -o tinyproxy.tar.gz
    echo '9bcf46db1a2375ff3e3d27a41982f1efec4706cce8899ff9f33323a8218f7592  tinyproxy.tar.gz' | shasum -a 256 -c -
    tar xzf tinyproxy.tar.gz
    cd tinyproxy-1.11.3 || exit 1
    ./configure --disable-manpage_support --disable-regexcheck
    make -C src -j 3
    mkdir -p "$RUNNER_TEMP/proxy-bin"
    cp src/tinyproxy "$RUNNER_TEMP/proxy-bin/tinyproxy"
fi
"$RUNNER_TEMP/proxy-bin/tinyproxy" -d -c "$conf" </dev/null >"$RUNNER_TEMP/tinyproxy.log" 2>&1 &
pid=$!
echo "TEST_PROXY_PID=$pid" >> "$GITHUB_ENV"
for _ in 1 2 3 4 5; do
    if ! kill -0 "$pid" 2>/dev/null; then break; fi
    if curl --noproxy '' -x http://127.0.0.1:8888 -fs --max-time 2 http://tinyproxy.stats/ >/dev/null; then
        exit 0
    fi
    sleep 1
done
cat "$RUNNER_TEMP/tinyproxy.log" >&2
exit 1
