## Unreleased

Local certificate checks now distinguish certificates from revocation lists
by their PEM headers. Previously, the letters `CRL` in certificate data or
comments could cause verification to be skipped, including the key strength
check requested by `--security-level`.

Organization checks now read UTF-8 names on LibreSSL even when the default
subject output is empty. Bash completion includes `--fingerprint-alg`,
`--ignore-dh`, `--ignore-ssl-labs-errors`, `--nmap-with-proxy` and the
`bareos`, `h3` and `tls` protocols.

Proxy integration tests use a local certificate for the UTF-8 organization
check and a SIPS endpoint that accepts clients without certificates.
LibreSSL and OpenSSL 1.1.1 skip three STARTTLS cases through HTTP CONNECT.
Selected transport tests tolerate OCSP query errors. The plugin's default
revocation policy is unchanged.

DNSSEC checks now work with Solaris grep. macOS integration tests
use OpenSSL 3 and Nmap. OpenBSD, Solaris and OmniOS integration tests
load Date::Parse from the test workspace. Solaris and OmniOS use
unprivileged Nmap scans.

IPv4 checks with `-4` or `--inetproto 4` no longer require IPv6 interface
detection. This fixes the UNKNOWN result on minimal Rocky Linux containers.

Daily and manually triggered integration tests with and without a proxy use the
same 14 operating system targets, six shell configurations and four TLS
builds as the unit tests. These tests depend on live external services.

The proxy workflow now runs unit tests across the same 14 operating system
targets, six shell configurations and four TLS builds as the regular workflow.
Each test job verifies access to Tinyproxy before running the suite.
The two Fedora RPM builds remain separate packaging checks.

## 2.111.0

### Independent revocation limits (#596)

Use one command to require a good direct OCSP response for the leaf and
verified CRLs for certificates 1 through 3, while checking expiry across
the full chain:

```sh
check_ssl_cert -H example.org --check-chain \
    --require-ocsp --ocsp-element 1 \
    --require-crl --crl-element 3
```

Each limit is a positive, one-based chain position. Global selection and
skips still apply. If no selected certificate falls within a required
method’s limit, the check returns UNKNOWN. Without the new options,
revocation coverage is unchanged. Stapling is unaffected.

### Portability and testing

 * Fixed an OpenBSD ksh bug that could return exit code 0 after reporting CRITICAL. Cleanup now preserves all four Nagios status codes.
 * Fixed certificate input handling in ksh93 pipelines. The `--all` and `--all-local` presets now select supported protocol switches on LibreSSL.
 * The macOS workflows use system tools and pinned shUnit2 without Homebrew or CPAN setup. Both proxy suites start a local Tinyproxy instance. Tests that require nmap can be skipped on macOS.
 * Expanded test coverage across operating systems, shells, OpenSSL versions and LibreSSL.

 * Solaris could report valid DER certificates as invalid because its `file` command rejects `-L` and `-b`. Certificate and root CA checks now retry without those options.
 * Unit and RPM test titles now use the standard spelling and capitalization of Linux distribution names. The Docker images are unchanged.
 * `--no-proxy` now clears inherited proxy settings before building OpenSSL and curl commands. This prevents connections to an unreachable proxy when a direct connection was requested.
 * On Solaris, certificate checks now read Subject Alternative Names without `grep -A` and prefer GNU `date` when installed. The script verifies BSD date parsing before using it and can fall back to Perl `Date::Parse`.
 * Local DANE tests now bypass proxies and host discovery. Unit and RPM job titles omit `:latest` while Docker still uses the same images.
 * Grouped options such as `-vvv` and certificate algorithm checks now work with Solaris `grep`, which lacks `-o` and `-m`. Numeric comparisons now use POSIX `bc` syntax.
 * Certificate generation in the unit tests now uses an explicit OpenSSL configuration. This prevents issuer tests from failing on NetBSD when `/etc/openssl/openssl.cnf` is absent.
 * OpenSSL version checks on Solaris could reject a compatible version because the system `sed` does not support `-E`. Version checks, OpenSSL directory detection and certificate issuer matching now work without that option.
 * Fixed a unit test that incorrectly reported a missing OpenSSL executable on FreeBSD and NetBSD.
 * Linux unit tests now install `Date::Parse` from distribution packages. The openSUSE and Rocky Linux jobs install `findutils` and `diffutils` for `xargs` and `cmp`. The openSUSE job also installs `gawk`. Portability jobs check for all three commands (`xargs`, `cmp` and `awk`) before running tests. Portability jobs now fail if shUnit2 reports zero tests or omits the test count.
