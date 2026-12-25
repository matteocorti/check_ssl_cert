 * Checks that previously returned `OK` may now report `CRITICAL` when OpenSSL detects both an expired certificate and a missing issuer. The expiry no longer masks other verification errors (#511).
