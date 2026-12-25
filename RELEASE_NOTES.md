 * Checks that previously returned `OK` may now report `CRITICAL` when OpenSSL detects both an expired certificate and a missing issuer. The expiry no longer masks other verification errors (#511).
 * TDS checks now use a local socket pair when Python lacks `ssl.MemoryBIO`. Use `--python-bin` to select a compatible Python 3 interpreter (#510).
 * MQTTS checks now send a valid MQTT 3.1.1 CONNECT packet on POSIX shells and close the session with DISCONNECT (#498).
 * OCSP checks now skip stale cached issuers and try alternative CA Issuers URLs. If none matches, the check reports CRITICAL unless `--ignore-ocsp-errors` is set (#496).
 * Use `--format '%SHORTNAME% %STATUS% %MESSAGE%'` to include the diagnostic on failure. Templates without `%MESSAGE%` still apply only to successful checks (#463).
 * Use `--crl-cache DIR` to share CRLs between checks. Create a writable directory restricted to the monitoring user. Checks refresh entries after 300 minutes or at `nextUpdate`, whichever comes first. Set `--crl-cache-max-age` in minutes to change the interval (#567).
 * Use `--all-addresses` to check each distinct A and AAAA answer with `dig`. The plugin reports the overall status and a result per address. Use `-4` or `-6` to check one family. All addresses share the timeout (#577).
 * Use `--security-level 2` to reject RSA certificate keys shorter than 2048 bits. File checks now apply the requested level using `openssl verify -auth_level` and return UNKNOWN if unsupported (#501).
 * Pass a registered email address with `--ssl-labs-email` to use SSL Labs API v4. Checks without an address use the deprecated v3 API and issue a warning (#522).
 * An extra root certificate now triggers WARNING (exit 1) instead of CRITICAL (exit 2) with `--check-chain`. Other certificate failures can still trigger CRITICAL (#547).
 * Use `--last-element-only` to monitor expiry and revocation of the last certificate the server sends. Alerts and performance data retain its position in the chain (#549).
