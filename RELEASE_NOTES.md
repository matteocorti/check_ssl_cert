## Unreleased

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
