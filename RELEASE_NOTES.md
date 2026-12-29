## check_ssl_cert 2.111.0

### Local certificate verification fix

If you monitor certificate files, upgrade and rerun those checks. Earlier
versions could skip verification when the letters `CRL` appeared in a PEM
certificate or a comment. This could let a weak key pass a `--security-level`
check. The plugin now identifies certificates and revocation lists by their
PEM headers.

### Independent revocation limits (#596)

Use `--ocsp-element N` and `--crl-element N` to limit direct OCSP and CRL
checks independently. This example requires a good OCSP response for the
leaf and verified CRLs for the first three certificates, while checking
expiry across the full chain.

```sh
check_ssl_cert -H example.org --check-chain \
    --require-ocsp --ocsp-element 1 \
    --require-crl --crl-element 3
```

Positions start at 1 for the leaf. Existing chain selection and skips still
apply. If a required method has no selected certificates within its limit,
the plugin returns UNKNOWN. Omitting the new options preserves existing
coverage. OCSP stapling is unchanged.

### Other fixes

* OpenBSD ksh now preserves the monitoring exit code during cleanup.
* LibreSSL handles UTF-8 organization names and supported protocol options
  in `--all` and `--all-local`. Certificate input also works in ksh93 pipelines.
* `--no-proxy` clears inherited proxy settings for OpenSSL and curl.
  IPv4 checks no longer require `ip` or `ifconfig`.
* Solaris fixes cover DER and root certificate detection, Subject Alternative
  Names, DNSSEC, date parsing, grouped options and OpenSSL version checks.
* Bash completion adds `--fingerprint-alg`, `--ignore-dh`,
  `--ignore-ssl-labs-errors`, `--nmap-with-proxy`, and the `bareos`, `h3`
  and `tls` protocols.

### Test coverage

Direct and proxy suites now share 14 operating system targets, six shell
configurations and four TLS builds. Proxy jobs verify Tinyproxy connectivity
before testing. LibreSSL and OpenSSL 1.1.1 skip three STARTTLS cases through
HTTP CONNECT. Selected transport tests tolerate OCSP query errors without
changing the plugin's default revocation policy.
