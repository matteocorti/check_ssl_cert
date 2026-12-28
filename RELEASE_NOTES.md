 * `--skip-element 10` no longer skips certificate 1. Each index must be a positive integer. Repeat the option to skip multiple certificates.
 * A valid certificate suppresses expiration alerts only for an identical common name. Dots and other regular expression characters now match literally.
 * CRLs with less than an hour remaining no longer appear expired due to rounding. The check uses seconds regardless of output precision.
 * `--not-valid-longer-than` now checks each selected certificate independently. A short-lived leaf can no longer hide a longer-lived intermediate. Use `--first-element-only` if you intend to check only the leaf.
 * Warning and critical thresholds accept zero-padded decimal days. Fractional days are truncated to whole seconds before calling OpenSSL.
 * The deprecated `--days` option and `--warning` now follow the same duplicate-option rules in either order.
