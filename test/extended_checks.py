"""Offline end-to-end checks for selectors, output and signed revocation data."""
import json
import os
import pathlib
import shutil
import subprocess
import tempfile

PLUGIN = pathlib.Path(__file__).resolve().parents[1] / "check_ssl_cert"
OPENSSL = shutil.which(os.environ.get("OPENSSL") or "openssl")
ENV = dict(os.environ)
ENV.pop("UNIT_TEST", None)
ENV.pop("OPENSSL", None)


def ssl(*args):
    return subprocess.run([OPENSSL, *args], capture_output=True, text=True,
                          check=True).stdout


def check(code, *args, filename="chain.pem", contains=None):
    proc = subprocess.run([PLUGIN, "-f", filename, "--rootcert-file", "ca.pem",
                           "--ignore-sct", *args], text=True, capture_output=True,
                          env=ENV, timeout=35)
    if proc.returncode != code or (contains and contains not in proc.stdout):
        raise AssertionError((args, code, proc.returncode, proc.stdout, proc.stderr))
    return proc.stdout


def write(name, text, executable=False):
    path = pathlib.Path(name)
    path.write_text(text)
    if executable:
        path.chmod(0o700)


def tests():
    ssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "ca.key",
        "-out", "ca.pem", "-days", "800", "-subj", "/CN=Local Test CA",
        "-addext", "basicConstraints=critical,CA:TRUE")
    ssl("req", "-new", "-newkey", "rsa:2048", "-nodes", "-keyout", "leaf.key",
        "-out", "leaf.csr", "-subj", "/CN=localhost")
    write("ext", "subjectAltName=DNS:localhost\nbasicConstraints=CA:FALSE\n"
          "crlDistributionPoints=URI:http://ca.invalid/test.crl\n"
          "authorityInfoAccess=OCSP;URI:http://ca.invalid/ocsp\n")
    ssl("x509", "-req", "-in", "leaf.csr", "-CA", "ca.pem", "-CAkey", "ca.key",
        "-days", "398", "-set_serial", "42", "-extfile", "ext", "-out", "leaf.pem")
    leaf = pathlib.Path("leaf.pem").read_text()
    root = pathlib.Path("ca.pem").read_text()
    write("chain.pem", leaf + root)
    write("three.pem", leaf + root + root)
    offline = ("--ignore-crl", "--ignore-ocsp")
    policy = (*offline, "--maximum-validity", "398")
    check(2, *offline, "--maximum-validity", "397", contains="397 days")
    check(2, *policy, "--minimum-validity", "399", contains="shorter")
    check(0, *policy, "--minimum-validity", "398", "--warning-hours", "48",
          "--critical-hours", "4", contains=";2.0000000000;")
    check(1, *policy, "--warning-remaining-seconds", "34560000",
          "--critical-hours", "1", contains="element 1")
    check(2, *policy, "--critical-hours", "9600", "--warning-hours", "9800")
    for args in [("--element", "xyz"), ("--element", "0"), ("--only-element", "3"),
                 ("--only-element", "1", "--skip-element", "1"),
                 ("--element", "1", "--skip-element", "1"),
                 ("--only-element", "1", "--first-element-only"),
                 ("--require-crl",), ("--require-ocsp",), ("--critical-hours", "bad")]:
        check(3, *policy, *args)
    result = check(0, *policy, "--element", "2", "--skip-element", "2",
                   filename="three.pem", contains="days_chain_elem1=")
    assert "days_chain_elem3" not in result
    result = check(0, *policy, "--only-element", "02", "--show-chain",
                   contains="days_chain_elem2=")
    assert "days_chain_elem1" not in result and "#1 " in result and "#2 " in result
    info = json.loads(check(0, *policy, "--json", "--show-timings"))
    # Exercise the JSON wrapper with legacy diagnostics, without a network connection.
    for line, expected in [
        ("SSL_CERT_CRITICAL example.test:443: TLS handshake error ", "TLS handshake error"),
        ("SSL_CERT WARN [2001:db8::1]:443: expires soon |days_chain_elem1=3;20;15;;", "expires soon"),
        ("SSL_CERT CRITICAL Kubernetes Ingress Controller Fake Certificate:443: self signed", "self signed"),
        ("SSL_CERT OK - example.test:443, https, x509 certificate valid", "x509 certificate valid"),
        ("SSL_CERT UNKNOWN: no suitable tool", "no suitable tool"),
    ]:
        command = 'SOURCE_ONLY=1; . "$1"; run_check() { echo "$2"; }; main --json "$2"'
        wrapped = subprocess.check_output(["sh", "-c", command, "sh", PLUGIN, line], env=ENV)
        parsed = json.loads(wrapped)
        assert parsed["description"] == expected and parsed["message"] == line, parsed
    assert info["cipher_grade"] is None
    assert info["hostname"] is None and info["port"] is None
    assert info["description"].startswith("x509 "), info
    for code, opts in [(0, ()), (1, ("--warning-hours", "9800")),
                       (2, ("--critical-hours", "9600", "--warning-hours", "9800")),
                       (3, ("--element", "bad"))]:
        plain = check(code, *policy, *opts).rstrip("\n")
        report = json.loads(check(code, *policy, *opts, "--json"))
        assert report["message"] == plain, (plain, report)
        assert report["exit_code"] == code
        assert report["description"] and "SSL_CERT" not in report["description"], report
        assert "|" not in report["description"]
    bad = subprocess.run([PLUGIN, "--json", "-H", "example.test", "-p", "8443",
                          "--ignore-ocsp", "--require-ocsp"], capture_output=True, env=ENV)
    target = json.loads(bad.stdout)
    assert bad.returncode == 3 and target["hostname"] == "example.test" and target["port"] == 8443
    for grade, code in [("A", 0), ("C", 2)]:
        write("mock-nmap", f"#!/bin/sh\necho '| ssl-enum-ciphers:'\necho '|_  least strength: {grade}'\n", executable=True)
        graded = json.loads(check(code, *policy, "--json", "--no-proxy", "--check-ciphers", "A",
                                  "--nmap-bin", str(pathlib.Path("mock-nmap").resolve())))
        assert graded["cipher_grade"] == grade
    assert info["performance"][0]["name"] == "days_chain_elem1"
    assert info["exit_code"] == 0 and info["status"] == "OK"
    assert [row["element"] for row in info["chain"]] == [1, 2]
    assert info["timings_ms"][-1]["stage"] == "total"
    assert json.loads(check(3, *policy, "--json", "--element", "bad"))["status"] == "UNKNOWN"
    check(2, "--only-element", "2", "--require-crl", "--ignore-ocsp",
          "--ignore-exp", "--ignore-maximum-validity", contains="Missing CRL")
    check(2, "--only-element", "2", "--require-ocsp", "--ignore-crl",
          "--ignore-exp", "--ignore-maximum-validity", contains="No OCSP")
    write("report.conf", "--json\n--show-timings\n")
    assert json.loads(check(0, *policy, "--configuration", "report.conf"))["chain"]
    assert json.loads(check(2, *offline, "--json"))["status"] == "CRITICAL"
    write("other-ext", "subjectAltName=DNS:other.invalid\nbasicConstraints=CA:FALSE\n")
    for ext, code in [("ext", 0), ("other-ext", 2)]:
        ssl("x509", "-req", "-in", "leaf.csr", "-CA", "ca.pem", "-CAkey", "ca.key",
            "-days", "5", "-set_serial", "45", "-extfile", ext, "-out", "other.pem")
        write("duplicates.pem", leaf + pathlib.Path("other.pem").read_text())
        check(code, *policy, filename="duplicates.pem")
    write("ca.conf", "[ca]\ndefault_ca=local\n[local]\ndatabase=index\n"
          "certificate=ca.pem\nprivate_key=ca.key\ndefault_md=sha256\ndefault_crl_days=7\n")
    write("curl", '#!/bin/sh\nif [ "$1" = --manual ]; then echo --proxy; exit 0; fi\ncat list.pem\n', True)
    # Use a signed local response instead of connecting to the responder.
    write("openssl-shim", """#!/bin/sh
if [ "$1" = ocsp ]; then
    for arg in "$@"; do
        if [ "$arg" = -url ]; then
            exec "$REAL_OPENSSL" ocsp -respin reply.der -issuer ca.pem -cert "$TARGET" -CAfile ca.pem -no_nonce -validity_period 0 -status_age 86400
        fi
        if [ "$prev" = -cert ]; then TARGET=$arg; fi
        prev=$arg
    done
fi
exec "$REAL_OPENSSL" "$@"
""", True)
    ENV["REAL_OPENSSL"] = OPENSSL
    common = ("--first-element-only", "--ignore-exp", "--ignore-maximum-validity")
    crl = (*common, "--curl-bin", str(pathlib.Path("curl").resolve()), "--ignore-ocsp", "--require-crl")
    ocsp = (*common, "--openssl", str(pathlib.Path("openssl-shim").resolve()), "--ignore-crl", "--require-ocsp")
    for state, code in [("V", 0), ("R", 2)]:
        revoked = "240101000000Z" if state == "R" else ""
        write("index", f"{state}\t351231235959Z\t{revoked}\t2A\tunknown\t/CN=localhost\n")
        ssl("ca", "-gencrl", "-config", "ca.conf", "-out", "list.pem")
        check(code, *crl, contains="revoked" if code else None)
        if state == "R":
            for flag in ["--first-element-only", "--ignore-exp"]:
                check(2, flag, "--ignore-maximum-validity", "--ignore-ocsp",
                      "--curl-bin", str(pathlib.Path("curl").resolve()), contains="revoked")
        ssl("ocsp", "-index", "index", "-rsigner", "ca.pem", "-rkey", "ca.key",
            "-CA", "ca.pem", "-issuer", "ca.pem", "-cert", "leaf.pem", "-ndays", "1",
            "-respout", "reply.der")
        check(code, *ocsp, contains="revoked" if code else None)
        # Both signed responses cover the leaf. The CA has no revocation URLs.
        limited = ("--require-ocsp", "--require-crl", "--ignore-maximum-validity",
                   "--openssl", str(pathlib.Path("openssl-shim").resolve()),
                   "--curl-bin", str(pathlib.Path("curl").resolve()))
        check(code, *limited, "--ocsp-element", "1", "--crl-element", "1",
              contains="revoked" if code else "days_chain_elem2=")
        if state == "V":
            check(2, *limited, "--ocsp-element", "1", contains="Missing CRL")
            check(2, *limited, "--crl-element", "1", contains="No OCSP")
    write("list.pem", "bad")
    check(2, *crl, contains="Invalid CRL")
    write("reply.der", "bad")
    check(2, *ocsp, contains="No verified")
    print("Offline certificate and revocation checks passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        original = os.getcwd()
        try:
            os.chdir(directory)
            ENV["HOME"] = directory
            tests()
        finally:
            os.chdir(original)
