## Unreleased

 * OpenSSL version checks on Solaris could reject a compatible version because the system `sed` does not support `-E`. Version checks, OpenSSL directory detection and certificate issuer matching now work without that option.
 * Fixed a unit test that incorrectly reported a missing OpenSSL executable on FreeBSD and NetBSD.
 * Linux unit tests now install `Date::Parse` from distribution packages. The openSUSE and Rocky Linux jobs also install `xargs`. Portability jobs now fail if shUnit2 reports zero tests or omits the test count.
