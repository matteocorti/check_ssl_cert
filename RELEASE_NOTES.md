 * `--require-ocsp` now accepts verified good responses older than 24 hours while they remain valid through `nextUpdate` (#596). Without `nextUpdate`, the 24-hour limit still applies.
 * To retain the previous age limit, use `--require-ocsp --ocsp-max-age 24`. The option only tightens the default policy. Stapling checks are unchanged.
