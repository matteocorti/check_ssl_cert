 * Use `--warning 25% --critical 10% --warning-chain 30 --critical-chain 15` to check the leaf by percentage and the remaining chain by days (#595). Each omitted chain threshold inherits its standard value.
 * Add `--lifetime-percentage` to expose remaining lifetime as a percentage in Nagios performance data and Prometheus. Existing metric names and default output are preserved.
 * The plugin compares expiration times in seconds when selecting the earliest certificate, escapes special characters in Prometheus labels and returns `UNKNOWN` when OpenSSL fails without an expiration verdict.
