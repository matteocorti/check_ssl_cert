An expired certificate without a CN was ignored if the chain contained a valid certificate without a CN.
Fix ```--rsa```/```--ecdsa``` passing literal quotes to ```-sigalgs```
Fixed a regression in the bareos and tls protocols introduced by the input sanitization changes.
