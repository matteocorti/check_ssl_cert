## check_ssl_cert 2.113.0

### Short diagnostics and endpoint details in JSON

Dashboards can now display `description` directly. For example, a TLS
handshake failure produces the following fields in a JSON report.

```json
{
  "status": "CRITICAL",
  "exit_code": 2,
  "description": "TLS handshake error",
  "hostname": "example.test",
  "port": 443
}
```

The short description omits the default Nagios prefix, endpoint label and
performance data. For network checks, `hostname` identifies the requested
host and `port` gives the effective port as a number. These fields are
`null` for file checks or when unavailable.

The existing `message` field still contains the original Nagios output.
Plain text, performance data and exit codes are unchanged. Existing
integrations can continue to use the same fields and command lines.

## check_ssl_cert 2.112.0

### Cipher grades in JSON reports

Use `--json` with `--check-ciphers A` to read the measured grade directly
from `cipher_grade`. For example, a server that offers a grade C cipher
returns `"cipher_grade": "C"` and fails the grade A requirement. Consumers
can now read the grade without parsing verbose output.

With `--all-addresses`, the field reports the weakest grade measured across
the checked addresses. If no grade was measured, the value is `null`.
Requesting JSON alone does not start a cipher check.

### Timeout handling and tests

BusyBox exit status 143 now counts as a timeout only when the deadline has
elapsed. Unit tests run in parallel, reuse certificate fixtures and use
local TLS servers. The test harness also allows more time for Python TLS
servers to start on macOS.

## check_ssl_cert 2.111.2

Since version 2.104.0, performance optimizations have reduced local certificate
checking time by approximately 65%, making checks up to three times faster.

The plugin splits each PEM chain once into a private temporary directory
and reuses the files for issuer, expiration and OCSP checks. It indexes
potential duplicate certificates once and still verifies their identities
before suppressing duplicate diagnostics.

OpenSSL now reads the split files directly, including for CRL checks.
The plugin reuses cached issuer names and falls back to OpenSSL for complex
names. It also parses subject alternative names and CRL distribution points
with fewer external commands. Ordinary file checks skip unused TLS client
and hostname probes. Explicit tool paths are still validated.

Certificate lifetime calculations use a common reference time per endpoint.
Revocation checks and timeouts continue to read the current clock. Whole
hours and days use shell arithmetic on 64-bit systems. Fractional calculations
retain their configured precision. Empty selection lists and simple text
operations no longer require external filters.

Healthy X.509 certificates now need one expiration check per chain element
instead of three with the default thresholds. The plugin still distinguishes
expired certificates from those inside the critical window. Already expired
certificates can require two extra checks. The plugin also reuses the leaf
certificate text and reads detailed subject fields only when needed.
No configuration changes are required.

QUIC checks now accept `--tls1_3` and exclusions of older protocols without
passing conflicting flags to OpenSSL. This also covers `--all` and
`--all-local`. Selecting another TLS version, SSL or DTLS, or disabling
TLS 1.3 returns CRITICAL before connecting (#602).

The four test suites retain the same operating systems, shells and TLS
versions. CI reuses compiled TLS tools, Tinyproxy and the macOS Nmap
download. New pushes and pull request updates cancel superseded runs.
A separate workflow runs ShellCheck and builds the distribution once for
both Fedora RPM variants.

HTTP/3 header checks now use `--http3-only` with the selected curl.
If the installed curl or libcurl cannot use HTTP/3, the check returns
UNKNOWN and identifies the missing capability. Use `--curl-bin` to select
a compatible build. Certificate-only QUIC checks are unaffected (#601).

Selecting `--protocol h3` now enables QUIC automatically. The existing
`--quic` shorthand still works. If the local OpenSSL client lacks QUIC,
the check returns UNKNOWN before connecting. Combining `--quic` with
another protocol now reports the HTTP/3 requirement (#600).

When checking a QUIC endpoint, the plugin now lets curl negotiate the
transport for OCSP issuer downloads independently. This prevents a failed
issuer download when curl rejects the endpoint's `--http3` option (#599).

## check_ssl_cert 2.111.1

### Faster offline certificate checks

Previously, the plugin could run a DNS lookup to determine whether nmap
needed IPv6 even with `--assume-online --do-not-resolve`. A slow or
unreachable resolver could delay an otherwise local certificate check.

The plugin now skips this lookup when nmap is disabled or unavailable,
when a file check needs no protocol or cipher scan, or when the address
family is already known. Requested scans still run when nmap is available.

No configuration changes are required.
