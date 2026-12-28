 * Fixed stapling checks for plural OCSP response headings (#596).
 * Added `--require-ocsp-stapling-legacy` for clients without native staple verification. It checks status, serial and dates without verifying the OCSP signature. Verified mode never falls back automatically.
 * Added verbose diagnostics for direct OCSP failures. Only verified stapling requires OpenSSL 3.6 or later.
