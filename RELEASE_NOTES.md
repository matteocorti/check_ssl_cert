 * **Upgrade note.** `--ignore-exp` and `--first-element-only` now retain revocation checks. For offline files, use `--ignore-crl --ignore-ocsp` to disable both explicitly.
 * `--require-ocsp-stapling` now requires OpenSSL 3.6 or later with `-ocsp_check_leaf`. Unsupported clients return UNKNOWN. Use `--require-crl` and `--require-ocsp` for strict checks of each selected certificate.
 * `--only-element N` selects one certificate. Skipping an element no longer extends the requested range. Invalid indices and empty selections return UNKNOWN.
 * `--minimum-validity` and `--maximum-validity` compare full leaf lifetimes in seconds. Use `--warning-hours`, `--critical-hours` or `--warning-remaining-seconds` for short-lived certificates.
 * `--json` (Python 3), `--show-chain` and `--show-timings` add optional reporting. The plugin reuses certificate attributes within each check.
 * Duplicate file entries must match subject, issuer, public key and SANs before a valid certificate can suppress an expiration alert.
