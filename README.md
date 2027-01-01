# check\_ssl\_cert

 &copy; Matteo Corti, ETH Zurich, 2007-2012.
 &copy; Matteo Corti, 2007-2026.

 see [AUTHORS.md](AUTHORS.md) for the complete list of contributors

![](https://img.shields.io/github/v/release/matteocorti/check_ssl_cert)&nbsp;![](https://img.shields.io/github/downloads/matteocorti/check_ssl_cert/latest/total)&nbsp;![](https://img.shields.io/github/downloads/matteocorti/check_ssl_cert/total)&nbsp;![](https://img.shields.io/github/license/matteocorti/check_ssl_cert)&nbsp;![](https://img.shields.io/github/stars/matteocorti/check_ssl_cert)&nbsp;![](https://img.shields.io/github/forks/matteocorti/check_ssl_cert)


A POSIX shell script (that can be used as a Nagios/Icinga plugin) to check an SSL/TLS connection and certificate

## Usage

```text
Usage: check_ssl_cert -H host [OPTIONS]
       check_ssl_cert -f file [OPTIONS]

Arguments:
   -f,--file file                  Local file path or URI.
                                   With -f you can not only pass a x509
                                   certificate file but also a certificate
                                   revocation list (CRL) to check the
                                   validity period or a Java KeyStore file
   -H,--host host                  Server

Options:
   -A,--noauth                     Ignore authority warnings (expiration
                                   only) to skip requirements for client
                                   certs
      --all                        Enable all the possible optional checks
                                   at the maximum level
      --all-addresses              Check every DNS address using dig
                                   Use -4 or -6 to limit the address family
      --all-local                  Enable all the possible optional checks
                                   at the maximum level (without SSL-Labs)
      --allow-empty-san            Allow certificates without Subject
                                   Alternative Names (SANs)
      --assume-online              Do not check if the port is open
   -C,--clientcert path            Use client certificate to authenticate
   -c,--critical days              Minimum number of days a certificate has
                                   to be valid to issue a critical status.
                                   Can be fractional days, e.g., 0.5, or a
                                   percentage of lifetime remaining, e.g. 10%
                                   Default: 15
      --critical-hours hours       Set the critical threshold in hours
      --critical-chain value       Critical threshold for chain elements
                                   after the leaf. Defaults to --critical.
      --check-chain                Warn on an unnecessary root certificate.
                                   Conflicting duplicates remain critical.
      --check-ciphers grade        Check the offered ciphers (requires nmap)
      --check-ciphers-warnings     Critical if nmap reports a warning for an
                                   offered cipher
      --check-http-headers         Check the HTTP headers for best practices
      --check-ssl-labs-warn grade  SSL Labs grade on which to warn
      --clientpass phrase          Set passphrase for client certificate.
      --configuration file         Read options from the specified file
      --crl-cache dir              Cache CRLs in an existing writable
                                   directory, at most until nextUpdate
      --crl-cache-max-age minutes  Refresh cached CRLs after this many
                                   minutes (default 300, 0 always fetches)
      --crl-element N              Limit CRL checks to elements 1 through N
      --curl-bin path              Path of the curl binary to be used
      --custom-http-header string  Custom HTTP header sent when getting the
                                   cert example: 'X-Check-Ssl-Cert: Foobar=1'
      --default-format             Print the default output format and exit
      --dane                       Verify that valid DANE records exist
                                   (since OpenSSL 1.1.0)
      --dane 211                   Verify that a valid DANE-TA(2) SPKI(1)
                                   SHA2-256(1) TLSA record exists
      --dane 301                   Verify that a valid DANE-EE(3) Cert(0)
                                   SHA2-256(1) TLSA record exists
      --dane 302                   Verify that a valid DANE-EE(3) Cert(0)
                                   SHA2-512(2) TLSA record exists
      --dane 311                   Verify that a valid DANE-EE(3) SPKI(1)
                                   SHA2-256(1) TLSA record exists
      --dane 312                   Verify that a valid DANE-EE(3)
                                   SPKI(1) SHA2-512(1) TLSA record exists
      --date path                  Path of the date binary to be used
   -d,--debug                      Produce debugging output (can be
                                   specified more than once)
      --debug-cert                 Store the retrieved certificates in the
                                   current directory
      --debug-headers              Store the retrieved HTLM headers in the
                                   headers.txt file
      --debug-file file            Write the debug messages to file
      --debug-time                 Write timing information in the
                                   debugging output
      --dig-bin path               Path of the dig binary to be used
      --do-not-resolve             Do not check if the host can be resolved
      --dtls                       Use the DTLS protocol
      --dtls1                      Use the DTLS protocol 1.0
      --dtls1_2                    Use the DTLS protocol 1.2
   -e,--email address              Pattern (extended regular expression) to
                                   match the email address contained in the
                                   certificate. You can specify different
                                   addresses separated by a pipe
                                   (e.g., 'addr1|addr2')
      --ecdsa                      Signature algorithm selection: force ECDSA
                                   certificate
      --element number             Check up to the N cert element from the
                                   beginning of the chain
      --file-bin path              Path of the file binary to be used
      --fingerprint hash           Pattern to match the fingerprint
      --fingerprint-alg algorithm  Algorithm for fingerprint. Default sha1
      --first-element-only         Verify just the first cert element, not
                                   the whole chain
      --force-dconv-date           Force the usage of dconv for date
                                   computations
      --force-perl-date            Force the usage of Perl for date
                                   computations
      --format FORMAT              Format successful checks. Include
                                   %MESSAGE% to also format failures:
                                   '%SHORTNAME% %STATUS% %MESSAGE%'
                                   %MESSAGE% is empty on success.
                                   Unavailable fields expand to empty text.
                                   List of possible variables:
                                   - %CA_ISSUER_MATCHED%
                                   - %CHECKEDNAMES%
                                   - %CN%
                                   - %DATE%
                                   - %DAYS_VALID%
                                   - %DISPLAY_CN%
                                   - %HOST%
                                   - %MESSAGE%
                                   - %OCSP_EXPIRES_IN_HOURS%
                                   - %OPENSSL_COMMAND%
                                   - %PORT%
                                   - %PROTOCOL%
                                   - %SELFSIGNEDCERT%
                                   - %SHORTNAME%
                                   - %SIGALGO%
                                   - %SSL_LABS_HOST_GRADE%
                                   - %STATUS%
                                   See --default-format for the default
      --grep-bin path              Path of the grep binary to be used
   -h,--help,-?                    This help message
      --http-headers-path path     The path to be used to fetch HTTP headers
      --http-use-get               Use GET instead of HEAD (default) for the
                                   HTTP related checks
   -i,--issuer issuer              Pattern (extended regular expression) to
                                   match the issuer of the certificate
                                   You can specify different issuers
                                   separated by a pipe
                                   (e.g., 'issuer1|issuer2')
      --ignore-altnames            Ignore alternative names when matching
                                   pattern specified in -n (or the host name)
      --ignore-connection-problems [state] In case of connection problems
                                   returns OK or the optional state
      --ignore-crl                 Ignore CRLs
      --ignore-dh                  Ignore too small DH keys
      --ignore-exp                 Ignore expiration date
      --ignore-http-headers        Ignore checks on HTTP headers with --all
                                   and --all-local
      --ignore-host-cn             Do not complain if the CN does not match
                                   the host name
      --ignore-incomplete-chain    Do not check chain integrity
      --ignore-maximum-validity    Ignore the certificate maximum validity
      --ignore-ocsp                Do not check revocation with OCSP
      --ignore-ocsp-errors         Continue if the OCSP status cannot be
                                   checked
      --ignore-ocsp-timeout        Ignore OCSP result when timeout occurs
                                   while checking
      --ignore-p256-ca             Do not warn about CA certificates with a
                                   P-256 key in the delivered chain
      --ignore-sct                 Do not check for signed certificate
                                   timestamps (SCT)
      --ignore-sig-alg             Do not check if the certificate was signed
                                   with SHA1 or MD5
      --ignore-ssl-labs-cache      Force a new check by SSL Labs (see -L)
      --ignore-ssl-labs-errors     Ignore errors if SSL Labs is not
                                   accessible or times out
      --ignore-tls-renegotiation   Ignore the TLS renegotiation check
      --ignore-unexpected-eof      Ignore unclean TLS shutdowns
      --inetproto protocol         Force IP version 4 or 6
      --info                       Print certificate information
      --init-host-cache            Initialize the host cache
      --issuer-cert-cache dir      Directory where to store issuer
                                   certificates cache
      --json                       Print a JSON report using Python 3
      --jks-alias alias            Alias name of the Java KeyStore entry
                                   (requires --file)
   -K,--clientkey path             Use client certificate key to authenticate
   -L,--check-ssl-labs grade       SSL Labs assessment (please check
                                   https://www.ssllabs.com/about/terms.html)
      --last-element-only          Check only the last certificate in the
                                   delivered chain
      --lifetime-percentage        Report remaining lifetime percentages
                                   in performance data and Prometheus.
      --long-output list           Append the specified comma separated (no
                                   spaces) list of attributes to the plugin
                                   output on additional lines
                                   Valid attributes are:
                                     enddate, startdate, subject, issuer,
                                     modulus, serial, hash, email, ocsp_uri
                                     and fingerprint.
                                   'all' will include all the available
                                   attributes.
   -m,--match                      Pattern to match the CN or AltName
                                   (can be specified multiple times)
                                   For an IP target, explicit matches replace
                                   the automatic IP address check.
      --minimum-validity days      Minimum total leaf lifetime in days
      --maximum-validity [days]    The maximum validity of the certificate
                                   must not exceed 'days' (default 397)
                                   This check is automatic for HTTPS
      --nmap-bin path              Path of the nmap binary to be used
      --nmap-with-proxy            Allow nmap to be used with a proxy
      --no-perf                    Do not show performance data
      --no-proxy                   Ignore the http_proxy and https_proxy
                                   environment variables
      --no-proxy-curl              Ignore the http_proxy and https_proxy
                                   environment variables for curl
      --no-proxy-s_client          Ignore the http_proxy and https_proxy
                                   environment variables for openssl s_client
      --no-ssl2                    Disable SSL version 2
      --no-ssl3                    Disable SSL version 3
      --no-tls1                    Disable TLS version 1
      --no-tls1_1                  Disable TLS version 1.1
      --no-tls1_2                  Disable TLS version 1.2
      --no-tls1_3                  Disable TLS version 1.3
      --not-issued-by issuer       Check that the issuer of the certificate
                                   does not match the given pattern
      --not-valid-longer-than days Critical if any checked certificate has
                                   more than this many days remaining
   -o,--org org                    Pattern to match the organization of the
                                   certificate
      --ocsp-critical hours        Minimum number of hours an OCSP response
                                   has to be valid to issue a critical status
      --ocsp-element N             Limit direct OCSP to elements 1 through N
      --ocsp-max-age hours         Limit status age with --require-ocsp
      --ocsp-warning hours         Minimum number of hours an OCSP response
                                   has to be valid to issue a warning status
      --openssl path               Path of the openssl binary to be used
      --path path                  Set the PATH variable to 'path'
   -p,--port port                  TCP port number (default 443)
      --precision digits           Number of decimal places for durations:
                                   defaults to 0 if critical or warning are
                                   integers, 2 otherwise
   -P,--protocol protocol          Use the specific protocol:
                                   dns, ftp, ftps, http, https (default),
                                   h2 (HTTP/2), h3 (HTTP/3), imap, imaps,
                                   irc, ircs, ldap, ldaps, mqtts, mysql,
                                   pop3, pop3s, postgres, sieve, sips, smtp,
                                   smtps, tds, tls, xmpp, xmpp-server, bareos
                                   ftp, imap, irc, ldap, pop3, postgres,
                                   sieve, smtp: switch to TLS using StartTLS,
                                   bareos/tls: daemon TLS handshake only.
      --password source            Password source for a local certificate,
                                   see the PASS PHRASE ARGUMENTS section
                                   openssl(1)
      --prometheus                 Generate Prometheus/OpenMetrics output
      --proxy proxy                Set http_proxy and the s_client -proxy
                                   option
      --python-bin path            Path of the python binary to be used
      --quic                       Use HTTP/3 over QUIC (like --protocol h3)
   -q,--quiet                      Do not produce any output
   -r,--rootcert path              Root certificate or directory to be used
                                   for certificate validation
      --require-client-cert [list] The server must accept a client
                                   certificate. 'list' is an optional comma
                                   separated list of expected client
                                   certificate CAs
      --require-dnssec             Require DNSSEC
      --require-http-header header Require the specified HTTP header
                                    (e.g., strict-transport-security)
      --require-no-http-header header Require the absence of the specified
                                   HTTP header (e.g., X-Powered-By)
      --require-no-ssl2            Critical if SSL version 2 is offered
      --require-no-ssl3            Critical if SSL version 3 is offered
      --require-no-tls1            Critical if TLS 1 is offered
      --require-no-tls1_1          Critical if TLS 1.1 is offered
      --require-no-tls1_2          Critical if TLS 1.2 is offered
      --only-element number        Check just certificate N (1-based)
      --require-crl                Require a verified CRL per certificate
      --require-ocsp               Require a verified good OCSP response
      --require-ocsp-stapling      Require OCSP stapling
      --require-ocsp-stapling-legacy Skip staple signature verification
      --require-purpose usage      Require the specified key usage (can be
                                   specified more then once)
      --require-purpose-critical   The key usage must be critical
      --resolve-over-http [server] Resolve the host over HTTP using Google or
                                   the specified server
      --resolve ip                 Provide a custom IP address for the
                                   specified host
      --rootcert-dir path          Root directory to be used for certificate
                                   validation
      --rootcert-file path         Root certificate to be used for
                                   certificate validation
      --rsa                        Signature algorithm selection: force RSA
                                   certificate
      --security-level number      Apply the OpenSSL security level to TLS
                                   and certificate files. Level 2 rejects
                                   RSA keys shorter than 2048 bits.
                                   See SSL_CTX_set_security_level(3) for a
                                   description of what each level means
   -s,--selfsigned                 Allow self-signed certificates
      --serial serialnum           Pattern to match the serial number
      --show-chain                 Show the entire delivered chain
      --show-timings               Show phase timings in milliseconds
      --skip-element number        Skip certificate N (1-based, repeatable)
      --sni name                   Set the TLS SNI (Server Name Indication)
                                   extension in the ClientHello message to
                                   'name'
      --ssl-labs-email email       Use SSL Labs API v4 with a registered
                                   email address (see -L)
      --ssl2                       Force SSL version 2
      --ssl3                       Force SSL version 3
   -t,--timeout seconds            Timeout after the specified time
                                   (defaults to 120 seconds)
      --temp dir                   Directory where to store the temporary
                                   files
      --terse                      Terse output
      --tls1                       Force TLS version 1
      --tls1_1                     Force TLS version 1.1
      --tls1_2                     Force TLS version 1.2
      --tls1_3                     Force TLS version 1.3
   -u,--url URL                    HTTP request URL
      --user-agent string          User agent that shall be used for HTTPS
                                   connections
   -v,--verbose                    Verbose output (can be specified more than
                                   once)
   -V,--version                    Version
   -w,--warning days               Minimum number of days a certificate has
                                   to be valid to issue a warning status.
                                   Can be fractional days, e.g., 0.5, or a
                                   percentage of lifetime remaining, e.g. 10%
                                   Default: 20
      --warning-hours hours        Set the warning threshold in hours
      --warning-remaining-seconds seconds
                                   Set the warning threshold in seconds
      --warning-chain value        Warning threshold for chain elements
                                   after the leaf. Defaults to --warning.
      --xmpphost name              Specify the host for the 'to' attribute
                                   of the stream element
   -4                              Force IPv4
   -6                              Force IPv6

Deprecated options:
      --altnames                   Match the pattern specified in -n with
                                   alternate names too (enabled by default)
   -n,--cn name                    Pattern to match the CN or AltName
                                   (can be specified multiple times)
      --crl                        Check revocation via CRL (enabled by
                                   default)
      --curl-user-agent string     User agent that curl shall use to obtain
                                   the issuer cert
      --days days                  Minimum number of days a certificate has
                                   to be valid
                                   (see --critical and --warning)
   -N,--host-cn                    Match CN with the host name
                                   (enabled by default)
      --no_ssl2                    Disable SSLv2 (deprecated use --no-ssl2)
      --no_ssl3                    Disable SSLv3 (deprecated use --no-ssl3)
      --no_tls1                    Disable TLSv1 (deprecated use --no-tls1)
      --no_tls1_1                  Disable TLSv1.1 (deprecated use
                                   --no-tls1_1)
      --no_tls1_2                  Disable TLSv1.1 (deprecated use
                                   --no-tls1_2)
      --no_tls1_3                  Disable TLSv1.1 (deprecated use
                                   --no-tls1_3)
      --ocsp                       Check revocation via OCSP (enabled by
                                   default)
      --require-hsts               Require HTTP Strict Transport Security
                                   (deprecated use --require-security-header
                                   strict-transport-security)
      --require-san                Require the presence of a Subject
                                   Alternative Name
                                   extension
      --require-security-header header require the specified HTTP
                                   security header (e.g., X-Frame-Options)
                                   (deprecated use --require-http-header)
      --require-security-headers   Require all the HTTP security headers:
                                     Content-Security-Policy
                                     Permissions-Policy
                                     Referrer-Policy
                                     strict-transport-security
                                     X-Content-Type-Options
                                     X-Frame-Options
      --require-security-headers-path path the path to be used to fetch HTTP
                                   security headers
      --require-x-frame-options [path] Require the presence of the
                                   X-Frame-Options HTTP header
                                   'path' is the optional path to be used
                                   in the URL to check for the header
                                   (deprecated use --require-security-header
                                   X-Frame-Options and
                                   --require-security-headers-path path)
   -S,--ssl version                Force SSL version (2,3)
                                   (see: --ssl2 or --ssl3)

Report bugs to https://github.com/matteocorti/check_ssl_cert/issues
```

## Certificate selection and revocation

Certificate positions start at 1 and follow the order sent by the server.
Use `--element 3` to check certificates 1 through 3 or `--only-element 3` to
check certificate 3 alone. `--skip-element` removes positions without
extending the range. Empty selections return UNKNOWN. Choose only one of
`--element`, `--only-element`, `--first-element-only` and `--last-element-only`.
Leaf hostname and trust checks still apply.

To require direct OCSP for the leaf and CRLs for the first three certificates
while checking expiry across the entire chain, use one invocation:

```sh
check_ssl_cert -H example.org --check-chain \
    --require-ocsp --ocsp-element 1 \
    --require-crl --crl-element 3
```

Both limits are inclusive and apply to optional and required checks. A limit
alone does not make a check mandatory. Omit either limit to check all
selected certificates with that method. A limit beyond the chain length
does not require additional certificates. OCSP stapling is independent.

The limits use the original positions within the global selection. For
example, `--skip-element 2 --crl-element 3` checks CRLs for positions 1 and 3.
If the selection leaves no certificate for a required method, the result is
UNKNOWN. For example, `--only-element 2 --require-ocsp --ocsp-element 1`
cannot satisfy the requested policy.

**Upgrade note.** `--ignore-exp` now skips expiration checks while keeping
CRL and OCSP checks active. `--first-element-only` checks the leaf for
revocation. For offline files, explicitly add `--ignore-crl --ignore-ocsp`
if revocation lookups are unwanted.

* `--require-crl` requires OpenSSL to verify a current CRL against the
  configured trust store for each selected certificate within the CRL limit.
* `--require-ocsp` requires a verified good direct response for every
  selected certificate within the OCSP limit. OpenSSL verifies the signature
  and validity window.
  Without `nextUpdate`, the maximum age since `thisUpdate` is 24 hours.
  Use `--ocsp-max-age hours` to impose an additional limit (fractional hours
  allowed, minimum one second). For the previous policy, specify
  `--require-ocsp --ocsp-max-age 24`. This does not affect stapling. Use
  `--ocsp-element 1` for leaf-only direct OCSP. Missing distribution points,
  unavailable status and failed verification are critical in strict mode.
* `--require-ocsp-stapling` requires a live TLS endpoint and an OpenSSL
  client supporting `-ocsp_check_leaf` (3.6 or later). Older clients return
  UNKNOWN. The staple must identify the leaf, report good status and include
  current This Update and Next Update dates. The optional OCSP warning
  and critical thresholds are in hours.
* `--require-ocsp-stapling-legacy` requests a staple with `s_client -status`
  and checks the leaf serial number, status and dates without verifying the
  OCSP signature. Use it only if this weaker check is acceptable. The two
  stapling modes are mutually exclusive. There is no automatic fallback.

Direct OCSP checks use `openssl ocsp` independently of stapling and do
not require OpenSSL 3.6. Use `-v` to see responder and verification errors.

## Short-lived certificates and reports

```sh
check_ssl_cert -H example.com --warning-hours 12 --critical-hours 2
check_ssl_cert -H example.com --warning-remaining-seconds 900 --critical-hours 0.1
check_ssl_cert -H example.com --minimum-validity 7 --show-chain --show-timings
check_ssl_cert -H example.com --json --show-timings --lifetime-percentage
```

Hour and second options replace the corresponding standard thresholds.
Specify both when using short windows because the default critical threshold
remains 15 days. Fractions are truncated to whole seconds. Minimum and maximum
validity compare the full leaf lifetime to the limits in days.

`--json` requires Python 3 and preserves the monitoring exit code. The JSON
object preserves the Nagios text in `message`, including performance data.
Use `description` for the short diagnostic without the default status prefix,
endpoint or performance data. For network checks, `hostname` identifies the
requested host and `port` is the numeric service port. These fields are
`null` for file checks or when unavailable. For example, a handshake
failure can return the following fields (other fields omitted).

```json
{
  "status": "CRITICAL",
  "exit_code": 2,
  "message": "SSL_CERT_CRITICAL example.test:443: TLS handshake error ",
  "description": "TLS handshake error",
  "hostname": "example.test",
  "port": 443
}
```

The report also includes `chain` and `cipher_grade`. With `--check-ciphers`,
`cipher_grade` is the weakest measured grade (A through F) across checked
addresses. It is `null` when no grade was obtained. When present,
`performance` lists metric names and values with units. `timings_ms` records
phase, address and duration when requested. Chain entries include the address,
original position, subject, issuer and validity dates, even for positions
excluded from expiration checks. The text form is available via `--show-chain`.
Timing data includes completed stages and total runtime. Without Perl
Time::HiRes the clock has one-second resolution. These reports cannot be
combined with `--prometheus`.

## Expiration thresholds

To warn when a server certificate has 25% of its lifetime left and go
critical at 10%, while checking the rest of the chain at 30 and 15 days, run

```sh
check_ssl_cert -H example.com --warning 25% --critical 10% \
    --warning-chain 30 --critical-chain 15 --lifetime-percentage
```

The first certificate uses `--warning` and `--critical`. Every later certificate
inherits each threshold independently unless you specify the corresponding
chain option. Each threshold accepts whole or fractional days or a percentage
of the individual certificate's lifetime. The plugin returns `UNKNOWN` if
the effective warning threshold is lower than the critical threshold.

For X.509 certificates, the plugin checks the largest active threshold
first. A certificate valid beyond that threshold needs only one OpenSSL
expiration check, plus a compatibility probe once per run. For a certificate
inside the critical window, the plugin also checks whether it has already
expired so the diagnostic stays specific. With both thresholds set to zero,
it still checks for expiration.

Chain positions keep their original numbers with `--skip-element` and
`--last-element-only`. A single certificate and a CRL use the standard
thresholds. Chain overrides leave trust and revocation checks unchanged.

The plugin splits the chain once per endpoint in a private directory under
the configured temporary directory. It removes the split files during
cleanup. The original position of each certificate determines its filename
and its place in the report. Repeated subject and issuer names only identify
candidates for duplicate checks.

OpenSSL reads the split files directly for expiry and revocation checks.
The plugin reuses cached issuer names when it can separate their fields
unambiguously. For quoted, escaped or multi-valued names it asks OpenSSL
to print each field on a separate line. Ordinary offline checks skip TLS
client probes. The plugin looks for timeout tools when it first needs to
run a command with a time limit.

Reported validity intervals for a chain use one reference time. OCSP and
CRL freshness checks and execution timeouts use independent clock readings.
Integer hour and day conversions use shell arithmetic on 64-bit systems.
Keep `bc` installed for fractional precision and other calculations.

For example, a cross-signed CA with 396 days left out of 2,779 has 14.25%
remaining. The default inheritance would trigger the 25% warning. With the
options above, the CA first triggers a warning at 30 days.

### Remaining lifetime metrics

Add `--lifetime-percentage` to report `lifetime_chain_elem3=14.25%` alongside
the existing day metrics. With `--prometheus` the corresponding gauge is
`cert_lifetime_percent_chain_elem{cn="example.com", element="3"} 14.25`.
The value is bounded between 0 and 100 and rounded to two decimal places.
Alert decisions use seconds. Omitting the flag keeps the existing metric set.

## Configuration

Command line options can be specified in a configuration file (```${HOME}/.check_ssl_certrc```). For example

```text
$ cat ${HOME}/.check_ssl_certrc
--verbose
--critical 20
--warning 40
```

Options specified in the configuration file are read before processing the arguments and can be overridden.

## Expect & timeout

check\_ssl\_cert requires [```expect```](http://en.wikipedia.org/wiki/Expect) or [```timeout```](https://man7.org/linux/man-pages/man1/timeout.1.html) to enable timeouts. If ```expect``` or ```timeout``` are not present on your system, timeouts will be disabled.

## HTTP/3 header checks

```sh
check_ssl_cert -H example.org --protocol h3 --require-http-header strict-transport-security
```

HTTP/3 header checks use the selected curl with `--http3-only` and never
fall back to HTTP/2. If curl or its linked libcurl lacks this capability,
the plugin returns UNKNOWN. Use `--curl-bin` to select a compatible build.
A certificate-only QUIC check does not require HTTP/3 support in curl.

Both `--quic` and `--protocol h3` use TLS 1.3. You can keep `--tls1_3` and
options such as `--no-tls1_2` in a shared configuration. The plugin omits
these redundant flags when calling OpenSSL for QUIC. Selecting another
version or specifying `--no-tls1_3` returns CRITICAL.

## Virtual servers

check\_ssl\_cert supports the servername TLS extension in ```ClientHello```
if the installed OpenSSL version provides it. This is needed if you
are checking a server with virtual hosts.

## Cipher checks

Explicit `--check-ciphers` and `--check-ciphers-warnings` return UNKNOWN if
nmap is missing or disabled, including with `--assume-online`. If only
`--all` or `--all-local` enables these checks, the plugin skips them when
nmap is unavailable. With a proxy, cipher checks still return CRITICAL
unless you specify `--nmap-with-proxy`.

## SSL Labs

Use `--ssl-labs-email` with `-L`, `--check-ssl-labs` or `--all` to request
an assessment through SSL Labs API v4. First [register your organization
email with Qualys](https://github.com/ssllabs/ssllabs-scan/blob/master/ssllabs-api-docs-v4.md#register-for-scan-api-initiation-and-result-fetching-)
and review the [SSL Labs terms](https://www.ssllabs.com/about/terms.html).

```sh
check_ssl_cert -H www.example.org -L A --ssl-labs-email monitoring@example.org
```

The plugin sends the registered address in the HTTP `email` header on
every assessment request. It does not register the address automatically.
Without an address, it uses the deprecated v3 API and warns on stderr.
Use `--ignore-ssl-labs-cache` to request a fresh assessment.

## Root Certificate

The root certificate corresponding to the checked certificate must be
available to OpenSSL or must be specified with the `-r cabundle` or
`--rootcert cabundle` option, where ```cabundle``` is either a file for `-CAfile`
or a directory for `-CApath`.

On macOS the root certificates bundle is stored in the Keychain and
OpenSSL will complain with:

```text
verification error: unable to get local issuer certificate
```

The bundle can be extracted with:

```text
$ sudo security find-certificate -a \
  -p /System/Library/Keychains/SystemRootCertificates.keychain > cabundle.crt
```

and then submitted to `check_ssl_cert` with the `-r,--rootcert path` option

```text
 ./check_ssl_cert -H www.google.com -r ./cabundle.crt
```

## Quoting in Nagios

An asterisk ```*``` is automatically escaped by nagios. If you need to specify an option (e.g., ```--cn```) with an argument containing an asterisk you need to enclose it in double quotes (e.g., ```''*.github.com''```)

## bash completion and caching

Once the host name cache (```${HOME}/.check_ssl_cert-cache```) is initialized (with the ```--init-host-cache``` option), every specified host is cached.

The host name cache is a plain text file which contains an host name per line. Each time a new host is specified, it is automatically added to the cache. The file can be edited with a text editor (to delete or edit entries).

When using bash completion with the ```--host``` command line option the cache is then read and used as a suggestion.

## Development

### Testing

Documentation-only pushes and pull requests run Codespell alone. Changes to
the plugin, shared test helpers or build inputs run all four test workflows.
Unit and integration test changes trigger their respective direct and proxy
suites. Changes to the proxy setup alone trigger only the two proxy suites.
When adding a test fixture, include its path in the relevant workflows.
Manual runs and daily integration runs are independent of these filters.

To run the test suite you will need [shUnit2](https://github.com/kward/shunit2)

* Manual install: [github](https://github.com/kward/shunit2)
* macOS with [Homebrew](https://brew.sh): ```brew install shunit2```
* Debian, Ubuntu: ```apt-get install shunit2```
* Fedora: ```dnf install shunit2```

Run ```make test``` to execute the whole test suite.

Run `make unit_tests` to run just the unit tests. By default, Make and CI
split them between two processes with separate temporary directories and
print each group's log together. Use `make unit_tests UNIT_TEST_JOBS=1`
to run them serially. Running `./unit_tests.sh` directly from `test/`
also keeps the original serial order.

Run `make integration_tests` locally with proxy variables unset for direct
connections. For proxy integration tests, install Tinyproxy, leave loopback
port 8888 free and run `make integration_tests_with_proxy`.

Both integration workflows run daily at 07:42 UTC and use the same
operating systems, shells and TLS builds. Both require external services.
To run one workflow manually, choose the corresponding command.

* Direct connections — `gh workflow run integration_tests.yml --ref master`
* Through Tinyproxy — `gh workflow run integration_tests_with_proxy.yml --ref master`

Each proxy job checks access to Tinyproxy before starting the suite.
The IMAP and SMTP STARTTLS cases require a TLS client that establishes
the HTTP CONNECT tunnel before starting the mail protocol. The proxy suite
skips these three cases on LibreSSL and OpenSSL 1.1.1. IMAPS, POP3S and
SMTPS still run. Selected proxy transport tests use `--ignore-ocsp-errors`
so an unreachable OCSP responder does not fail an unrelated protocol check.
The proxy SMTP, submission, SMTPS and IPv4 tests retry once after two
seconds if certificate retrieval times out or the target name fails to
resolve. Both attempts are logged. Certificate errors fail immediately.

On macOS, use Homebrew OpenSSL 3 and Nmap for integration tests
(`brew install openssl@3 nmap` and `export PATH="$(brew --prefix openssl@3)/bin:$PATH"`).

For local proxy unit tests, install Tinyproxy and run `make unit_tests_with_proxy`
with port 8888 available on loopback. This target also accepts
`UNIT_TEST_JOBS=1` and stops its own Tinyproxy process on exit.

To run only the proxy unit test workflow on GitHub, use
`gh workflow run unit_tests_with_proxy.yml --ref master`.
It shares the regular unit test matrix across Linux, macOS, BSD, Solaris,
OmniOS, shells and TLS libraries. Each test job checks access to Tinyproxy
before starting.

### CI builds and caches

On pushes and pull requests, a newer run supersedes an older run of the
same workflow on the same ref. Manual and scheduled runs remain independent.
The four test suites share cached OpenSSL and LibreSSL installations and
Tinyproxy binaries. Changing a TLS archive checksum or the corresponding
build script invalidates its cache. The macOS jobs cache the Intel Nmap
download and verify its checksum before extraction.

The **Distribution and RPM checks** workflow runs ShellCheck once and
builds both source archives. It checks their contents and passes the same
gzip archive to the Fedora builds with and without Bash completion.
Run `gh workflow run checks.yml --ref master` to request these checks
separately. The RPM publishing workflow is unchanged.

To enable debugging output for the tests set the ```TEST_DEBUG``` environment variable to ```--debug```:

```text
export TEST_DEBUG=--debug
make test
```

With ```make disttest``` you can check the formatting of the files (e.g. tabs and blanks at the end of the lines) and run ShellCheck to lint the scripts.

With ```make codespell``` ypu can perform a spell check on the code and documentation.

To run a single test:

* set the ```SHUNIT2``` environment variable with the location of the shUnit2 binary
* change the directory to the test suite: ```cd test```
* execute the test suite with the tests to be run as argument after ```--```. For example ```./unit_tests.sh -- testName```

## Documentation

The majority of the documentation files are written using the [GitHub Flavored Markdown](https://github.github.com/gfm/) language.

## Supporters

We are very grateful to our amazing supporters and sponsors!

* [Łukasz Wąsikowski](https://github.com/IdahoPL)
* [Claus-Theodor Riegg](https://github.com/crigertg)
* [wols](https://github.com/wols)
* [Netzkommune](https://github.com/netzkommune)
* [Nicolas Wimmer](https://github.com/naiz0)

If you'd like to support this script, please visit [our sponsorship page](https://github.com/sponsors/matteocorti) on GitHub.

## Bugs

Report bugs to [https://github.com/matteocorti/check_ssl_cert/issues](https://github.com/matteocorti/check_ssl_cert/issues)
