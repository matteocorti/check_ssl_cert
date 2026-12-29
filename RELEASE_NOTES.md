## Unreleased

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
