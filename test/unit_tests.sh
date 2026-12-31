#!/bin/sh

# $SHUNIT2 should be defined as an environment variable before running the tests
# shellcheck disable=SC2154
if [ -z "${SHUNIT2}" ]; then

    SHUNIT2=$(command -v shunit2)

    if [ -z "${SHUNIT2}" ]; then

        cat <<EOF
To be able to run the unit test you need a copy of shUnit2
You can download it from https://github.com/kward/shunit2

Once downloaded please set the SHUNIT2 variable with the location
of the 'shunit2' script
EOF
        exit 1

    else
        echo "shunit2 detected: ${SHUNIT2}"
    fi

fi

if [ ! -x "${SHUNIT2}" ]; then
    echo "Error: the specified shUnit2 script (${SHUNIT2}) is not an executable file"
    exit 1
fi

SIGNALS="HUP INT QUIT TERM ABRT"
LC_ALL=C

SCRIPT=../check_ssl_cert
if [ ! -r "${SCRIPT}" ]; then
    echo "Error: the script to test (${SCRIPT}) is not a readable file"
fi

##############################################################################
# Utilities

create_temporary_test_file() {

    # create a temporary file
    TEMPFILE="$(mktemp "${TMPDIR}/XXXXXX" 2>/dev/null)"

    if [ -z "${TEMPFILE}" ] || [ ! -w "${TEMPFILE}" ]; then
        fail 'temporary file creation failure.'
    fi

    # add the file to the list of temporary files
    TEMPORARY_FILES="${TEMPORARY_FILES} ${TEMPFILE}"

}

remove_temporary_test_files() {
    # shellcheck disable=SC2086
    if [ -n "${TEMPORARY_FILES}" ]; then
        rm -f ${TEMPORARY_FILES}
    fi
}

cleanup_temporary_test_files() {
    SIGNALS=$1
    remove_temporary_test_files
    # shellcheck disable=SC2086
    trap - ${SIGNALS}
}

# Each worker owns a private directory. Keep separate signing identities
# for each role, even when root, intermediate and leaf all use RSA.
fixtureRSAKey() {
    TEMPFILE="${FIXTURES}/$1.key"
    if [ ! -s "${TEMPFILE}" ]; then
        "${OPENSSL}" genrsa -out "${TEMPFILE}.new" 2048 2>/dev/null &&
            mv "${TEMPFILE}.new" "${TEMPFILE}" || exit 1
    fi
}

createSelfSignedCertificate() {
    DAYS=${1:-30}
    COMMON_NAME=${2:-localhost}
    # The CRL cache test rewrites its certificate and configuration.
    fixture_name=${3:-${COMMON_NAME}-${DAYS}}
    fixtureRSAKey "self-${COMMON_NAME}"
    KEY=${TEMPFILE}
    CONFIGURATION="${FIXTURES}/${fixture_name}.cnf"
    CERTIFICATE="${FIXTURES}/${fixture_name}.pem"
    if [ -s "${CERTIFICATE}" ]; then
        echo "${CERTIFICATE}"
        return
    fi

    cat <<EOT >"${CONFIGURATION}"
[ req ]
default_bits = 2048

prompt = no
distinguished_name=req_distinguished_name
req_extensions = v3_req

[ req_distinguished_name ]
countryName=CH
stateOrProvinceName=ZH
localityName=Zurich
organizationName=Matteo Corti
organizationalUnitName=None
commonName=${COMMON_NAME}
emailAddress=matteo@corti.li

[ alternate_names ]
DNS.1        = localhost

[ v3_req ]
keyUsage=digitalSignature
subjectKeyIdentifier = hash
subjectAltName = @alternate_names
EOT

    "${OPENSSL}" req -new -x509 -key "${KEY}" -out "${CERTIFICATE}.new" -days "${DAYS}" -config "${CONFIGURATION}" &&
        mv "${CERTIFICATE}.new" "${CERTIFICATE}" || exit 1

    echo "${CERTIFICATE}"

}

createTestKey() {
    # $1 key type: rsa or the name of an elliptic curve
    if [ "$1" = 'rsa' ]; then
        fixtureRSAKey "$2"
    else
        create_temporary_test_file
        ${OPENSSL} ecparam -name "$1" -genkey -noout -out "${TEMPFILE}"
    fi
}

# creates a certificate chain (leaf, intermediate and root)
#   $1 key type of the root
#   $2 key type of the intermediate
#   $3 key type of the leaf
# the chain is stored in ${CHAIN} and the root certificate in ${ROOT}
createTestChain() {

    createTestKey "$1" root
    ROOT_KEY=${TEMPFILE}
    createTestKey "$2" intermediate
    INTERMEDIATE_KEY=${TEMPFILE}
    createTestKey "$3" leaf
    LEAF_KEY=${TEMPFILE}

    create_temporary_test_file
    ROOT=${TEMPFILE}
    create_temporary_test_file
    INTERMEDIATE=${TEMPFILE}
    create_temporary_test_file
    LEAF=${TEMPFILE}
    create_temporary_test_file
    CSR=${TEMPFILE}
    create_temporary_test_file
    EXTENSIONS=${TEMPFILE}
    create_temporary_test_file
    CHAIN=${TEMPFILE}

    cat <<EOT >"${EXTENSIONS}"
[ ca ]
basicConstraints = critical,CA:TRUE

[ leaf ]
basicConstraints = critical,CA:FALSE
subjectAltName = DNS:localhost
EOT

    ${OPENSSL} req -config ./openssl-test.cnf -new -key "${ROOT_KEY}" -subj '/CN=test-root' -out "${CSR}"
    ${OPENSSL} x509 -req -in "${CSR}" -signkey "${ROOT_KEY}" -set_serial 1 -days 90 -sha256 -extfile "${EXTENSIONS}" -extensions ca -out "${ROOT}" 2>/dev/null

    ${OPENSSL} req -config ./openssl-test.cnf -new -key "${INTERMEDIATE_KEY}" -subj '/CN=test-intermediate' -out "${CSR}"
    ${OPENSSL} x509 -req -in "${CSR}" -CA "${ROOT}" -CAkey "${ROOT_KEY}" -set_serial 2 -days 90 -sha256 -extfile "${EXTENSIONS}" -extensions ca -out "${INTERMEDIATE}" 2>/dev/null

    ${OPENSSL} req -config ./openssl-test.cnf -new -key "${LEAF_KEY}" -subj '/CN=localhost' -out "${CSR}"
    ${OPENSSL} x509 -req -in "${CSR}" -CA "${INTERMEDIATE}" -CAkey "${INTERMEDIATE_KEY}" -set_serial 3 -days 90 -sha256 -extfile "${EXTENSIONS}" -extensions leaf -out "${LEAF}" 2>/dev/null

    cat "${LEAF}" "${INTERMEDIATE}" "${ROOT}" >"${CHAIN}"

}

# checks ${CHAIN}
#   $1    expected exit code
#   $2    text expected in the output (nothing about P-256 is expected if empty)
#   $3... additional options
checkP256CA() {

    EXPECTED_EXIT_CODE=$1
    EXPECTED_TEXT=$2
    shift 2

    # shellcheck disable=SC2086
    OUTPUT=$(${SCRIPT} ${TEST_DEBUG} -f "${CHAIN}" --rootcert-file "${ROOT}" --ignore-sct "$@")
    EXIT_CODE=$?
    echo "${OUTPUT}"

    assertEquals "wrong exit code" "${EXPECTED_EXIT_CODE}" "${EXIT_CODE}"

    if [ -n "${EXPECTED_TEXT}" ]; then
        # Verbose messages end immediately after the list. Status lines can include performance data.
        echo "${OUTPUT}" | sed 's/ |.*$//;s/ *$//;s/^.*2027-03-15): //' | grep -q -F -x "${EXPECTED_TEXT}"
        assertEquals "'${EXPECTED_TEXT}' not in the output" 0 $?
    else
        echo "${OUTPUT}" | grep -q -F 'P-256'
        assertEquals "unexpected P-256 message" 1 $?
    fi

}

cleanupTestSuite() {
    stopTestServer
    rm -rf "${FIXTURES}"
    cleanup "$1"
}

oneTimeSetUp() {
    # shellcheck source=test/assertions.sh
    . ./assertions.sh
    TEST_SERVER_PID=""
    # constants

    NAGIOS_OK=0
    NAGIOS_WARNING=1
    NAGIOS_CRITICAL=2
    NAGIOS_UNKNOWN=3

    COUNTER=1
    START_TIME=$(date +%s)

    if [ -z "${TMPDIR}" ]; then
        TMPDIR=/tmp
    fi

    FIXTURES=$(mktemp -d "${TMPDIR}/check_ssl_cert-tests.XXXXXX") || exit 1
    # Never update the developer's hostname cache from a test worker.
    export HOME="${FIXTURES}"
    export HOST_CACHE="${HOME}/.check_ssl_cert-cache"

    # Cleanup before program termination
    # Using named signals to be POSIX compliant
    # shellcheck disable=SC2086
    trap_with_arg cleanupTestSuite ${SIGNALS}

    # print the openssl version
    echo 'OpenSSL version'
    if [ -z "${OPENSSL}" ]; then
        OPENSSL=$(command -v openssl) # needed by openssl_version
    fi
    "${OPENSSL}" version

    KEYTOOL=$(command -v keytool) # Java?
    PYTHON3=$(command -v python3) # web server for the issuer certificate test

    if [ -z "${GREP_BIN}" ]; then
        GREP_BIN=$(command -v grep) # needed by openssl_version
    fi
    if ! "${GREP_BIN}" -V >/dev/null 2>&1; then
        echo "Cannot determine grep version (Busybox?)"
    else
        "${GREP_BIN}" -V
    fi

}

seconds2String() {
    seconds=$1
    if [ "${seconds}" -gt 60 ]; then
        minutes=$((seconds / 60))
        seconds=$((seconds % 60))
        if [ "${minutes}" -gt 1 ]; then
            MINUTE_S="minutes"
        else
            MINUTE_S="minute"
        fi
        if [ "${seconds}" -eq 1 ]; then
            SECOND_S=" and ${seconds} second"
        elif [ "${seconds}" -eq 0 ]; then
            SECOND_S=
        else
            SECOND_S=" and ${seconds} seconds"
        fi
        string="${minutes} ${MINUTE_S}${SECOND_S}"
    else
        if [ "${seconds}" -eq 1 ]; then
            SECOND_S="second"
        else
            SECOND_S="seconds"
        fi
        string="${seconds} ${SECOND_S}"
    fi
    echo "${string}"

}

oneTimeTearDown() {
    stopTestServer
    rm -rf "${FIXTURES}"
    # Cleanup before program termination
    # Using named signals to be POSIX compliant
    # shellcheck disable=SC2086
    cleanup_temporary_test_files ${SIGNALS}

    NOW=$(date +%s)
    ELAPSED=$((NOW - START_TIME))
    # shellcheck disable=SC2154
    ELAPSED_STRING=$(seconds2String "${ELAPSED}")
    echo
    echo "Total time: ${ELAPSED_STRING}"
}

setUp() {
    echo

    # shellcheck disable=SC2154
    PERCENT=$((COUNTER * 100 / __shunit_testsTotal))

    NOW=$(date +%s)
    ELAPSED=$((NOW - START_TIME))
    REMAINING_S=$((ELAPSED * (__shunit_testsTotal - COUNTER) / COUNTER))
    REMAINING=$(seconds2String "${REMAINING_S}")

    if [ -n "${http_proxy}" ]; then
        # print the test number
        # shellcheck disable=SC2154
        echo "Running test ${COUNTER} (proxy=${http_proxy}) of ${__shunit_testsTotal} (${PERCENT}%), ${REMAINING} remaining (${__shunit_testsFailed} failed)"
    else
        # print the test number
        # shellcheck disable=SC2154
        echo "Running test ${COUNTER} of ${__shunit_testsTotal} (${PERCENT}%), ${REMAINING} remaining (${__shunit_testsFailed} failed)"
    fi
    COUNTER=$((COUNTER + 1))
}

##############################################################################
# Tests

testOpenSSLErrorClassification() {
    create_temporary_test_file
    diagnostic_file=${TEMPFILE}
    assertEquals 'empty diagnostics' '' "$(classify_ssl_error "${diagnostic_file}")"
    while IFS='|' read -r expected diagnostic; do
        printf 'prefix: %s\n' "${diagnostic}" >"${diagnostic_file}"
        assertEquals "${diagnostic}" "${expected}" "$(classify_ssl_error "${diagnostic_file}")"
    done <<'EOF_ERRORS'
hostname|nodename nor servname provided, or not known
hostname|Name or service not known
hostname|connect argument or target parameter malformed or ambiguous
proxy|500 Unable to connect
refused|Connection refused
route|No route to host
connect_timeout|Connection timed out
issuer|unable to get local issuer certificate
self_signed|self-signed certificate
quic|quic_do_handshake
dh|dh key too small
handshake|alert handshake failure
version|wrong version number
decode|tlsv1 alert decode error
size|excessive message size
gethostbyname|gethostbyname failure
timeout|Operation timed out
lookup|BIO_lookup_ex
reset|write:errno=54
starttls|Didn't find STARTTLS in server response, trying anyway...
renegotiation|unsafe legacy renegotiation disabled
parse|no certificate or crl found
load|Unable to load certificate file
protocol|tlsv1 alert protocol version
signature|:error:0A0C0103:SSL
unsupported|:ssl_choose_client_version:unsupported
tls_handshake|unexpected eof while reading
tls_handshake|ssl handshake failure
expired|certificate has expired
self_signed|self signed certificate
|unrecognized diagnostic
EOF_ERRORS
    printf 'certificate has expired\nConnection\000 refused\n' >"${diagnostic_file}"
    assertEquals 'priority across lines and embedded NUL' refused "$(classify_ssl_error "${diagnostic_file}")"
    printf 'Connection refused: Name or service not known\n' >"${diagnostic_file}"
    assertEquals 'priority within a line' hostname "$(classify_ssl_error "${diagnostic_file}")"
}

testNumericCheck() {
    for argument in 0 1 01 08 009 10 100 101 0.1 1.1 11.1 0008.50 0% 10% 100% 0.1% 3.3% 100.0% 000% 009.5% 099.99% 00100.000%; do
        valid_threshold "${argument}"
        assertEquals "valid threshold: ${argument}" 0 "$?"
    done

    for argument in '' a % %1 1.1.1 1%1 120% 100.1% 10%% -1% .5 1. 1.% 1..2 +1 1e2 ' 1' '1 ' 00101% 0100.0001% 100.00000000000000001% '1
2'; do
        valid_threshold "${argument}"
        assertEquals "invalid threshold: ${argument}" 1 "$?"
    done
}

testHoursUntilNow() {
    # testing with perl
    if perl -e 'use Date::Parse;' >/dev/null 2>&1; then
        export DATETYPE='PERL'
        DATE_TMP="$(date)"
        hours_until "${DATE_TMP}"
        assertEquals "error computing the missing hours until now" 0 "${HOURS_UNTIL}"
    else
        echo "Date::Parse not installed: skipping Perl date computation tests"
    fi
}

testHoursUntil5Hours() {

    # testing with perl
    if perl -e 'use Date::Parse;' >/dev/null 2>&1; then
        export DATETYPE='PERL'
        DATE_TMP="$(perl -e '$x=localtime(time+(5*3600));print $x')"
        hours_until "${DATE_TMP}"
        assertEquals "error computing the missing hours until now" 5 "${HOURS_UNTIL}"
    else
        echo "Date::Parse not installed: skipping Perl date computation tests"
    fi
}

testHoursUntil42Hours() {
    # testing with perl
    if perl -e 'use Date::Parse;' >/dev/null 2>&1; then
        export DATETYPE='PERL'
        DATE_TMP="$(perl -e '$x=localtime(time+(42*3600));print $x')"
        hours_until "${DATE_TMP}"
        assertEquals "error computing the missing hours until now" 42 "${HOURS_UNTIL}"
    else
        echo "Date::Parse not installed: skipping Perl date computation tests"
    fi
}

testOpenSSLVersion1() {
    export OPENSSL_VERSION='OpenSSL 1.1.1j  16 Feb 2021'
    export REQUIRED_VERSION='1.2.0a'
    if [ -z "${OPENSSL}" ]; then
        OPENSSL=$(command -v openssl) # needed by openssl_version
    fi
    openssl_version "${REQUIRED_VERSION}"
    RET=$?
    assertEquals "error comparing required version ${REQUIRED_VERSION} to current version ${OPENSSL_VERSION}" 1 "${RET}"
    export OPENSSL_VERSION=
}

testOpenSSLVersion2() {
    export OPENSSL_VERSION='OpenSSL 1.1.1j  16 Feb 2021'
    export REQUIRED_VERSION='1.1.1j'
    if [ -z "${OPENSSL}" ]; then
        OPENSSL=$(command -v openssl) # needed by openssl_version
    fi
    openssl_version "${REQUIRED_VERSION}"
    RET=$?
    assertEquals "error comparing required version ${REQUIRED_VERSION} to current version ${OPENSSL_VERSION}" 0 "${RET}"
    export OPENSSL_VERSION=
}

testOpenSSLVersion3() {
    export OPENSSL_VERSION='OpenSSL 1.1.1j  16 Feb 2021'
    export REQUIRED_VERSION='1.0.0b'
    if [ -z "${OPENSSL}" ]; then
        OPENSSL=$(command -v openssl) # needed by openssl_version
    fi
    openssl_version "${REQUIRED_VERSION}"
    RET=$?
    assertEquals "error comparing required version ${REQUIRED_VERSION} to current version ${OPENSSL_VERSION}" 0 "${RET}"
    export OPENSSL_VERSION=
}

testOpenSSLVersion4() {
    export OPENSSL_VERSION='OpenSSL 1.0.2k-fips 26 Jan 2017'
    export REQUIRED_VERSION='1.0.0b'
    if [ -z "${OPENSSL}" ]; then
        OPENSSL=$(command -v openssl) # needed by openssl_version
    fi
    openssl_version "${REQUIRED_VERSION}"
    RET=$?
    assertEquals "error comparing required version ${REQUIRED_VERSION} to current version ${OPENSSL_VERSION}" 0 "${RET}"
    export OPENSSL_VERSION=
}

testOpenSSLVersion5() {
    export OPENSSL_VERSION='OpenSSL 1.1.1h-freebsd 22 Sep 2020'
    export REQUIRED_VERSION='1.0.0b'
    if [ -z "${OPENSSL}" ]; then
        OPENSSL=$(command -v openssl) # needed by openssl_version
    fi
    openssl_version "${REQUIRED_VERSION}"
    RET=$?
    assertEquals "error comparing required version ${REQUIRED_VERSION} to current version ${OPENSSL_VERSION}" 0 "${RET}"
    export OPENSSL_VERSION=
}

testDependencies() {
    check_required_prog openssl
    # $PROG is defined in the script
    # shellcheck disable=SC2154
    assertNotEquals 'openssl not found' '' "${PROG}"
}

testUsage() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} >/dev/null 2>&1
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_UNKNOWN}" "${EXIT_CODE}"
}

testMissingArgument() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --rootcert-file cabundle.crt --assume-online --do-not-resolve -H example.test --critical >/dev/null 2>&1
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_UNKNOWN}" "${EXIT_CODE}"
}

testMissingArgument2() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --rootcert-file cabundle.crt --assume-online --do-not-resolve -H example.test --critical --warning 10 >/dev/null 2>&1
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_UNKNOWN}" "${EXIT_CODE}"
}

checkLoopback() {
    expected_status=$1
    shift
    createSelfSignedCertificate 30 >/dev/null
    CERT=${CERTIFICATE}
    startTestServer || return 1
    # shellcheck disable=SC2086
    loopback_output=$("${SCRIPT}" ${TEST_DEBUG} --assume-online --no-proxy -H 127.0.0.1 -p "${TEST_SERVER_PORT}" -m localhost --selfsigned --allow-empty-san --ignore-sct --ignore-ocsp --ignore-crl "$@" 2>&1)
    status=$?
    stopTestServer
    assertEquals "${loopback_output}" "${expected_status}" "${status}"
}

testGroupedVariables() {
    checkLoopback "${NAGIOS_OK}" -vvv --ignore-exp
}

testGroupedVariablesError() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --rootcert-file cabundle.crt --assume-online --do-not-resolve -H example.test -vvxv >/dev/null 2>&1
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_UNKNOWN}" "${EXIT_CODE}"
}

# Shell functions below are used by the sourced plugin.
# shellcheck disable=SC2034,SC2329,SC2317,SC2030
testTimeoutDiagnostics() (
    SHORTNAME=SSL_CERT
    GREP_BIN=$(command -v grep)
    DEBUG=0
    START_TIME=100
    TIMEOUT_REASON='fetching certificate'
    prepend_critical_message() { :; }
    critical() { echo "$1"; exit 2; }
    # The command starts one second into the check and times out at 30.
    date() {
        if [ -z "${RET}" ]; then echo 101; else echo 130; fi
    }
    # Use an executable for the background job and keep wait outside
    # command substitution on ksh93.
    create_temporary_test_file
    timeout_stub=${TEMPFILE}
    create_temporary_test_file
    timeout_log=${TEMPFILE}
    trap 'rm -f "${timeout_stub}" "${timeout_log}"' EXIT
    TIMEOUT_BIN=${timeout_stub}
    cat >"${timeout_stub}" <<'EOF'
#!/bin/sh
exit "$2"
EOF
    chmod +x "${timeout_stub}"
    expect() { cat >/dev/null; return 42; }
    RET=''
    EXPECT=expect
    TIMEOUT=31
    (exec_with_timeout '' '' '' 143) >"${timeout_log}"
    assertEquals 'early SIGTERM is not a timeout' 143 "$?" || exit 1
    TIMEOUT=30
    for timeout_status in 124 137 143 42; do
        if [ "${timeout_status}" = 42 ]; then TIMEOUT_BIN=''; fi
        (exec_with_timeout '' '' '' "${timeout_status}") >"${timeout_log}"
        assertEquals "timeout status ${timeout_status}" 2 "$?" || exit 1
        output=$(cat "${timeout_log}")
        assertEquals "elapsed time for ${timeout_status}" 'SSL_CERT CRITICAL: Timeout after 30 seconds (fetching certificate)' "${output}" || exit 1
    done
    TIMEOUT=1
    TIMEOUT_REASON=''
    output=$(exec_with_timeout '' '' '' true)
    assertEquals 'already timed out' 2 "$?" || exit 1
    assertEquals 'singular second' 'SSL_CERT CRITICAL: Timeout after 1 second' "${output}" || exit 1
)

# With all three standard streams redirected, expect must still observe
# the timeout instead of seeing EOF and waiting for a successful exit.
# shellcheck disable=SC2034,SC2329,SC2317,SC2030
testExpectTimeout() (
    EXPECT=$(command -v expect) || exit 0
    TIMEOUT_BIN=''
    TIMEOUT=1
    TIMEOUT_REASON='fetching certificate'
    GREP_BIN=$(command -v grep)
    SHORTNAME=SSL_CERT
    DEBUG=0
    prepend_critical_message() { :; }
    critical() { echo "$1"; exit 2; }
    START_TIME=$(date +%s)
    output=$(exec_with_timeout '' '' '' sleep 3)
    assertEquals 'expect must enforce the timeout' 2 "$?" || exit 1
    assertContains 'expect timeout context' "${output}" '(fetching certificate)' || exit 1
)

testTimeOut() {
    # IMAP waits for a greeting while the TLS listener waits for a ClientHello.
    checkLoopback "${NAGIOS_CRITICAL}" --protocol imap --timeout 1 --ignore-exp
    assertContains "IMAP timeout: ${loopback_output}" "${loopback_output}" "Timeout"
}

testRequiredProgramFile() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --rootcert-file cabundle.crt --assume-online --do-not-resolve -H example.test --file-bin /doesnotexist --ignore-exp
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_UNKNOWN}" "${EXIT_CODE}"
}

testRequiredProgramPermissions() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --rootcert-file cabundle.crt --assume-online --do-not-resolve -H example.test --file-bin /etc/hosts --ignore-exp
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_UNKNOWN}" "${EXIT_CODE}"
}

testRevocationElementArguments() {
    for option in --ocsp-element --crl-element; do
        for invalid in 0 000 -1 1.5 abc 1000000000; do
            output=$("${SCRIPT}" "${option}" "${invalid}" 2>&1)
            assertEquals "invalid ${option} ${invalid}" "${NAGIOS_UNKNOWN}" "$?"
            assertContains "identify the invalid option" "${output}" "${option}"
        done
        output=$("${SCRIPT}" "${option}" 2>&1)
        assertEquals "missing ${option} value" "${NAGIOS_UNKNOWN}" "$?"
        assertContains "missing argument diagnostic" "${output}" "requires an argument"
        output=$("${SCRIPT}" "${option}" 1 "${option}" 2 2>&1)
        assertEquals "duplicate ${option}" "${NAGIOS_UNKNOWN}" "$?"
        assertContains "duplicate option diagnostic" "${output}" "can be specified only once"
    done
}

# Record dispatch instead of contacting responders. Use the real selection loop.
# shellcheck disable=SC2329,SC2317
testRevocationElementLimits() {
    createTestChain rsa rsa rsa
    runRevocationCheck() (
        TEMPORARY_FILES=''
        check_crl() { echo "crl-$2"; }
        check_ocsp() { echo "ocsp-$2"; }
        main -f "${CHAIN}" --rootcert-file "${ROOT}" --ignore-sct --ignore-maximum-validity "$@"
    )

    output=$(runRevocationCheck --require-ocsp --ocsp-element 01 --require-crl --crl-element 2)
    assertEquals "independent limits: ${output}" 0 "$?"
    assertEquals "only the requested revocation checks run" "crl-1
ocsp-1
crl-2" "$(echo "${output}" | grep -E '^(crl|ocsp)-')"
    assertContains "expiry still covers the root" "${output}" "days_chain_elem3="

    output=$(runRevocationCheck --skip-element 1 --ocsp-element 2 --crl-element 9 --ignore-exp)
    assertEquals "skips do not renumber elements" "crl-2
ocsp-2
crl-3" "$(echo "${output}" | grep -E '^(crl|ocsp)-')"

    output=$(runRevocationCheck --element 2 --crl-element 1)
    assertEquals "global range and uncapped OCSP" "crl-1
ocsp-1
ocsp-2" "$(echo "${output}" | grep -E '^(crl|ocsp)-')"

    output=$(runRevocationCheck --only-element 2 --ocsp-element 1 --require-ocsp)
    assertEquals "empty required OCSP range: ${output}" "${NAGIOS_UNKNOWN}" "$?"
    output=$(runRevocationCheck --skip-element 1 --crl-element 1 --require-crl)
    assertEquals "empty required CRL range: ${output}" "${NAGIOS_UNKNOWN}" "$?"
}

testCleanupExitStatus() {
    for expected_status in 0 1 2 3; do
        (
            TEMPORARY_FILES=''
            trap_with_arg cleanup EXIT
            exit "${expected_status}"
        )
        assertEquals "cleanup preserves exit status ${expected_status}" "${expected_status}" "$?"
    done
}

testNotLongerValidThan() {
    checkLoopback "${NAGIOS_CRITICAL}" --not-valid-longer-than 2
    assertContains "validity limit" "${loopback_output}" "more than 2 days"
}

testDERCert() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --rootcert-file cabundle.crt -f ./der.cer --ignore-sct --ignore-exp --ignore-ocsp --ignore-crl --allow-empty-san -s
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
}

testDERCertURI() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --rootcert-file cabundle.crt -f "file://${PWD}/der.cer" --ignore-sct --ignore-exp --ignore-ocsp --ignore-crl --allow-empty-san -s
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
}

testDERCertSymbolicLink() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --rootcert-file cabundle.crt -f ./derlink.cer --ignore-sct --ignore-exp --ignore-ocsp --ignore-crl --allow-empty-san -s
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
}

# shellcheck disable=SC2034,SC2329,SC2317
testMultipleOCSPIssuers() {
    createTestChain rsa rsa rsa
    create_temporary_test_file
    OLD_CA=${TEMPFILE}
    # A renewed CA can have the same subject name but a different signing key.
    "${OPENSSL}" req -config ./openssl-test.cnf -extensions test_ca -new -x509 -key "${ROOT_KEY}" -subj '/CN=test-intermediate' -days 90 -out "${OLD_CA}"

    cat >>"${EXTENSIONS}" <<'EOF'
authorityInfoAccess = caIssuers;URI:http://ca.example.org/old,caIssuers;URI:http://ca.example.org/bad,caIssuers;URI:http://ca.example.org/valid,caIssuers;URI:http://ca.example.org/unused
EOF
    "${OPENSSL}" x509 -req -in "${CSR}" -CA "${INTERMEDIATE}" -CAkey "${INTERMEDIATE_KEY}" -set_serial 4 \
        -days 90 -extfile "${EXTENSIONS}" -extensions leaf -out "${LEAF}" 2>/dev/null

    runIssuerCheck() (
        DEBUG=0
        VERBOSE=0
        OPENSSL_COMMAND=x509
        scenario=$1
        el_number=1
        INETPROTO=$3
        HTTP_USER_AGENT=$4
        CURL_QUIC=$5
        OCSP_IGNORE_ERRORS=$2
        CERT_ELEMENT=${LEAF}
        ISSUER_HASH=$(extract_cert_attribute issuer_hash "${LEAF}")
        ISSUER_CERT_CACHE=$(mktemp -d "${TMPDIR}/XXXXXX") || exit 1
        cached="${ISSUER_CERT_CACHE}/${ISSUER_HASH}.crt"
        MKTEMP=1
        ISSUER_CERT_TMP=
        ISSUER_CERT_TMP2=
        trap 'rm -f "${cached}" "${ISSUER_CERT_TMP}" "${ISSUER_CERT_TMP2}"; rmdir "${ISSUER_CERT_CACHE}"' EXIT
        if [ "${scenario}" = cached ]; then
            cp "${INTERMEDIATE}" "${cached}"
        else
            cp "${OLD_CA}" "${cached}"
        fi
        exec_with_timeout() {
            # The CA may require another address family or transport (#591, #599).
            for url in "$@"; do
                case "${url}" in
                -4 | -6 | --http3) return 7 ;;
                *) : ;;
                esac
            done
            [ "${scenario}" != offline ] || return 6
            case "${url}" in
            */old) cat "${OLD_CA}" >"$2" ;;
            */bad) echo 'invalid certificate' >"$2" ;;
            */valid)
                [ "${scenario}" = valid ] || return 1
                "${OPENSSL}" x509 -in "${INTERMEDIATE}" -outform DER -out "$2"
                ;;
            */unused)
                [ "${scenario}" = invalid ] || exit 1
                return 1
                ;;
            *) exit 1 ;;
            esac
        }
        prepend_critical_message() { echo "$1"; }
        fetch_issuer_cert
        if [ "${scenario}" = cached ]; then
            [ "${ISSUER_CERT}" = "${cached}" ] && [ -s "${ISSUER_CERT_TMP2}" ] && [ -z "${ISSUER_CERT_TMP}" ] && echo verified
        elif [ "${scenario}" = valid ]; then
            cmp -s "${ISSUER_CERT}" "${INTERMEDIATE}" && cmp -s "${cached}" "${INTERMEDIATE}" && echo matched
        fi
    )

    assertEquals "verify cached issuer without a download file" verified "$(runIssuerCheck cached)"
    assertEquals "use and cache the matching issuer" matched "$(runIssuerCheck valid)"
    assertEquals "IPv6 endpoint with IPv4-only CA" matched "$(runIssuerCheck valid '' -6)"
    assertEquals "IPv4 endpoint with IPv6-only CA" matched "$(runIssuerCheck valid '' -4 'test agent')"
    assertEquals "QUIC endpoint with HTTP issuer" matched "$(runIssuerCheck valid '' '' '' --http3)"
    assertEquals "QUIC endpoint with HTTP issuer and user agent" matched "$(runIssuerCheck valid '' '' 'test agent' --http3)"
    assertEquals "no matching issuer" "OCSP error: no matching CA issuer for certificate element 1" "$(runIssuerCheck invalid)"
    assertEquals "issuer download failed" "OCSP error: unable to download CA issuer for certificate element 1" "$(runIssuerCheck offline)"
    assertEquals "ignored download error" "" "$(runIssuerCheck offline 1)"
    assertEquals "ignored OCSP error" "" "$(runIssuerCheck invalid 1)"
}

testIssuerP7B() {
    # the CA Issuers URI points to a PEM encoded PKCS #7 bundle (#574)
    if [ -n "${PYTHON3}" ]; then

        create_temporary_test_file
        CA_KEY=${TEMPFILE}
        create_temporary_test_file
        CA_CERT=${TEMPFILE}
        create_temporary_test_file
        CONFIGURATION=${TEMPFILE}
        create_temporary_test_file
        KEY=${TEMPFILE}
        create_temporary_test_file
        CSR=${TEMPFILE}
        create_temporary_test_file
        CERTIFICATE=${TEMPFILE}
        create_temporary_test_file
        INDEX=${TEMPFILE}
        create_temporary_test_file
        WWW_LOG=${TEMPFILE}
        WWW=$(mktemp -d "${TMPDIR}/XXXXXX") || return 1

        cat <<'EOT' >"${CONFIGURATION}"
[ req ]
prompt = no
distinguished_name=req_distinguished_name

[ req_distinguished_name ]
commonName=localhost

[ v3_req ]
subjectAltName = DNS:localhost
authorityInfoAccess = caIssuers;URI:http://127.0.0.1:18080/issuer.p7b,OCSP;URI:http://127.0.0.1:18081
EOT

        ${OPENSSL} req -config ./openssl-test.cnf -extensions test_ca -new -x509 -newkey rsa:2048 -nodes -subj '/CN=p7b test CA' -keyout "${CA_KEY}" -out "${CA_CERT}" -days 30 >/dev/null 2>&1
        ${OPENSSL} req -new -newkey rsa:2048 -nodes -keyout "${KEY}" -out "${CSR}" -config "${CONFIGURATION}" >/dev/null 2>&1
        ${OPENSSL} x509 -req -in "${CSR}" -CA "${CA_CERT}" -CAkey "${CA_KEY}" -set_serial 1 -days 30 -extfile "${CONFIGURATION}" -extensions v3_req -out "${CERTIFICATE}" >/dev/null 2>&1
        ${OPENSSL} crl2pkcs7 -nocrl -certfile "${CA_CERT}" -out "${WWW}/issuer.p7b"
        printf 'V\t351231235959Z\t\t01\tunknown\t/CN=localhost\n' >"${INDEX}"

        "${PYTHON3}" -m http.server --bind 127.0.0.1 --directory "${WWW}" 18080 >"${WWW_LOG}" 2>&1 &
        WWW_PID=$!
        ${OPENSSL} ocsp -index "${INDEX}" -CA "${CA_CERT}" -rsigner "${CA_CERT}" -rkey "${CA_KEY}" -port 18081 -nrequest 1 >/dev/null 2>&1 &
        OCSP_PID=$!

        # A cold Python startup on macOS can take longer than one second.
        # Verify the actual bundle without consuming the single OCSP request.
        attempts=0
        ready=''
        while [ "${attempts}" -lt 100 ] && kill -0 "${WWW_PID}" 2>/dev/null; do
            if curl --noproxy '*' -fs --max-time 1 http://127.0.0.1:18080/issuer.p7b |
                cmp -s - "${WWW}/issuer.p7b"; then
                ready=1
                break
            fi
            attempts=$((attempts + 1))
            sleep 0.1
        done

        if [ -n "${ready}" ]; then
            # shellcheck disable=SC2086
            ${SCRIPT} ${TEST_DEBUG} --no-proxy --file "${CERTIFICATE}" --rootcert-file "${CA_CERT}" --ignore-sct --ignore-maximum-validity
            EXIT_CODE=$?
        fi

        kill "${WWW_PID}" "${OCSP_PID}" 2>/dev/null || :
        wait "${WWW_PID}" 2>/dev/null || :
        wait "${OCSP_PID}" 2>/dev/null || :
        rm -rf "${WWW}"

        if [ -z "${ready}" ]; then
            fail "Local issuer server did not serve issuer.p7b: $(cat "${WWW_LOG}")"
            return 1
        fi
        assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"

    else
        echo "Python 3 not installed: skipping PKCS #7 issuer test"
    fi
}

testCertificateWithEmptySAN() {
    CERT=$(createSelfSignedCertificate 30)

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --selfsigned --allow-empty-san --ignore-sig-alg --ignore-exp --ignore-ocsp --ignore-crl -m localhost
    EXIT_CODE=$?

    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
}

testCertificateWithEmptySANFail() {
    # Test with wrong CN's
    CERT=$(createSelfSignedCertificate 30)

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --selfsigned --allow-empty-san --ignore-sig-alg --ignore-exp --ignore-ocsp --ignore-crl -m wrong.com
    EXIT_CODE=$?

    assertEquals "wrong exit code" "${NAGIOS_CRITICAL}" "${EXIT_CODE}"
}

testCRLCache() {
    if ! "${OPENSSL}" x509 -help 2>&1 | grep -q -- '-ext '; then
        echo "OpenSSL cannot extract CRL distribution points, skipping CRL cache test"
        return
    fi
    createSelfSignedCertificate 90 localhost crl-cache >/dev/null
    create_temporary_test_file
    CRL_DATABASE=${TEMPFILE}
    create_temporary_test_file
    CRL_CONFIG=${TEMPFILE}
    create_temporary_test_file
    CRL_SOURCE=${TEMPFILE}
    create_temporary_test_file
    CRL_FETCHES=${TEMPFILE}
    create_temporary_test_file
    FAKE_CURL=${TEMPFILE}
    CACHE_DIR=$(mktemp -d "${TMPDIR}/XXXXXX") || return 1

    echo 'crlDistributionPoints = URI:http://ca.example.org/list.crl' >>"${CONFIGURATION}"
    "${OPENSSL}" req -new -x509 -key "${KEY}" -set_serial 42 -out "${CERTIFICATE}" -days 90 -config "${CONFIGURATION}" -extensions v3_req
    cat >"${CRL_CONFIG}" <<EOF_CA
[ ca ]
default_ca = test
[ test ]
database = ${CRL_DATABASE}
certificate = ${CERTIFICATE}
private_key = ${KEY}
default_md = sha256
default_crl_days = 7
EOF_CA
    cat >"${FAKE_CURL}" <<EOF_CURL
#!/bin/sh
if [ "\$1" = --manual ]; then
    echo --proxy
    exit 0
fi
echo fetch >>"${CRL_FETCHES}"
cat "${CRL_SOURCE}"
EOF_CURL
    chmod +x "${FAKE_CURL}"
    "${OPENSSL}" ca -gencrl -config "${CRL_CONFIG}" -out "${CRL_SOURCE}" 2>/dev/null
    assertEquals "generate CRL" 0 "$?"

    set -- -f "${CERTIFICATE}" --openssl "${OPENSSL}" --selfsigned --allow-empty-san --ignore-ocsp --ignore-sct --curl-bin "${FAKE_CURL}" --crl-cache "${CACHE_DIR}"
    "${SCRIPT}" "$@"
    assertEquals "populate cache" "${NAGIOS_OK}" "$?"
    "${SCRIPT}" "$@"
    assertEquals "reuse cache" "${NAGIOS_OK}" "$?"
    assertEquals "one download" 1 "$(grep -c fetch "${CRL_FETCHES}")"

    printf 'R\t351231235959Z\t240101000000Z\t2A\tunknown\t/CN=localhost\n' >"${CRL_DATABASE}"
    "${OPENSSL}" ca -gencrl -config "${CRL_CONFIG}" 2>/dev/null | "${OPENSSL}" crl -outform DER -out "${CRL_SOURCE}"
    touch -t 200001010000 "${CACHE_DIR}"/*.crl
    "${SCRIPT}" "$@"
    assertEquals "expired cache refreshed from DER" "${NAGIOS_CRITICAL}" "$?"
    "${SCRIPT}" "$@"
    assertEquals "cached revocation" "${NAGIOS_CRITICAL}" "$?"
    assertEquals "two downloads" 2 "$(grep -c fetch "${CRL_FETCHES}")"

    if "${OPENSSL}" ca -help 2>&1 | grep -q -- '-crl_nextupdate'; then
        for entry in "${CACHE_DIR}"/*.crl; do
            "${OPENSSL}" ca -gencrl -config "${CRL_CONFIG}" -crl_lastupdate 200101000000Z -crl_nextupdate 200102000000Z -out "${entry}" 2>/dev/null
            assertEquals "generate expired CRL" 0 "$?"
        done
        "${SCRIPT}" "$@"
        assertEquals "refresh past nextUpdate" "${NAGIOS_CRITICAL}" "$?"
        assertEquals "expired CRL downloaded again" 3 "$(grep -c fetch "${CRL_FETCHES}")"
    fi

    echo 'invalid' >"${CRL_SOURCE}"
    "${SCRIPT}" "$@" --crl-cache-max-age 0
    assertEquals "reject malformed refresh" "${NAGIOS_UNKNOWN}" "$?"
    "${SCRIPT}" "$@"
    assertEquals "failed refresh preserves valid entry" "${NAGIOS_CRITICAL}" "$?"
    rm -f "${CACHE_DIR}"/*.crl
    rmdir "${CACHE_DIR}"
}

testCRLCommandInjection() {

    # a CRL URI with shell metacharacters must never be executed

    create_temporary_test_file
    CONFIGURATION=${TEMPFILE}
    create_temporary_test_file
    KEY=${TEMPFILE}
    create_temporary_test_file
    CERT=${TEMPFILE}

    FLAG="$(mktemp -u "${TMPDIR}/pwnedXXXXXX")"

    cat <<EOT >"${CONFIGURATION}"
[req]
distinguished_name = dn
req_extensions = v3_req
prompt = no

[dn]
CN = example.com

[v3_req]
crlDistributionPoints = URI:http://crl.example.com/a.crl\\\\\"; touch \\\\\"${FLAG}
EOT

    ${OPENSSL} req -x509 -new -newkey rsa:2048 -nodes -keyout "${KEY}" -out "${CERT}" -days 30 -config "${CONFIGURATION}" -extensions v3_req >/dev/null 2>&1

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}"

    assertFalse "command injection via CRL URI: payload was executed" "[ -f '${FLAG}' ]"

}

testRSASignatureAlgorithms() {

    # --rsa must pass the signature algorithm list to OpenSSL without literal quotes

    if ! "${OPENSSL}" s_client -help 2>&1 | grep -q -- -sigalgs; then
        OUTPUT=$("${SCRIPT}" -H localhost -m localhost --assume-online --no-proxy --rsa --do-not-resolve 2>&1)
        assertEquals "unsupported --rsa must return UNKNOWN" "${NAGIOS_UNKNOWN}" "$?"
        assertContains "missing signature algorithm support" "${OUTPUT}" "does not support the -sigalgs option"
        return
    fi

    create_temporary_test_file
    KEY=${TEMPFILE}
    create_temporary_test_file
    CERT=${TEMPFILE}

    ${OPENSSL} req -config ./openssl-test.cnf -x509 -new -newkey rsa:2048 -nodes -keyout "${KEY}" -out "${CERT}" -days 30 -subj '/CN=localhost' -addext 'subjectAltName=DNS:localhost' >/dev/null 2>&1

    startTestServer || return 1

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --assume-online --no-proxy -H localhost --resolve 127.0.0.1 -p "${TEST_SERVER_PORT}" -m localhost --rsa --selfsigned --ignore-ocsp --ignore-crl --ignore-sct --ignore-maximum-validity
    EXIT_CODE=$?

    stopTestServer

    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"

}

startTestServer() {
    create_temporary_test_file
    TEST_SERVER_LOG=${TEMPFILE}
    # LibreSSL s_server accepts only a port, not a loopback address and port.
    if "${OPENSSL}" version | grep -q '^LibreSSL'; then
        if [ -z "${PYTHON3}" ]; then
            fail "Python 3 is required for the LibreSSL loopback test server"
            return 1
        fi
        # Cold Python and ssl imports can exceed five seconds on macOS CI.
        server_poll_limit=200
        server_backend=Python
        "${PYTHON3}" ./tls_server.py "${CERT}" "${KEY}" >"${TEST_SERVER_LOG}" 2>&1 &
    else
        server_poll_limit=50
        server_backend=OpenSSL
        "${OPENSSL}" s_server -accept 127.0.0.1:0 -cert "${CERT}" -key "${KEY}" -www >"${TEST_SERVER_LOG}" 2>&1 &
    fi
    TEST_SERVER_PID=$!
    TEST_SERVER_PORT=""
    ATTEMPTS=0
    while kill -0 "${TEST_SERVER_PID}" 2>/dev/null; do
        TEST_SERVER_PORT=$(sed -n 's/^ACCEPT 127\.0\.0\.1:\([1-9][0-9]*\)$/\1/p' "${TEST_SERVER_LOG}")
        if [ -n "${TEST_SERVER_PORT}" ] || [ "${ATTEMPTS}" -ge "${server_poll_limit}" ]; then
            break
        fi
        ATTEMPTS=$((ATTEMPTS + 1))
        sleep 0.1
    done
    if [ -z "${TEST_SERVER_PORT}" ]; then
        if kill -0 "${TEST_SERVER_PID}" 2>/dev/null; then
            server_failure="did not announce its port after ${ATTEMPTS} polls"
            stopTestServer
        else
            server_status=0
            wait "${TEST_SERVER_PID}" || server_status=$?
            TEST_SERVER_PID=""
            server_failure="exited before announcing its port (status ${server_status})"
        fi
        fail "Local ${server_backend} TLS server ${server_failure}: $(cat "${TEST_SERVER_LOG}")"
        return 1
    fi
}

stopTestServer() {
    if [ -n "${TEST_SERVER_PID}" ]; then
        kill "${TEST_SERVER_PID}" 2>/dev/null || :
        wait "${TEST_SERVER_PID}" 2>/dev/null || :
        TEST_SERVER_PID=""
    fi
}

testIPMatches() {
    create_temporary_test_file
    KEY=${TEMPFILE}
    create_temporary_test_file
    CERT=${TEMPFILE}
    create_temporary_test_file
    CONFIGURATION=${TEMPFILE}
    cat >"${CONFIGURATION}" <<'EOF'
[req]
distinguished_name=dn
x509_extensions=extensions
[dn]
[extensions]
subjectAltName=DNS:example.test,DNS:alias.test
EOF
    "${OPENSSL}" req -x509 -newkey rsa:2048 -nodes -keyout "${KEY}" -out "${CERT}" -days 60 -subj '/CN=example.test' -config "${CONFIGURATION}" >/dev/null 2>&1
    startTestServer || return 1

    checkIPMatch "${NAGIOS_CRITICAL}"
    checkIPMatch "${NAGIOS_OK}" -m example.test -m alias.test
    checkIPMatch "${NAGIOS_CRITICAL}" -m example.test -m wrong.test
    checkIPMatch "${NAGIOS_CRITICAL}" -m wrong.test --ignore-host-cn
    stopTestServer
    assertEquals 'DNS name with numeric labels' 0 "$(is_ip node1.2.example)"
    assertEquals 'bracketed IPv6' 1 "$(is_ip '[2001:db8::1]')"
}

checkIPMatch() {
    EXPECTED=$1
    shift
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --assume-online --no-proxy -H 127.0.0.1 -p "${TEST_SERVER_PORT}" --selfsigned --ignore-ocsp --ignore-crl --ignore-sct --ignore-maximum-validity "$@"
    assertEquals "IP target with $*" "${EXPECTED}" "$?"
}

# shellcheck disable=SC2034,SC2329,SC2317
testHTTP3Headers() {
    create_temporary_test_file
    header_curl=${TEMPFILE}
    cat >"${header_curl}" <<'EOF'
#!/bin/sh
case "$*" in
    '--help all') echo ' --http3 --http3-only' ;;
    '-q --http3-only --version') [ "$HTTP3_SUPPORTED" = yes ] || exit 2 ;;
    *) exit 1 ;;
esac
EOF
    chmod +x "${header_curl}"
    runHeaderCheck() (
        TEMPORARY_FILES=''
        export HTTP3_SUPPORTED="$1"
        shift
        check_s_client_option() { [ "$1" = -quic ]; }
        # shellcheck disable=SC2329
        check_endpoint() {
            exec_with_timeout() {
                shift 3
                echo "$*"
            }
            fetch_http_headers
            remove_temporary_test_files
            exit 0
        }
        main --no-proxy --assume-online --do-not-resolve -H test.example --curl-bin "${header_curl}" "$@"
    )
    output=$(runHeaderCheck yes --protocol h3 --require-http-header strict-transport-security --http-headers-path /probe -p 8443)
    assertContains "HTTP/3 header transport" "${output}" "--http3-only"
    assertContains "HTTP/3 header endpoint" "${output}" "https://test.example:8443/probe"
    output=$(runHeaderCheck no --quic --require-no-http-header Server --ignore-ocsp --ignore-crl)
    assertEquals "unsupported curl" "${NAGIOS_UNKNOWN}" "$?"
    assertContains "curl diagnostic" "${output}" "does not support --http3-only"
    output=$(runHeaderCheck yes -P h3 --check-http-headers)
    assertContains "HTTP/3 header preset" "${output}" "--http3-only"
    output=$(runHeaderCheck no -P h2 --require-http-header strict-transport-security)
    assertNotContains "HTTP/2 does not use QUIC" "${output}" "--http3-only"
    output=$(runHeaderCheck yes -P smtp --require-http-header strict-transport-security)
    assertEquals "reject non-HTTP headers" "${NAGIOS_UNKNOWN}" "$?"
}

testHTTP3Options() {
    runHTTP3Check() (
        TEMPORARY_FILES=''
        # Called by require_s_client_option in main.
        # shellcheck disable=SC2329,SC2317
        check_s_client_option() {
            case "$1" in
            -quic) [ "${QUIC_AVAILABLE}" = yes ] ;;
            -no_ssl2 | -no_ssl3) return 0 ;;
            *) return 1 ;;
            esac
        }
        # Invoked indirectly by main.
        # shellcheck disable=SC2329,SC2317
        check_endpoint() {
            echo "endpoint ${PROTOCOL} ${QUIC} ${PORT}${SSL_VERSION:+ ${SSL_VERSION}}${SSL_VERSION_DISABLED}"
            exit 0
        }
        main --no-proxy --assume-online --do-not-resolve -H test.example "$@"
    )

    QUIC_AVAILABLE=yes
    assertEquals "h3 enables QUIC" "endpoint h3 -quic 443" "$(runHTTP3Check --protocol h3)"
    assertEquals "QUIC selects h3" "endpoint h3 -quic 443" "$(runHTTP3Check --quic)"
    assertEquals "explicit h3 and QUIC" "endpoint h3 -quic 443" "$(runHTTP3Check --quic -P h3)"
    assertEquals "h2 uses TCP" "endpoint h2  443" "$(runHTTP3Check -P h2)"
    assertEquals "QUIC implies TLS 1.3" "endpoint h3 -quic 443" "$(runHTTP3Check --quic --tls1_3)"
    assertEquals "h3 after TLS version" "endpoint h3 -quic 443" "$(runHTTP3Check --tls1_3 -P h3)"
    assertEquals "redundant exclusions" "endpoint h3 -quic 443" "$(runHTTP3Check --no-ssl3 --quic --no-tls1_2)"
    for preset in --all --all-local; do
        assertEquals "QUIC with ${preset}" "endpoint h3 -quic 443" "$(runHTTP3Check --quic "${preset}" --ignore-http-headers)"
    done
    assertEquals "TCP retains TLS version" "endpoint h2  443 -tls1_3" "$(runHTTP3Check -P h2 --tls1_3)"
    assertEquals "TCP retains exclusions" "endpoint h2  443 -no_tls1_2" "$(runHTTP3Check -P h2 --no-tls1_2)"
    for conflict in --tls1_2 --ssl3 --dtls1_2 --no-tls1_3; do
        output=$(runHTTP3Check "${conflict}" --protocol h3)
        assertEquals "reject ${conflict} with h3" "${NAGIOS_CRITICAL}" "$?"
        assertContains "explain ${conflict}" "${output}" "QUIC requires TLS 1.3"
    done
    QUIC_AVAILABLE=no
    output=$(runHTTP3Check --protocol h3)
    assertEquals "missing local QUIC support" "${NAGIOS_UNKNOWN}" "$?"
    assertContains "QUIC capability diagnostic" "${output}" "s_client does not support the -quic option"
    output=$(runHTTP3Check --protocol h2 --quic)
    assertEquals "conflicting protocol" "${NAGIOS_CRITICAL}" "$?"
    assertContains "HTTP/3 diagnostic" "${output}" "--quic requires --protocol h3"
    unset QUIC_AVAILABLE
}

testOpenSSLCapabilityCache() {
    create_temporary_test_file
    probe_client=${TEMPFILE}
    create_temporary_test_file
    probe_resolver=${TEMPFILE}
    create_temporary_test_file
    export PROBE_LOG="${TEMPFILE}"
    cat >"${probe_client}" <<'EOF'
#!/bin/sh
echo "$1 $2" >>"${PROBE_LOG}"
case "$1 $2" in
's_client -help') exit 1 ;;
's_client not_a_real_option') echo ' -servername -name ' >&2; exit 1 ;;
'x509 -help') echo ' -ext value' >&2 ;;
'verify -help') echo ' -auth_level value' ;;
'ocsp -help') echo ' -header key=value' ;;
'version ') echo 'LibreSSL 3.8.0' ;;
*) exit 1 ;;
esac
EOF
    cat >"${probe_resolver}" <<'EOF'
#!/bin/sh
echo ';; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 42'
echo 'test.example. 60 IN A 192.0.2.1'
echo 'test.example. 60 IN A 192.0.2.2'
EOF
    chmod +x "${probe_client}" "${probe_resolver}"
    (
        TEMPORARY_FILES=''
        # Invoked indirectly by main.
        # shellcheck disable=SC2329,SC2317
        check_endpoint() {
            check_legacy_client_option -servername || exit 1
            check_legacy_client_option -name || exit 1
            if check_s_client_option -ocsp_check_leaf; then exit 1; fi
            check_x509_option -ext || exit 1
            check_verify_option -auth_level || exit 1
            load_ocsp_help
            [ "${OCSP_HELP}" = ' -header key=value' ] || exit 1
            echo "checked ${RESOLVE}"
        }
        OPENSSL="${probe_client}" main -4 --info --no-proxy --all-addresses -H test.example --dig-bin "${probe_resolver}"
    )
    assertEquals 'both endpoints support the requested options' 0 "$?"
    for probe in 's_client -help' 's_client not_a_real_option' 'x509 -help' 'verify -help' 'ocsp -help' 'version '; do
        assertEquals "one probe across both addresses: ${probe}" 1 "$(grep -Fxc "${probe}" "${PROBE_LOG}")"
    done
    unset PROBE_LOG
}

# shellcheck disable=SC2034,SC2329,SC2317
testAllAddresses() {
    create_temporary_test_file
    resolver=${TEMPFILE}
    cat >"${resolver}" <<'DIG'
#!/bin/sh
for rr in "$@"; do :; done
echo ";; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 42"
echo "test.example. 60 IN CNAME target.example."
case "${rr}" in
A)
    echo "target.example. 60 IN A 192.0.2.1"
    echo "target.example. 60 IN A 192.0.2.1"
    echo "target.example. 60 IN A 192.0.2.2"
    ;;
AAAA)
    echo "target.example. 60 IN AAAA 2001:db8::1"
    echo "target.example. 60 IN AAAA ::1"
    ;;
*) exit 1 ;;
esac
DIG
    chmod +x "${resolver}"

    runAddressCheck() (
        TEMPORARY_FILES=""
        # Invoked indirectly by main.
        # shellcheck disable=SC2329
        check_endpoint() {
            echo "${HOST} via ${RESOLVE}"
            case "${RESOLVE}" in
            192.0.2.1) exit 1 ;;
            2001:db8::1) exit 2 ;;
            *) exit 0 ;;
            esac
        }
        main --all-addresses -H test.example --dig-bin "${resolver}" "$@"
    )

    output=$(runAddressCheck)
    assertEquals "critical before a successful endpoint" 2 "$?"
    assertContains "two unique addresses per family" "${output}" "2/4 addresses OK"
    assertContains "host preserved" "${output}" "[2001:db8::1] test.example via 2001:db8::1"
    assertContains "last address checked" "${output}" "[::1] test.example via ::1"
    output=$(runAddressCheck -4)
    assertEquals "IPv4 warning" 1 "$?"
    assertNotContains "IPv4 only" "${output}" "2001:db8"
    output=$(runAddressCheck -6)
    assertEquals "IPv6 critical" 2 "$?"
    assertNotContains "IPv6 only" "${output}" "192.0.2."
    output=$(runAddressCheck --prometheus)
    assertContains "metrics identify addresses" "${output}" 'cert_valid{address="2001:db8::1"} 2'
    output=$(runAddressCheck --quiet)
    assertEquals "quiet status" 2 "$?"
    assertEquals "quiet output" "" "${output}"
    output=$(runAddressCheck --resolve 192.0.2.1)
    assertEquals "incompatible resolver" 3 "$?"
    printf '#!/bin/sh\nexit 0\n' >"${resolver}"
    output=$(runAddressCheck)
    assertEquals "empty DNS response" 3 "$?"
    cat >"${resolver}" <<'DIG'
#!/bin/sh
for rr in "$@"; do :; done
case "${rr}" in
A) echo "test.example. 60 IN A 192.0.2.2" ;;
AAAA) echo ";; ->>HEADER<<- opcode: QUERY, status: SERVFAIL, id: 42" ;;
*) exit 1 ;;
esac
DIG
    output=$(runAddressCheck)
    assertEquals "failed family lookup prevents OK" 3 "$?"
    assertContains "healthy family still checked" "${output}" "[192.0.2.2]"
    output=$(runAddressCheck -4)
    assertEquals "successful address" 0 "$?"
}

testLoggingModes() (
    DEBUG=0
    DEBUG_FILE=''
    export DEBUG_TIME=''
    VERBOSE=0
    INFO=''
    INFO_OUTPUT=''
    assertEquals 'quiet debug' '' "$(debuglog hidden 2>&1)"
    assertEquals 'quiet verbose' '' "$(verboselog hidden)"
    info hidden value
    assertEquals 'quiet info' '' "${INFO_OUTPUT}"

    DEBUG=1
    VERBOSE=1
    assertEquals 'default debug level' '[DBG] visible' "$(debuglog visible 2>&1)"
    assertEquals 'default verbose level' visible "$(verboselog visible)"
    assertEquals 'verbose level filter' '' "$(verboselog hidden 2)"
    DEBUG_FILE=$(mktemp "${TMPDIR}/XXXXXX") || exit 1
    trap 'rm -f "${DEBUG_FILE}"' EXIT
    assertEquals 'debug level filter' '' "$(debuglog detailed 2 2>&1)"
    assertEquals 'file retains filtered messages' detailed "$(cat "${DEBUG_FILE}")"

    export INFO=1
    info heading
    info label value
    info footer
    assertEquals 'info formatting' "$(printf 'heading\n%-32svalue\nfooter' label)" "${INFO_OUTPUT}"
)

# shellcheck disable=SC2034,SC2329,SC2317
testCachedIssuerNames() (
    # A simple cached DN must not require another OpenSSL invocation.
    issuer_row=$(printf 'CN = leaf\tC = US, O = Example Inc., CN = CA, CN = Second\tstart\tend\t01')
    output=$(OPENSSL=false chain_issuer "${issuer_row}" unused)
    assertEquals 'ordered issuer values' "$(printf 'Example Inc.\nCA\nSecond')" "${output}" || exit 1

    # Only the multiline rendering distinguishes quoted separators and
    # multi-valued RDNs unambiguously.
    openssl_certificate() {
        printf 'issuer=\n    O=Example, Inc.\n    CN=Example CA\n'
    }
    for dn in 'O = "Example, Inc.", CN = Example CA' 'O = Example\, Inc., CN = Example CA' 'O = Example + CN = Example CA'; do
        issuer_row=$(printf 'CN = leaf\t%s\tstart\tend\t01' "${dn}")
        assertEquals "fallback for ${dn}" "$(printf 'Example, Inc.\nExample CA')" "$(chain_issuer "${issuer_row}" unused)" || exit 1
    done
)

testCertificateFileInput() (
    # File input must work even if the filename contains spaces.
    pem_dir=$(mktemp -d "${TMPDIR}/XXXXXX") || exit 1
    trap 'rm -f "${pem_dir}/input file.pem" "${pem_dir}/probe"; rmdir "${pem_dir}"' EXIT
    cp corti.li.pem "${pem_dir}/input file.pem"
    cat >"${pem_dir}/probe" <<'EOF_PROBE'
#!/bin/sh
while [ "$#" -gt 0 ]; do
    if [ "$1" = -in ]; then printf '%s\n' "$2"; exit 0; fi
    shift
done
cat
EOF_PROBE
    chmod +x "${pem_dir}/probe"
    output=$(OPENSSL="${pem_dir}/probe" openssl_certificate "${pem_dir}/input file.pem" x509 -noout)
    assertEquals 'pass the file directly' "${pem_dir}/input file.pem" "${output}" || exit 1
    output=$(OPENSSL="${pem_dir}/probe" openssl_certificate 'inline data' x509 -noout)
    assertEquals 'inline input still uses stdin' 'inline data' "${output}" || exit 1
)

testLazyCertificateAttributes() (
    stub_dir=$(mktemp -d "${TMPDIR}/XXXXXX") || exit 1
    trap 'rm -f "${stub_dir}/openssl" "${stub_dir}/calls"; rmdir "${stub_dir}"' EXIT
    export REAL_OPENSSL="${OPENSSL}"
    cat >"${stub_dir}/openssl" <<'EOF'
#!/bin/sh
echo "$*" >>"${0%/*}/calls"
exec "${REAL_OPENSSL}" "$@"
EOF
    chmod +x "${stub_dir}/openssl"
    set -- --openssl "${stub_dir}/openssl" --assume-online --do-not-resolve --no-proxy -H corti.li -f corti.li.pem --rootcert-file cabundle.crt --ignore-exp --ignore-ocsp --ignore-crl --ignore-sct
    "${SCRIPT}" "$@" >/dev/null
    assertEquals 'ordinary file check' 0 "$?"
    grep -E -- ' -(fingerprint|email|ocsp_uri|ext keyUsage)( |$)' "${stub_dir}/calls" >/dev/null
    assertEquals 'skip optional attributes' 1 "$?" || exit 1
    grep -q -- ' -subject -nameopt utf8' "${stub_dir}/calls"
    assertEquals 'skip detailed subject' 1 "$?" || exit 1
    grep -q '^s_client ' "${stub_dir}/calls"
    assertEquals 'offline checks skip TLS client probes' 1 "$?" || exit 1
    "${SCRIPT}" "$@" --info >/dev/null
    assertEquals 'detailed file check' 0 "$?"
    for attribute in fingerprint email ocsp_uri; do
        grep -q -- " -${attribute}" "${stub_dir}/calls"
        assertEquals "info requests ${attribute}" 0 "$?"
    done
)

testHostPatterns() (
    for address in 192.0.2.1 001.02.3.004 ::1 2001:db8::1 '[2001:db8::1]'; do
        assertEquals "IP address: ${address}" 1 "$(is_ip "${address}")"
    done
    for address in 1.2.3 1.2.3.4.5 1..2.3 1234.2.3.4 .1.2.3 1.2.3. host.example; do
        assertEquals "not an IP address: ${address}" 0 "$(is_ip "${address}")"
    done

    host_home=$(mktemp -d "${TMPDIR}/XXXXXX") || exit 1
    trap 'rm -f "${host_home}/.check_ssl_cert-cache"; rmdir "${host_home}"' EXIT
    touch "${host_home}/.check_ssl_cert-cache"
    set -- --assume-online --do-not-resolve --no-proxy -f corti.li.pem --rootcert-file cabundle.crt --ignore-exp --ignore-ocsp --ignore-crl --ignore-sct
    output=$(HOME="${host_home}" "${SCRIPT}" "$@" -H https://corti.li./path)
    assertEquals 'URL with trailing DNS dot' 0 "$?"
    assertContains 'normalised hostname' "${output}" 'corti.li:443'
    output=$(HOME="${host_home}" "${SCRIPT}" "$@" -v -H _mail.example)
    assertEquals 'allow underscore' 0 "$?"
    assertContains 'underscore warning' "${output}" 'contains an underscore'
    for address in xn--bcher-kva.example '[2001:db8::1]'; do
        HOME="${host_home}" "${SCRIPT}" "$@" -H "${address}" >/dev/null
        assertEquals "accepted host: ${address}" 0 "$?"
    done
    for address in 'bad host' bad/name "$(printf 'b\303\274cher.example')"; do
        output=$(HOME="${host_home}" "${SCRIPT}" "$@" -H "${address}" 2>&1)
        assertEquals "rejected host: ${address}" 3 "$?"
        assertContains 'invalid hostname diagnostic' "${output}" 'Invalid host name'
    done
)

testNoNmapDNSLookup() (
    stub_dir=$(mktemp -d "${TMPDIR}/XXXXXX") || exit 1
    trap 'rm -f "${stub_dir}/host" "${stub_dir}/called"; rmdir "${stub_dir}"' EXIT
    cat >"${stub_dir}/host" <<'EOF'
#!/bin/sh
echo "$*" >>"${0%/*}/called"
exit 1
EOF
    chmod +x "${stub_dir}/host"
    set -- --do-not-resolve --nmap-with-proxy -H corti.li -f corti.li.pem --rootcert-file cabundle.crt --ignore-exp --ignore-ocsp --ignore-crl --ignore-sct
    PATH="${stub_dir}:${PATH}" "${SCRIPT}" "$@" --assume-online
    assertEquals 'offline certificate check' "${NAGIOS_OK}" "$?" || exit 1
    assertFalse 'disabled nmap must not trigger DNS' "[ -f '${stub_dir}/called' ]" || exit 1
    PATH="${stub_dir}:${PATH}" "${SCRIPT}" "$@" --nmap-bin "${stub_dir}/host"
    assertEquals 'file check without scans' "${NAGIOS_OK}" "$?" || exit 1
    assertFalse 'unused nmap must not trigger DNS' "[ -f '${stub_dir}/called' ]"
)

testIPv6Nmap() {
    create_temporary_test_file
    FAKE_NMAP=${TEMPFILE}
    create_temporary_test_file
    export NMAP_ARGS_FILE="${TEMPFILE}"
    cat >"${FAKE_NMAP}" <<'EOF'
#!/bin/sh
echo "$*" >>"${NMAP_ARGS_FILE}"
echo '| ssl-enum-ciphers:'
echo '|_  least strength: A'
EOF
    chmod +x "${FAKE_NMAP}"
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -H 2001:1234::1 -f corti.li.pem --rootcert-file cabundle.crt --ignore-exp --ignore-ocsp --ignore-crl --ignore-sct --nmap-with-proxy --nmap-bin "${FAKE_NMAP}" --check-ciphers A --require-no-tls1
    assertEquals 'IPv6 cipher and protocol checks' "${NAGIOS_OK}" "$?"
    assertEquals 'both scans must use the unbracketed address' 2 "$(grep -c ' 2001:1234::1' "${NMAP_ARGS_FILE}")"
    unset NMAP_ARGS_FILE
}

testRequireNoTlsWithoutNmap() {

    # --require-no-tls* is checked with nmap: without nmap it must not
    # silently succeed. --assume-online disables nmap deterministically,
    # independently of whether nmap is installed on the test system.
    # shellcheck disable=SC2086
    OUTPUT=$(${SCRIPT} ${TEST_DEBUG} --assume-online --do-not-resolve -H corti.li -f corti.li.pem --rootcert-file cabundle.crt --ignore-exp --ignore-ocsp --ignore-crl --ignore-sct --require-no-tls1 2>&1)
    EXIT_CODE=$?
    assertEquals "--require-no-tls1 without nmap must not succeed" "${NAGIOS_UNKNOWN}" "${EXIT_CODE}"
    assertContains "error message must mention nmap" "${OUTPUT}" "require nmap"

}

testCheckCiphersWithoutNmap() {

    # --assume-online disables nmap (see testRequireNoTlsWithoutNmap). Without
    # --nmap-with-proxy a configured proxy gives a different error.
    for OPTION in '--check-ciphers A' '--check-ciphers-warnings'; do
        # shellcheck disable=SC2086
        OUTPUT=$(${SCRIPT} ${TEST_DEBUG} --nmap-with-proxy --assume-online --do-not-resolve -H corti.li -f corti.li.pem --rootcert-file cabundle.crt --ignore-exp --ignore-ocsp --ignore-crl --ignore-sct ${OPTION} 2>&1)
        EXIT_CODE=$?
        assertEquals "${OPTION} without nmap must not succeed" "${NAGIOS_UNKNOWN}" "${EXIT_CODE}"
        assertContains "error message must mention nmap" "${OUTPUT}" "require nmap"
    done

    # Keep --all offline while allowing both presets to reach the cipher check.
    create_temporary_test_file
    LABS_CURL=${TEMPFILE}
    cat >"${LABS_CURL}" <<'EOF_CURL'
#!/bin/sh
case "$1" in
    --manual) echo --proxy ;;
    *) echo '{"status":"READY","endpoints":[{"grade":"A"}]}' ;;
esac
EOF_CURL
    chmod +x "${LABS_CURL}"
    for OPTION in --all-local --all; do
        # shellcheck disable=SC2086
        OUTPUT=$(${SCRIPT} ${TEST_DEBUG} -v --nmap-with-proxy --assume-online --do-not-resolve -H corti.li -f corti.li.pem --rootcert-file cabundle.crt --ignore-exp --ignore-ocsp --ignore-crl --ignore-sct --ignore-http-headers --curl-bin "${LABS_CURL}" "${OPTION}" 2>&1)
        EXIT_CODE=$?
        assertEquals "${OPTION} without nmap: ${OUTPUT}" "${NAGIOS_OK}" "${EXIT_CODE}"
        assertContains "${OPTION} must reach the cipher check" "${OUTPUT}" "nmap disabled: cannot check ciphers"
    done

}

testDANE() {

    # the TLSA records must be passed to OpenSSL as single arguments

    if ! "${OPENSSL}" s_client -help 2>&1 | grep -q -- -dane_tlsa_rrdata; then
        echo "Skipping DANE tests as there is no DANE support in OpenSSL"
        return
    fi

    create_temporary_test_file
    KEY=${TEMPFILE}
    create_temporary_test_file
    CERT=${TEMPFILE}
    create_temporary_test_file
    FAKE_DIG=${TEMPFILE}

    ${OPENSSL} req -config ./openssl-test.cnf -x509 -new -newkey rsa:2048 -nodes -keyout "${KEY}" -out "${CERT}" -days 30 -subj '/CN=localhost' -addext 'subjectAltName=DNS:localhost' >/dev/null 2>&1

    HASH=$(${OPENSSL} x509 -in "${CERT}" -noout -pubkey | ${OPENSSL} pkey -pubin -outform DER | ${OPENSSL} dgst -sha256 | sed 's/.* //')
    WRONG_HASH=$(printf '%064d' 0)

    startTestServer || return 1

    # two records (e.g., during a key rollover): one matches
    printf '#!/bin/sh\necho "3 1 1 %s"\necho "3 1 1 %s"\n' "${WRONG_HASH}" "${HASH}" >"${FAKE_DIG}"
    chmod +x "${FAKE_DIG}"

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --assume-online --no-proxy -H localhost --resolve 127.0.0.1 -p "${TEST_SERVER_PORT}" -m localhost --dane --dig-bin "${FAKE_DIG}" --selfsigned --ignore-ocsp --ignore-crl --ignore-sct --ignore-maximum-validity
    EXIT_CODE=$?
    assertEquals "wrong exit code with --dane" "${NAGIOS_OK}" "${EXIT_CODE}"

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --assume-online --no-proxy -H localhost --resolve 127.0.0.1 -p "${TEST_SERVER_PORT}" -m localhost --dane 311 --dig-bin "${FAKE_DIG}" --selfsigned --ignore-ocsp --ignore-crl --ignore-sct --ignore-maximum-validity
    EXIT_CODE=$?
    assertEquals "wrong exit code with --dane 311" "${NAGIOS_OK}" "${EXIT_CODE}"

    # no matching record
    printf '#!/bin/sh\necho "3 1 1 %s"\n' "${WRONG_HASH}" >"${FAKE_DIG}"

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --assume-online --no-proxy -H localhost --resolve 127.0.0.1 -p "${TEST_SERVER_PORT}" -m localhost --dane --dig-bin "${FAKE_DIG}" --selfsigned --ignore-ocsp --ignore-crl --ignore-sct --ignore-maximum-validity
    EXIT_CODE=$?
    assertEquals "wrong exit code with a wrong TLSA record" "${NAGIOS_CRITICAL}" "${EXIT_CODE}"

    stopTestServer

}

testFloatingPointThresholds() {
    checkLoopback "${NAGIOS_OK}" --warning 2.5 --critical 1.5
}

testFloatingPointThresholdsExpired() {

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f ./corti.li.pem --rootcert-file cabundle.crt --ignore-ocsp --ignore-crl --ignore-sct --warning 2.5 --critical 1.5
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_CRITICAL}" "${EXIT_CODE}"

}

testFloatingPointThresholdsRecentlyExpired() {

    create_temporary_test_file
    FAKE_DATE=${TEMPFILE}

    cat <<'EOT' >"${FAKE_DATE}"
#!/bin/sh

case "$1" in
    --version)
        echo 'date (GNU coreutils) 9.0'
        ;;
    +%s)
        echo 1748312553
        ;;
    -d)
        echo 1748308953
        ;;
    *)
        exit 1
        ;;
esac
EOT
    chmod +x "${FAKE_DATE}"

    create_temporary_test_file
    EXPIRED_CERT=${TEMPFILE}
    # Keep only the leaf so --ignore-incomplete-chain reaches the expiry check.
    "${OPENSSL}" x509 -in ./corti.li.pem -out "${EXPIRED_CERT}"

    # The fake date reports one hour after corti.li.pem's expiry.
    # Use the local fixture so connection failures cannot hide the expiry message.
    # shellcheck disable=SC2086
    OUTPUT=$(${SCRIPT} ${TEST_DEBUG} -f "${EXPIRED_CERT}" --ignore-incomplete-chain --ignore-ocsp --ignore-crl --ignore-sct --warning 1.0 --critical 0 --date "${FAKE_DATE}" --first-element-only 2>&1)
    EXIT_CODE=$?
    echo "${OUTPUT}"

    assertEquals "wrong exit code" "${NAGIOS_CRITICAL}" "${EXIT_CODE}"

    echo "${OUTPUT}" | grep -q 'less than a day ago'
    assertEquals "wrong expiry description" 0 $?

}

testFloatingPointThresholdsWrongUsage() {
    output=$("${SCRIPT}" --assume-online --do-not-resolve --no-proxy -H corti.li -f corti.li.pem --warning 1.5 --critical 2.5 --ignore-ocsp 2>&1)
    assertEquals 'reversed fractional thresholds' "${NAGIOS_UNKNOWN}" "$?"
    assertContains 'threshold order diagnostic' "${output}" '--warning (1.5) is less than --critical (2.5)'
}

testFailureFormat() {
    template='[%STATUS%] %MESSAGE%'
    output=$("${SCRIPT}" --format "${template}" --invalid-option)
    assertEquals "unknown exit code" "${NAGIOS_UNKNOWN}" "$?"
    assertEquals "early error" "[UNKNOWN] invalid option: --invalid-option" "${output}"

    output=$("${SCRIPT}" --format '%SHORTNAME% OK' --invalid-option)
    assertEquals "success template must not mask errors" "SSL_CERT UNKNOWN: invalid option: --invalid-option" "${output}"

    output=$("${SCRIPT}" --format "${template}" --quiet --invalid-option)
    assertEquals "quiet output" "" "${output}"

    CERT=$(createSelfSignedCertificate 30)
    set -- --format "${template}" -f "${CERT}" --selfsigned --allow-empty-san --ignore-sig-alg
    output=$("${SCRIPT}" "$@" --warning 50 --critical 40)
    assertEquals "critical exit code" "${NAGIOS_CRITICAL}" "$?"
    assertContains "critical message" "${output}" "[CRITICAL] x509 certificate element 1"
    assertContains "performance data" "${output}" "|days_chain_elem1="

    output=$("${SCRIPT}" "$@" --warning 50 --critical 10 --no-perf)
    assertEquals "warning exit code" "${NAGIOS_WARNING}" "$?"
    assertContains "warning message" "${output}" "[WARN] x509 certificate element 1"
    assertNotContains "performance data disabled" "${output}" "|days_chain_elem1="

    output=$("${SCRIPT}" "$@" --warning 10 --critical 5 --no-perf)
    assertEquals "success exit code" "${NAGIOS_OK}" "$?"
    assertEquals "no diagnostic on success" "[OK] " "${output}"
}

testLiteralFormatMessage() {
    diagnostic='A & B | %HOST% \\path
second line'
    assertEquals "preserve diagnostic text" "${diagnostic} / ${diagnostic}" "$(format_template '%MESSAGE% / %MESSAGE%' "${diagnostic}")"
}

testCertExpiringInLessThanOneDay() {

    CERT=$(createSelfSignedCertificate 1)

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --warning 1.5 --critical 0.5 --selfsigned --allow-empty-san --ignore-sig-alg
    EXIT_CODE=$?

    assertEquals "wrong exit code" "${NAGIOS_WARNING}" "${EXIT_CODE}"

}

testExpiringCertWithoutCNInChain() {

    create_temporary_test_file
    KEY=${TEMPFILE}
    create_temporary_test_file
    CHAIN=${TEMPFILE}

    # a certificate expiring soon followed by a valid one, both without a CN
    for DAYS in 5 100; do
        "${OPENSSL}" req -config ./openssl-test.cnf -x509 -newkey rsa:2048 -nodes -keyout "${KEY}" -days "${DAYS}" -subj "/O=Test ${DAYS}" >>"${CHAIN}" 2>/dev/null
    done

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CHAIN}" --warning 20 --critical 10 --selfsigned --allow-empty-san --ignore-sig-alg
    EXIT_CODE=$?

    assertEquals "wrong exit code" "${NAGIOS_CRITICAL}" "${EXIT_CODE}"

}

testP256IntermediateCA() {
    createTestChain secp384r1 prime256v1 rsa
    checkP256CA "${NAGIOS_WARNING}" 'element 2 (test-intermediate)'
    # independent of the expiration checks
    checkP256CA "${NAGIOS_WARNING}" 'element 2 (test-intermediate)' --ignore-exp
}

testP256RootCA() {
    createTestChain prime256v1 secp384r1 secp384r1
    checkP256CA "${NAGIOS_WARNING}" 'element 3 (test-root)'
}

testP256IntermediateAndRootCA() {
    createTestChain prime256v1 prime256v1 prime256v1
    checkP256CA "${NAGIOS_WARNING}" 'element 2 (test-intermediate), element 3 (test-root)'
    checkP256CA "${NAGIOS_WARNING}" 'element 3 (test-root)' --skip-element 2
    checkP256CA "${NAGIOS_WARNING}" 'element 2 (test-intermediate)' --element 2
    checkP256CA "${NAGIOS_OK}" '' --element 1
    checkP256CA "${NAGIOS_OK}" '' --first-element-only
    checkP256CA "${NAGIOS_OK}" '' --ignore-p256-ca
    checkP256CA "${NAGIOS_OK}" 'element 2 (test-intermediate), element 3 (test-root)' --ignore-p256-ca --verbose
}

testRootInDeliveredChain() {
    createTestChain rsa rsa rsa
    # Include the subject and issuer lines printed by s_client -showcerts.
    {
        cat "${LEAF}" "${INTERMEDIATE}"
        printf ' 2 s:CN = test-root\n   i:CN = test-root\n'
        cat "${ROOT}"
    } >"${CHAIN}"
    set -- -f "${CHAIN}" --rootcert-file "${ROOT}" --ignore-sct --ignore-ocsp --ignore-crl
    output=$("${SCRIPT}" "$@" --check-chain)
    assertEquals "extra root is a warning" "${NAGIOS_WARNING}" "$?"
    assertContains "root diagnostic" "${output}" "The root certificate is unnecessarily present"
    "${SCRIPT}" "$@"
    assertEquals "chain check disabled" "${NAGIOS_OK}" "$?"
    "${SCRIPT}" "$@" --check-chain --match wrong.example.org
    assertEquals "name mismatch remains critical" "${NAGIOS_CRITICAL}" "$?"

    {
        printf ' 0 s:CN = test-root\n   i:CN = test-root\n'
        cat "${ROOT}"
    } >"${CHAIN}"
    "${SCRIPT}" "$@" --check-chain --selfsigned --allow-empty-san --match test-root
    assertEquals "standalone self-signed certificate" "${NAGIOS_OK}" "$?"
}

testP256CADoesNotHideCritical() {
    createTestChain secp384r1 prime256v1 rsa
    checkP256CA "${NAGIOS_CRITICAL}" '' -m wrong.com
}

testP256Leaf() {
    # only the keys of the CAs are relevant
    createTestChain secp384r1 secp384r1 prime256v1
    checkP256CA "${NAGIOS_OK}" ''
    createTestChain rsa rsa prime256v1
    checkP256CA "${NAGIOS_OK}" ''
    # a file with a leaf after the CAs
    cat "${LEAF}" "${INTERMEDIATE}" "${ROOT}" "${LEAF}" >"${CHAIN}"
    checkP256CA "${NAGIOS_OK}" ''
}

testOther256BitCurveCA() {
    createTestChain secp256k1 secp256k1 rsa
    checkP256CA "${NAGIOS_OK}" ''
}

testSSLLabsAPI() {
    createSelfSignedCertificate 90 >/dev/null
    create_temporary_test_file
    LABS_CURL=${TEMPFILE}
    create_temporary_test_file
    LABS_ARGS=${TEMPFILE}
    create_temporary_test_file
    LABS_RESPONSE=${TEMPFILE}
    cat >"${LABS_CURL}" <<EOF_CURL
#!/bin/sh
if [ "\$1" = --manual ]; then
    echo --proxy
    exit 0
fi
printf '%s\\n' "\$@" >>"${LABS_ARGS}"
cat "${LABS_RESPONSE}"
EOF_CURL
    chmod +x "${LABS_CURL}"
    set -- -f "${CERTIFICATE}" --selfsigned --ignore-sct --ignore-ocsp --ignore-crl --allow-empty-san --curl-bin "${LABS_CURL}" -L A --sni tls.example.org
    echo '{"status":"READY","endpoints":[{"grade":"A"}]}' >"${LABS_RESPONSE}"
    output=$("${SCRIPT}" "$@" --ssl-labs-email admin+tls@example.org --ignore-ssl-labs-cache)
    assertEquals "v4 assessment" 0 "$?"
    assertContains "grade reported" "${output}" 'SSL Labs grade: A'
    assertContains "v4 request" "$(cat "${LABS_ARGS}")" 'https://api.ssllabs.com/api/v4/analyze?host=tls.example.org&startNew=on'
    assertContains "registered address in one header" "$(cat "${LABS_ARGS}")" 'email: admin+tls@example.org'

    : >"${LABS_ARGS}"
    echo '{"errors":[{"message":"Email is not registered"}]}' >"${LABS_RESPONSE}"
    output=$("${SCRIPT}" "$@" --ssl-labs-email admin@example.org --timeout 15)
    assertEquals "registration error" 2 "$?"
    assertContains "API error returned immediately" "${output}" 'Email is not registered'
    assertNotContains "no downgrade on v4 error" "$(cat "${LABS_ARGS}")" '/v3/'

    : >"${LABS_ARGS}"
    echo '{"status":"READY","endpoints":[{"grade":"B"}]}' >"${LABS_RESPONSE}"
    output=$("${SCRIPT}" "$@" 2>&1)
    assertEquals "legacy grade below threshold" 2 "$?"
    assertContains "legacy warning" "${output}" 'deprecated'
    assertContains "legacy request" "$(cat "${LABS_ARGS}")" '/api/v3/analyze?host=tls.example.org'
    assertNotContains "legacy request has no email" "$(cat "${LABS_ARGS}")" 'email:'

    output=$("${SCRIPT}" "$@" --ssl-labs-email 'admin@example.org
X-Test: invalid')
    assertEquals "reject multiline addresses" 3 "$?"
}

testSecurityLevelFiles() {
    if ! "${OPENSSL}" verify -help 2>&1 | grep -q -- '-auth_level'; then
        echo "Skipping security level tests without openssl verify -auth_level"
        return
    fi

    createTestChain rsa rsa rsa
    set -- --openssl "${OPENSSL}" --security-level 2 --ignore-ocsp --ignore-crl --ignore-sct --rootcert-file "${ROOT}"
    "${SCRIPT}" "$@" -f "${CHAIN}"
    assertEquals "2048-bit RSA chain at level 2" "${NAGIOS_OK}" "$?"

    create_temporary_test_file
    LEAF_KEY=${TEMPFILE}
    "${OPENSSL}" req -config ./openssl-test.cnf -new -newkey rsa:1024 -nodes -keyout "${LEAF_KEY}" -subj '/CN=localhost' -out "${CSR}" 2>/dev/null
    "${OPENSSL}" x509 -req -in "${CSR}" -CA "${INTERMEDIATE}" -CAkey "${INTERMEDIATE_KEY}" -set_serial 4 -days 90 -sha256 -extfile "${EXTENSIONS}" -extensions leaf -out "${LEAF}" 2>/dev/null
    cat "${LEAF}" "${INTERMEDIATE}" >"${CHAIN}"
    output=$("${SCRIPT}" "$@" -f "${CHAIN}")
    assertEquals "weak leaf in a bundle" "${NAGIOS_CRITICAL}" "$?"
    assertContains "weak leaf diagnostic" "${output}" "EE certificate key too weak"

    "${OPENSSL}" x509 -req -in "${CSR}" -CA "${ROOT}" -CAkey "${ROOT_KEY}" -set_serial 5 -days 90 -sha256 -extfile "${EXTENSIONS}" -extensions leaf -out "${LEAF}" 2>/dev/null
    # Reproduce an incidental CRL substring without relying on random PEM data.
    echo '# CRL distribution metadata' >>"${LEAF}"
    output=$("${SCRIPT}" "$@" -f "${LEAF}")
    assertEquals "weak standalone leaf" "${NAGIOS_CRITICAL}" "$?"
    assertContains "standalone diagnostic" "${output}" "EE certificate key too weak"
}

testP256SelfSigned() {
    # a single certificate marked as CA is not an intermediate or root CA
    createTestChain prime256v1 rsa rsa
    CHAIN=${ROOT}
    checkP256CA "${NAGIOS_OK}" '' --selfsigned --allow-empty-san -m test-root
}

testMaxDateOn32BitSystems() {

    # generate a cert expiring after 2038-01-19
    CERT=$(createSelfSignedCertificate 7000)

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --warning 2 --critical 1 --selfsigned --allow-empty-san --ignore-sig-alg --ignore-maximum-validity
    EXIT_CODE=$?

    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --warning 2 --critical 1 --selfsigned --allow-empty-san --ignore-sig-alg --ignore-maximum-validity 2>&1 | grep -q 'invalid date'
    EXIT_CODE=$?

    assertEquals "Invalid date" 1 "${EXIT_CODE}"

}

testNoCRLDistributionPoint() {

    CERT=$(createSelfSignedCertificate)

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --selfsigned --allow-empty-san --ignore-sig-alg 2>&1 | grep -q 'No extensions in certificate'
    EXIT_CODE=$?

    assertEquals "OpenSSL message in the output" 1 "${EXIT_CODE}"

}

testMaximumValidityFailed() {
    # generate a cert expiring in 400 days
    CERT=$(createSelfSignedCertificate 400)
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --selfsigned --allow-empty-san --ignore-sig-alg
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_CRITICAL}" "${EXIT_CODE}"
}

testMaximumValidityShort() {
    # generate a cert expiring in 400 days
    CERT=$(createSelfSignedCertificate 400)
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --selfsigned --allow-empty-san --ignore-sig-alg --maximum-validity 20
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_CRITICAL}" "${EXIT_CODE}"
}

testMaximumValidityLong() {
    # generate a cert expiring in 400 days
    CERT=$(createSelfSignedCertificate 400)
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --selfsigned --allow-empty-san --ignore-sig-alg --maximum-validity 500
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
}

testMaximumValidityIgnored() {
    # generate a cert expiring in 400 days
    CERT=$(createSelfSignedCertificate 400)
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --selfsigned --allow-empty-san --ignore-sig-alg --ignore-maximum-validity
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
}

testCachedCertificateAttributes() (
    OPENSSL_COMMAND=x509
    export CERT=leaf CHAIN_CACHE=unused
    export chain_element=intermediate
    # Empty distinguished names must not shift dates or serial numbers.
    LEAF_CACHE_ROW=$(printf '\t\tleaf start\tleaf end\t000A')
    element_cache_row=$(printf 'CN = intermediate\tCN = root\tCA start\tCA end\t00BC')
    export LEAF_CACHE_ROW element_cache_row
    assertEquals 'empty subject' 'CN unavailable' "$(extract_cert_attribute cn "${CERT}")"
    assertEquals 'leaf start' 'leaf start' "$(extract_cert_attribute startdate "${CERT}")"
    assertEquals 'leaf end' 'leaf end' "$(extract_cert_attribute enddate "${CERT}")"
    assertEquals 'leaf serial' '000A' "$(extract_cert_attribute serial "${CERT}")"
    assertEquals 'issuer CN' intermediate "$(extract_cert_attribute cn "${chain_element}")"
    assertEquals 'issuer start' 'CA start' "$(extract_cert_attribute startdate "${chain_element}")"
    assertEquals 'issuer end' 'CA end' "$(extract_cert_attribute enddate "${chain_element}")"
    assertEquals 'issuer serial' '00BC' "$(extract_cert_attribute serial "${chain_element}")"
)

testChainOK() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f ./fullchain.pem --rootcert-file cabundle.crt --allow-empty-san --ignore-sct --ignore-exp --ignore-ocsp --ignore-crl --ignore-maximum-validity
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
}

# Variables and function stubs are consumed by the sourced plugin.
# shellcheck disable=SC2034,SC2329,SC2030,SC2317
testExpiredCAWithVerificationErrors() {
    create_temporary_test_file
    runVerificationCheck() (
        GREP_BIN=$(command -v grep)
        DEBUG=0
        VERBOSE=0
        ERROR=${TEMPFILE}
        IGNORE_INCOMPLETE_CHAIN=$1
        NOAUTH=$2
        prepend_critical_message() {
            echo "$1"
        }
        check_verification_errors
    )

    echo 'verify error:num=10:certificate has expired' >"${TEMPFILE}"
    assertEquals "expiry is checked separately" "" "$(runVerificationCheck)"

    echo 'verify error:num=20:unable to get local issuer certificate' >>"${TEMPFILE}"
    echo 'verify error:num=21:unable to verify the first certificate' >>"${TEMPFILE}"
    assertEquals "expired CA must not hide a missing issuer" \
        "Cannot verify certificate, cannot verify certificate chain (local issuer certificate)" "$(runVerificationCheck)"
    assertEquals "explicitly ignored missing issuer" "" "$(runVerificationCheck 1)"

    echo 'verify error:num=7:certificate signature failure' >>"${TEMPFILE}"
    assertEquals "independent verification failure" "Cannot verify certificate: certificate signature failure" "$(runVerificationCheck 1)"
    echo 'verify error:num=7:certificate signature failure' >"${TEMPFILE}"
    assertEquals "authentication disabled" "" "$(runVerificationCheck 1 1)"
}

testMQTTSPackets() {
    # CONNECT (12 bytes remaining, clean session, empty client ID), DISCONNECT.
    packets=$(write_mqtt_packets | od -An -v -tx1 | tr -d '[:space:]')
    assertEquals "MQTT 3.1.1 wire bytes" "100c00044d515454040200000000e000" "${packets}"
}

# shellcheck disable=SC2034,SC2329,SC2317
testTDSWithoutMemoryBIO() {
    if [ -z "${PYTHON3}" ] || ! "${PYTHON3}" -c 'import ssl; ssl.MemoryBIO; ssl.PROTOCOL_TLS_SERVER' 2>/dev/null; then
        echo "Python TLS server support unavailable, skipping TDS fallback test"
        return
    fi

    createSelfSignedCertificate 30 >/dev/null
    (
        DEBUG=0
        PYTHON_BIN=${PYTHON3}
        TEMPORARY_FILES=
        trap remove_temporary_test_files EXIT
        create_temporary_file() {
            create_temporary_test_file
        }
        exec_with_timeout() {
            "$4" ./tds_fallback.py "$5" "${CERTIFICATE}" "${KEY}" >"$2"
        }
        get_tds_certificate localhost 1433 && cmp -s "${CERTIFICATE}" "${FILE}"
    )
    assertEquals "TDS fallback must retrieve the server certificate" 0 "$?"
}

# shellcheck disable=SC2034,SC2329,SC2030,SC2317
testExpiryProbeOrder() (
    checkend() {
        probes="${probes:+${probes} }$2"
        [ "${remaining}" -gt "$2" ]
    }
    checkExpiryProbes() {
        remaining=$1
        probes=''
        ELEM_WARNING_DAYS=$2 ELEM_CRITICAL_DAYS=$3 ELEM_WARNING_SECONDS=$2 ELEM_CRITICAL_SECONDS=$3 classify_expiry certificate
        assertEquals "state at $1 seconds ($2/$3)" "$4" "${expiry_state}" || exit 1
        assertEquals "probes at $1 seconds ($2/$3)" "$5" "${probes}" || exit 1
    }
    checkExpiryProbes 21 20 15 ok 20
    checkExpiryProbes 20 20 15 warning '20 15'
    checkExpiryProbes 15 20 15 critical '20 15 0'
    checkExpiryProbes 0 20 15 expired '20 15 0'
    checkExpiryProbes 10 20 20 critical '20 0'
    checkExpiryProbes 10 20 0 warning '20 0'
    checkExpiryProbes 10 '' 15 critical '15 0'
    checkExpiryProbes 1 0 0 ok 0
    checkExpiryProbes -1 0 0 expired 0
)

# shellcheck disable=SC2034,SC2329,SC2030,SC2317
testCachedLeafText() (
    LEAF_TEXT=$(mktemp "${TMPDIR}/XXXXXX") || exit 1
    trap 'rm -f "${LEAF_TEXT}"' EXIT
    CERT=corti.li.pem
    GREP_BIN=$(command -v grep)
    cachedAttribute() {
        OPENSSL=false OPENSSL_COMMAND=x509 extract_cert_attribute "$@"
    }
    cat >"${LEAF_TEXT}" <<'EOF_TEXT'
        Version: 3 (0x2)
        Signature Algorithm: sha256WithRSAEncryption
            Public Key Algorithm: rsaEncryption
                Public-Key: (2048 bit)
            CA Issuers - URI:http://issuer.example/ca
            CT Precertificate SCTs:
            X509v3 Subject Alternative Name:
                DNS:one.example, DNS:two.example, IP Address:192.0.2.1
    Signature Algorithm: another
EOF_TEXT
    assertEquals 'version' '3 (0x2)' "$(cachedAttribute version "${CERT}")" || exit 1
    assertEquals 'key length' '2048 bit' "$(cachedAttribute key_length "${CERT}")" || exit 1
    assertEquals 'public key' 'rsaEncryption sha256WithRSAEncryption' "$(cachedAttribute pub_key_algo "${CERT}")" || exit 1
    assertEquals 'signature' 'sha256WithRSAEncryption (2048 bit)' "$(cachedAttribute sig_algo "${CERT}")" || exit 1
    assertEquals 'issuer URI' 'http://issuer.example/ca' "$(cachedAttribute issuer_uri_single "${CERT}")" || exit 1
    assertEquals 'SAN names and IP' 'one.example two.example 192.0.2.1' "$(cachedAttribute subjectAlternativeName "${CERT}")" || exit 1
    cachedAttribute sct "${CERT}"
    assertEquals 'leaf SCT' 0 "$?" || exit 1
    cachedAttribute sct other
    assertEquals 'never reuse the leaf for another certificate' 1 "$?" || exit 1
)

# shellcheck disable=SC2034,SC2329,SC2030,SC2317
testCheckendFailure() (
    # Match main's initialization. Older LibreSSL reports expiry by status alone.
    CLIENT_VERSION=$("${OPENSSL}" version) || exit 1
    CHECKEND_BUGGY_CHECKED=1
    unknown() { exit 3; }
    (checkend "$(cat corti.li.pem)" 0)
    assertEquals 'expired certificate' 1 $? || exit 1
    (checkend 'invalid input' 0)
    assertEquals 'malformed certificate is UNKNOWN' 3 $? || exit 1
)

# shellcheck disable=SC2034,SC2329,SC2030,SC2317
testOCSPRetry() (
    CERT_ELEMENT=leaf.pem
    el_number=1
    OCSP_IGNORE_ERRORS=''
    debuglog() { :; }
    prepend_critical_message() { verdict=$1; }
    verified='Response verify OK'
    good="${verified}
leaf.pem: good"
    verdict=''
    check_ocsp_retry 0 "${good}"
    assertEquals 'verified good retry' '' "${verdict}" || exit 1
    check_ocsp_retry 0 "${verified}
leaf.pem: unknown"
    assertContains 'show actual certificate status' "${verdict}" 'leaf.pem: unknown' || exit 1
    for response in "${verified}" "leaf.pem: good" "${good}
WARNING: Status times invalid."; do
        verdict=''
        check_ocsp_retry 0 "${response}"
        assertContains 'inconclusive retry' "${verdict}" 'OCSP error' || exit 1
    done
    verdict=''
    check_ocsp_retry 1 "${good}"
    assertContains 'failed command' "${verdict}" 'OCSP error' || exit 1
    OCSP_IGNORE_ERRORS=1
    verdict=''
    check_ocsp_retry 0 "${verified}
leaf.pem: revoked"
    assertContains 'revocation cannot be ignored' "${verdict}" 'is revoked' || exit 1
)

# shellcheck disable=SC2034,SC2329,SC2030,SC2317
testDirectOCSPFreshness() (
    hours_until() {
        now=200000
        DATE_SECONDS=$((now - age))
    }
    this_update='    This Update: Dec 25 15:05:18 2026 GMT'
    dated="${this_update}
    Next Update: Jan  1 15:05:17 2027 GMT"
    OCSP_MAX_AGE_SECONDS=''
    age=172800
    ocsp_status_fresh "${dated}"
    assertEquals "valid multi-day response" 0 "$?"
    ocsp_status_fresh "${this_update}"
    assertEquals "stale without nextUpdate" 1 "$?"
    age=86400
    ocsp_status_fresh "${this_update}"
    assertEquals "24-hour boundary" 0 "$?"
    OCSP_MAX_AGE_SECONDS=3600
    ocsp_status_fresh "${dated}"
    assertEquals "explicit limit" 1 "$?"
    age=3600
    ocsp_status_fresh "${dated}"
    assertEquals "explicit boundary" 0 "$?"
    age=86401
    OCSP_MAX_AGE_SECONDS=172800
    ocsp_status_fresh "${this_update}"
    assertEquals "fallback cannot be extended" 1 "$?"
    ocsp_status_fresh ''
    assertEquals "missing thisUpdate" 1 "$?"
)

# shellcheck disable=SC2034,SC2329,SC2030,SC2317
testStapledStatus() (
    create_temporary_test_file
    CERT=${TEMPFILE}
    create_temporary_test_file
    OCSP_RESPONSE_TMP=${TEMPFILE}
    trap 'rm -f "${CERT}" "${OCSP_RESPONSE_TMP}"' EXIT
    SERIAL=002A
    hours_until() {
        now=100
        case "$1" in
        *2025*) DATE_SECONDS=50 ;;
        *2028*) DATE_SECONDS=200 ;;
        *) DATE_SECONDS='' ;;
        esac
        HOURS_UNTIL=0
    }
    prepend_critical_message() { verdict=critical; }
    append_warning_message() { verdict=warning; }
    for scenario in good plural data plural_revoked revoked unknown expired future malformed missing mismatch warning critical; do
        this=2025
        next=2028
        serial=2A
        state=good
        want=critical
        verdict=ok
        OCSP_CRITICAL=''
        OCSP_WARNING=''
        case "${scenario}" in
        good | plural | data) want=ok ;;
        plural_revoked) state=revoked ;;
        revoked | unknown) state=${scenario} ;;
        expired) next=2025 ;;
        future) this=2028 ;;
        malformed) next=bad ;;
        missing) next='' ;;
        mismatch) serial=2B ;;
        warning)
            OCSP_WARNING=1
            OCSP_WARNING_SECONDS=110
            want=warning
            ;;
        critical)
            OCSP_CRITICAL=1
            OCSP_CRITICAL_SECONDS=110
            ;;
        *) exit 1 ;;
        esac
        {
            case "${scenario}" in
            plural*) echo 'OCSP responses: ' ;;
            data) echo 'OCSP Response Data:' ;;
            *) echo 'OCSP response:' ;;
            esac
            echo '    OCSP Response Status: successful (0x0)'
            echo "    Serial Number: ${serial}"
            echo "    Cert Status: ${state}"
            echo "    This Update: Jan  1 00:00:00 ${this} GMT"
            # The update is deliberately beyond the former 17-line limit.
            awk 'BEGIN {for(i=0;i<20;i++) print ""}'
            if [ -n "${next}" ]; then echo "    Next Update: Jan  1 00:00:00 ${next} GMT"; fi
            echo '---'
        } >"${CERT}"
        check_staple
        assertEquals "staple ${scenario}" "${want}" "${verdict}" || exit 1
    done
)

testExtendedChecks() {
    if command -v python3 >/dev/null && "${OPENSSL}" version | grep -Eq '^OpenSSL [34][.]'; then
        OPENSSL="${OPENSSL}" python3 ./extended_checks.py
        assertEquals 'offline certificate and revocation checks' 0 "$?"
    else
        echo 'Extended signed fixtures require Python 3 and OpenSSL 3 or 4'
    fi
}

testChainThresholds() {
    createTestChain rsa rsa rsa
    set -- -f "${CHAIN}" --rootcert-file "${ROOT}" --ignore-sct --ignore-ocsp --ignore-crl
    output=$("${SCRIPT}" "$@" --warning 25% --critical 10% --warning-chain 30 --critical-chain 15)
    assertEquals "mixed thresholds: ${output}" "${NAGIOS_OK}" "$?"
    assertContains "leaf percentages" "${output}" ';22.50000000;9.00000000;;'
    assertContains "chain days" "${output}" ';30;15;;'
    assertNotContains "metrics opt-in" "${output}" 'lifetime_chain_elem'

    output=$("${SCRIPT}" "$@" --warning-chain 100 --critical 10% --skip-element 2)
    assertEquals "root warning: ${output}" "${NAGIOS_WARNING}" "$?"
    assertContains "inherited critical" "${output}" ';100;9.00000000;;'
    assertContains "original index" "${output}" 'element 3 (test-root)'
    assertNotContains "skipped intermediate" "${output}" 'days_chain_elem2'

    output=$("${SCRIPT}" "$@" --last-element-only --critical-chain 100 --warning 101)
    assertEquals "inherited warning: ${output}" "${NAGIOS_CRITICAL}" "$?"
    assertContains "last element thresholds" "${output}" ';101;100;;'

    output=$("${SCRIPT}" "$@" --first-element-only --warning-chain 100 --critical-chain 100)
    assertEquals "no override for leaf: ${output}" "${NAGIOS_OK}" "$?"
    output=$("${SCRIPT}" "$@" --warning-chain 10% --critical-chain 15)
    assertEquals "inverted mixed chain thresholds: ${output}" "${NAGIOS_UNKNOWN}" "$?"
    assertContains "identify invalid element" "${output}" 'element 2'
    output=$("${SCRIPT}" "$@" --warning-chain 25% --critical-chain 10% --element 2)
    assertEquals "percentage chain: ${output}" "${NAGIOS_OK}" "$?"
    assertContains "chain percentages" "${output}" ';22.50000000;9.00000000;;'
}

testLifetimePercentage() {
    createTestChain rsa rsa rsa
    set -- -f "${CHAIN}" --rootcert-file "${ROOT}" --ignore-sct --ignore-ocsp --ignore-crl --lifetime-percentage --skip-element 2
    output=$("${SCRIPT}" "$@")
    assertEquals "percentage data: ${output}" "${NAGIOS_OK}" "$?"
    assertContains "leaf lifetime" "${output}" 'lifetime_chain_elem1=100.00%'
    assertContains "root lifetime" "${output}" 'lifetime_chain_elem3=100.00%'
    assertNotContains "skipped element" "${output}" 'lifetime_chain_elem2'
    output=$("${SCRIPT}" "$@" --no-perf)
    assertNotContains "performance disabled" "${output}" 'lifetime_chain_elem'
    output=$("${SCRIPT}" "$@" --prometheus --warning-chain 100)
    assertEquals "warning metrics: ${output}" "${NAGIOS_WARNING}" "$?"
    assertContains "metric type" "${output}" '# TYPE cert_lifetime_percent_chain_elem gauge'
    assertContains "root metric" "${output}" 'cert_lifetime_percent_chain_elem{cn="localhost", element="3"} 100.00'
    assertNotContains "skipped metric" "${output}" 'element="2"'
    assertEquals 'label escaping' 'a\"b\\c\nd' "$(prometheus_label 'a"b\c
d')"
}

testLastElementOnly() {
    createTestChain rsa rsa rsa
    # Reissue the leaf with a shorter lifetime than either CA.
    "${OPENSSL}" x509 -req -in "${CSR}" -CA "${INTERMEDIATE}" -CAkey "${INTERMEDIATE_KEY}" -set_serial 4 -days 25 -sha256 -extfile "${EXTENSIONS}" -extensions leaf -out "${LEAF}" 2>/dev/null
    cat "${LEAF}" "${INTERMEDIATE}" "${ROOT}" >"${CHAIN}"
    set -- --last-element-only --rootcert-file "${ROOT}" --ignore-sct --ignore-ocsp --ignore-crl
    output=$("${SCRIPT}" "$@" -f "${CHAIN}" --warning 40)
    assertEquals "ignore earlier expiring leaf" "${NAGIOS_OK}" "$?"
    assertContains "root performance data" "${output}" "|days_chain_elem3="
    assertNotContains "no leaf data" "${output}" "days_chain_elem1="
    assertNotContains "no intermediate data" "${output}" "days_chain_elem2="

    cat "${LEAF}" "${INTERMEDIATE}" >"${CHAIN}"
    output=$("${SCRIPT}" "$@" -f "${CHAIN}" --warning 100)
    assertEquals "intermediate warning" "${NAGIOS_WARNING}" "$?"
    assertContains "last delivered certificate" "${output}" "element 2 (test-intermediate)"
    assertContains "original element number" "${output}" "|days_chain_elem2="

    output=$("${SCRIPT}" "$@" -f "${ROOT}" --selfsigned --allow-empty-san --match test-root)
    assertEquals "single certificate" "${NAGIOS_OK}" "$?"
    assertContains "only element" "${output}" "|days_chain_elem1="

    output=$("${SCRIPT}" "$@" -f "${CHAIN}" --first-element-only)
    assertEquals "conflicting selectors" "${NAGIOS_UNKNOWN}" "$?"
}

testSkipElementDate() {
    CERT_SHORT=$(createSelfSignedCertificate 30)
    # Distinct subjects prevent unrelated self-signed certificates from being
    # treated as possible issuers of each other (e.g., by LibreSSL 4.4).
    CERT_LONG=$(createSelfSignedCertificate 100 localhost-long)
    create_temporary_test_file
    CHAIN=${TEMPFILE}
    cat "${CERT_SHORT}" "${CERT_LONG}" >"${CHAIN}"
    END_DATE=$(${OPENSSL} x509 -in "${CERT_LONG}" -noout -enddate | sed -e 's/^notAfter=//')

    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f "${CHAIN}" --skip-element 1 --selfsigned --allow-empty-san --ignore-sig-alg 2>&1 | grep -q "valid until ${END_DATE} ("
    EXIT_CODE=$?

    assertEquals "end date of the skipped element in the output" 0 "${EXIT_CODE}"

    # Skipping 10 must leave element 1 active. Skip the second by its padded index.
    result=$(${SCRIPT} -f "${CHAIN}" --skip-element 10 --skip-element 02 --selfsigned --allow-empty-san --ignore-sig-alg --warning 40 --critical 0.001)
    assertEquals "only the short certificate should warn: ${result}" 1 $?
    assertContains "${result}" 'days_chain_elem1='
    assertNotContains "${result}" 'days_chain_elem2='
}

testChainFail() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f ./incomplete_chain.pem --allow-empty-san --ignore-sct --ignore-exp --ignore-ocsp --ignore-crl
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_CRITICAL}" "${EXIT_CODE}"
}

testChainFailIgnored() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} -f ./incomplete_chain.pem --ignore-incomplete-chain --allow-empty-san --ignore-sct --ignore-exp --ignore-ocsp --ignore-crl
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
}

testJavaKeyStore1() {
    if [ -n "${KEYTOOL}" ]; then
        # shellcheck disable=SC2086
        ${SCRIPT} ${TEST_DEBUG} --file ./keystore.jks --password changeit --jks-alias google-com --ignore-incomplete-chain --ignore-exp --ignore-ocsp --ignore-crl
        EXIT_CODE=$?
        assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
    else
        echo "Java not installed: skipping key store tests"
    fi
}

testJavaKeyStore2() {
    if [ -n "${KEYTOOL}" ]; then
        # shellcheck disable=SC2086
        ${SCRIPT} ${TEST_DEBUG} --file ./cacerts.jks --password changeit --jks-alias "verisignuniversalrootca [jdk]" --allow-empty-san --ignore-maximum-validity --selfsigned
        EXIT_CODE=$?
        assertEquals "wrong exit code" "${NAGIOS_OK}" "${EXIT_CODE}"
    else
        echo "Java not installed: skipping key store tests"
    fi
}

testDirectoryAsAFile() {
    # shellcheck disable=SC2086
    ${SCRIPT} ${TEST_DEBUG} --file somedir
    EXIT_CODE=$?
    assertEquals "wrong exit code" "${NAGIOS_CRITICAL}" "${EXIT_CODE}"
}

testExpirationConversions() {
    assertEquals 'decimal 08' 691200 "$(days_to_seconds 08)"
    assertEquals 'decimal 010' 864000 "$(days_to_seconds 010)"
    assertEquals 'fractional seconds' 86 "$(days_to_seconds 0.001)"
    assertEquals 'zero' 0 "$(days_to_seconds 000)"
}

# The test sets its own plugin state inside an isolated subshell.
# shellcheck disable=SC2034,SC2329,SC2030,SC2031,SC2317
testSplitChainCache() (
    cache_dir=$(mktemp -d "${TMPDIR}/XXXXXX") || exit 1
    CERT="${cache_dir}/input" CHAIN_CACHE="${cache_dir}/index"
    FILE="${CERT}" TEMPORARY_FILES='' CHAIN_DIR=''
    trap 'remove_temporary_files; rm -f "${CERT}" "${CHAIN_CACHE}"; rmdir "${cache_dir}"' EXIT
    # Duplicate positions must refer to the original file, even with preamble text.
    echo preamble >"${CERT}"
    cat corti.li.pem corti.li.pem >>"${CERT}"
    cache_chain
    assertEquals 'chain length' 4 "${NUM_CERTIFICATES}" || exit 1
    assertEquals 'duplicate positions' "$(printf '1\n2\n3\n4')" "${DUPLICATE_POSITIONS}" || exit 1
    cmp "${CHAIN_DIR}/1.pem" "${CHAIN_DIR}/3.pem" || exit 1
    cmp "${CHAIN_DIR}/2.pem" "${CHAIN_DIR}/4.pem" || exit 1
    remove_temporary_files
    assertFalse 'split files cleaned up' "[ -d '${CHAIN_CACHE}.d' ]" || exit 1
    : >"${CHAIN_CACHE}"
    cp corti.li.pem "${CERT}"
    cache_chain
    assertEquals 'no stale duplicates' '' "${DUPLICATE_POSITIONS}" || exit 1
    remove_temporary_files
    echo '-----BEGIN CERTIFICATE-----' >>"${CERT}"
    (unknown() { exit 3; }; split_chain)
    assertEquals 'incomplete chain' 3 "$?" || exit 1
    CHAIN_DIR=${CHAIN_CACHE}.d
)

# The test sets its own plugin state inside an isolated subshell.
# shellcheck disable=SC2034,SC2329,SC2030,SC2031,SC2317
testCertificateClock() (
    clock_dir=$(mktemp -d "${TMPDIR}/XXXXXX") || exit 1
    trap 'rm -f "${clock_dir}/date" "${clock_dir}/calls"; rmdir "${clock_dir}"' EXIT
    export DATEBIN="${clock_dir}/date" DATETYPE=GNU LONG_BIT_TMP=64 SCALE=0 CERTIFICATE_NOW=''
    cat >"${DATEBIN}" <<'EOF_CLOCK'
#!/bin/sh
if [ "$1" = +%s ]; then
    echo tick >>"${0%/*}/calls"
    echo 10000
else
    echo "$2"
fi
EOF_CLOCK
    chmod +x "${DATEBIN}"
    BCBIN=false hours_until 15400 certificate
    assertEquals 'truncate positive hours' 1 "${HOURS_UNTIL}" || exit 1
    BCBIN=false hours_until 4600 certificate
    assertEquals 'truncate negative hours' -1 "${HOURS_UNTIL}" || exit 1
    assertEquals 'one clock read per chain' tick "$(cat "${clock_dir}/calls")" || exit 1
    hours_until 15400
    assertEquals 'fresh revocation clock' "$(printf 'tick\ntick')" "$(cat "${clock_dir}/calls")" || exit 1
    BCBIN=$(command -v bc) SCALE=2 hours_until 15400 certificate
    assertEquals 'fractional hours' 1.50 "${HOURS_UNTIL}" || exit 1
)

testExpiryMessageFields() (
    split_expiry_message 'position-1:yes:host:443: expired'
    assertEquals 'identity' position-1 "${IDENTITY_TMP}" || exit 1
    assertEquals 'replacement' yes "${REPLACE_CURRENT_MESSAGE}" || exit 1
    assertEquals 'preserve colons' 'host:443: expired' "${MESSAGE_TMP}" || exit 1
    split_expiry_message 'position-2::second'
    assertEquals 'empty field' '' "${REPLACE_CURRENT_MESSAGE}" || exit 1
)

testExactChainMatches() {
    list_contains '' 1
    assertEquals 'empty list' 1 $?
    list_contains 'a[1]' 'a[1]'
    assertEquals 'literal brackets' 0 $?
    list_contains 'example.org' '*.org'
    assertEquals 'wildcards are not patterns' 1 $?
    list_contains '10' 1
    assertEquals 'element 10 must not skip 1' 1 $?
    list_contains '10
2' 2
    assertEquals 'repeated skip' 0 $?
    list_contains 'a-b.example.org' 'a.b.example.org'
    assertEquals 'literal CN' 1 $?
    list_contains '*.example.org' '*.example.org'
    assertEquals 'literal wildcard' 0 $?
}

testExpirationArguments() (
    for args in '--days 30 --warning 31' '--warning 31 --days 30' '--skip-element 0' '--skip-element bad'; do
        # shellcheck disable=SC2086
        result=$(${SCRIPT} -H localhost ${args} 2>&1)
        assertEquals "${args}" 3 $? || exit 1
        case "${result}" in
        *'only once'* | *'positive integer'*) ;;
        *)
            fail "${result}"; exit 1
            ;;
        esac
    done
)

# Keep the clock deterministic while exercising the real threshold checks.
# Subshells isolate the clock and OpenSSL stubs from other tests.
# Variables and function stubs are consumed by the sourced plugin.
# shellcheck disable=SC2034,SC2329,SC2030,SC2317
testPercentageThresholds() (
    BCBIN=$(command -v bc)
    GREP_BIN=$(command -v grep)
    SCALE=0
    VERBOSE=0
    DEBUG=0

    extract_cert_attribute() {
        case "$1" in
        cn) echo 'test certificate' ;;
        enddate) echo "$((remaining_days * 86400 + ${extra_seconds:-0}))" ;;
        startdate) echo "$(((remaining_days - lifetime_days) * 86400))" ;;
        *) return 1 ;;
        esac
    }
    date_calls=0
    hours_until() {
        date_calls=$((date_calls + 1))
        now=0
        DATE_SECONDS=$1
        HOURS_UNTIL=$((DATE_SECONDS / 3600))
    }
    checkend() {
        [ "$((remaining_days * 86400))" -gt "$2" ]
    }
    unknown() {
        echo "$1"
        exit 3
    }

    # The first element expires earlier than the second.
    OPENSSL_COMMAND=x509
    NOT_VALID_LONGER_THAN=30
    WARNING_DAYS=0
    CRITICAL_DAYS=0
    WARNING_SECONDS=0
    CRITICAL_SECONDS=0
    lifetime_days=100
    remaining_days=15
    check_cert_end_date 'short' 1
    assertEquals 'short element' 0 $? || exit 1
    remaining_days=31
    check_cert_end_date 'long' 2
    assertEquals 'long element' 2 $? || exit 1
    NOT_VALID_LONGER_THAN=''

    # The second element must not replace the cached leaf end time.
    DATE=$((15 * 86400))
    START_DATE=$((-85 * 86400))
    LEAF_START_SECONDS=''
    date_calls=0
    compute_leaf_lifetime
    assertEquals 'only parse the missing start date' 1 "${date_calls}" || exit 1
    assertEquals 'leaf lifetime after checking the issuer' 8640000 "${leaf_lifetime}" || exit 1

    LEAF_END_SECONDS=''
    LEAF_START_SECONDS=''
    date_calls=0
    compute_leaf_lifetime
    assertEquals 'parse both dates if leaf expiration was skipped' 2 "${date_calls}" || exit 1
    assertEquals 'lifetime without expiration checks' 8640000 "${leaf_lifetime}" || exit 1

    LIFETIME_PERCENTAGE=1
    remaining_days=15
    LEAF_END_SECONDS=''
    LEAF_START_SECONDS=''
    check_cert_end_date 'short' 1
    date_calls=0
    compute_leaf_lifetime
    assertEquals 'percentage checks already parsed both dates' 0 "${date_calls}" || exit 1
    assertEquals 'cached lifetime' 8640000 "${leaf_lifetime}" || exit 1
    LIFETIME_PERCENTAGE=''

    # A CRL with less than one hour left is still valid at precision zero.
    OPENSSL_COMMAND=crl
    remaining_days=0
    extra_seconds=1800
    check_cert_end_date 'short CRL' 1
    assertEquals 'unexpired CRL' 0 $? || exit 1
    extra_seconds=0

    for OPENSSL_COMMAND in x509 crl; do
        # lifetime, remaining, warning, critical, expected status, resolved days
        # Consecutive elements exercise percentage preservation across a chain.
        for scenario in \
            '100 15 20% 10% 1 20 10' \
            '200 15 20% 10% 2 40 20' \
            '100 30 20% 10% 0 20 10' \
            '100 15 20 10% 1 20 10' \
            '100 15 20% 10 1 20 10' \
            '100 15 20.5% 10.5% 1 20.5 10.5' \
            '100 15 100% 0% 1 100 0' \
            '100 15 0% 0% 0 0 0' \
            '100 -1 0% 0% 2 0 0' \
            '100 15 20 10 1 20 10'; do
            # shellcheck disable=SC2086
            set -- ${scenario}
            lifetime_days=$1
            remaining_days=$2
            WARNING_DAYS=$3
            CRITICAL_DAYS=$4
            WARNING_SECONDS=$(days_to_seconds "${WARNING_DAYS}")
            CRITICAL_SECONDS=$(days_to_seconds "${CRITICAL_DAYS}")
            PERFORMANCE_DATA=''
            check_cert_end_date 'test certificate' 1
            status=$?
            assertEquals "${OPENSSL_COMMAND}: ${scenario}" "$5" "${status}" || exit 1
            compare "${ELEM_WARNING_DAYS}" '==' "$6"
            assertEquals "resolved warning: ${scenario}" 0 $? || exit 1
            compare "${ELEM_CRITICAL_DAYS}" '==' "$7"
            assertEquals "resolved critical: ${scenario}" 0 $? || exit 1
            echo "${PERFORMANCE_DATA}" | grep -q '%'
            assertEquals 'performance thresholds must be numeric days' 1 $? || exit 1
        done
    done

    # Discussion #595: a cross-sign with 396 of 2779 days remaining.
    OPENSSL_COMMAND=x509
    lifetime_days=2779
    remaining_days=396
    WARNING_DAYS=25%
    CRITICAL_DAYS=10%
    LIFETIME_PERCENTAGE=1
    PERFORMANCE_DATA=''
    check_cert_end_date 'cross-sign' 3
    assertEquals 'original chain policy' 1 $? || exit 1
    assertContains 'remaining lifetime' "${PERFORMANCE_DATA}" 'lifetime_chain_elem3=14.25%' || exit 1
    WARNING_CHAIN_DAYS=30
    WARNING_CHAIN_SECONDS=$(days_to_seconds 30)
    CRITICAL_CHAIN_DAYS=15
    CRITICAL_CHAIN_SECONDS=$(days_to_seconds 15)
    check_cert_end_date 'cross-sign' 3
    assertEquals 'chain-specific policy' 0 $? || exit 1
    remaining_days=10
    check_cert_end_date 'cross-sign' 3
    assertEquals 'chain still monitored' 2 $? || exit 1
    remaining_days=-1
    PERFORMANCE_DATA=''
    check_cert_end_date 'cross-sign' 3
    assertEquals 'expired cross-sign' 2 $? || exit 1
    assertContains 'expired lifetime' "${PERFORMANCE_DATA}" 'lifetime_chain_elem3=0.00%' || exit 1

    for scenario in '100 10% 20' '200 20 15%'; do
        # shellcheck disable=SC2086
        set -- ${scenario}
        lifetime_days=$1
        remaining_days=15
        WARNING_DAYS=$2
        CRITICAL_DAYS=$3
        WARNING_SECONDS=$(days_to_seconds "${WARNING_DAYS}")
        CRITICAL_SECONDS=$(days_to_seconds "${CRITICAL_DAYS}")
        (check_cert_end_date 'test certificate' 1)
        assertEquals "inverted mixed thresholds: ${scenario}" 3 $? || exit 1
    done
)

testPercentageThresholdsFromFile() {
    createSelfSignedCertificate 90 >/dev/null
    CERT=${CERTIFICATE}
    issued_by=$(date +%s)

    for thresholds in '0008.5 0007 0' '0020.0% 0010% 0' '20% 10% 0' '100% 10% 1' '100% 100% 2' '20 10% 0' '20% 10 0'; do
        # shellcheck disable=SC2086
        set -- ${thresholds}
        # Let the preceding cases cover the issue second on slower systems.
        if [ "$1" = '100%' ] && [ "$(date +%s)" = "${issued_by}" ]; then
            sleep 1
        fi
        # shellcheck disable=SC2086
        OUTPUT=$(${SCRIPT} ${TEST_DEBUG} -f "${CERT}" --warning "$1" --critical "$2" --selfsigned --allow-empty-san --ignore-sig-alg)
        EXIT_CODE=$?
        echo "${OUTPUT}"
        assertEquals "file thresholds: ${thresholds}" "$3" "${EXIT_CODE}"
        if [ "$1:$2" = '20%:10%' ] || [ "$1:$2" = '0020.0%:0010%' ]; then
            echo "${OUTPUT}" | grep -q ';18[.]00000000;9[.]00000000;;'
            assertEquals 'percentage thresholds use the full 90-day lifetime' 0 $?
        fi
    done
}

testPercentageThresholdsFromCRL() {
    createSelfSignedCertificate 90 >/dev/null
    create_temporary_test_file
    CRL_DATABASE=${TEMPFILE}
    create_temporary_test_file
    CRL_CONFIG=${TEMPFILE}
    create_temporary_test_file
    CRL_FILE=${TEMPFILE}
    cat >"${CRL_CONFIG}" <<EOF
[ ca ]
default_ca = test
[ test ]
database = ${CRL_DATABASE}
certificate = ${CERTIFICATE}
private_key = ${KEY}
default_md = sha256
default_crl_days = 90
EOF
    "${OPENSSL}" ca -gencrl -config "${CRL_CONFIG}" -out "${CRL_FILE}" 2>/dev/null
    assertEquals 'generate test CRL' 0 $?
    issued_by=$(date +%s)
    for thresholds in '0008.5 0007 0' '0020.0% 0010% 0' '20% 10% 0' '100% 100% 2'; do
        # shellcheck disable=SC2086
        set -- ${thresholds}
        # Let the preceding cases cover the issue second on slower systems.
        if [ "$1" = '100%' ] && [ "$(date +%s)" = "${issued_by}" ]; then
            sleep 1
        fi
        ${SCRIPT} -f "${CRL_FILE}" --warning "$1" --critical "$2" --ignore-maximum-validity
        assertEquals "CRL thresholds: ${thresholds}" "$3" $?
    done
}

testPercentageThresholdsInvalidInput() (
    for threshold in '00101%' '1.2.3' '100.1%' '101%' '-1%' '10%%' '%' 'ten%'; do
        for option in --warning --critical --warning-chain --critical-chain; do
            ${SCRIPT} -H localhost "${option}" "${threshold}"
            assertEquals "invalid threshold: ${option} ${threshold}" 3 $? || exit 1
        done
    done
)

# the script will exit without executing main
export SOURCE_ONLY='test'

# source the script.
# Do not follow
# shellcheck disable=SC1090
. "${SCRIPT}"

unset SOURCE_ONLY

# run shUnit: it will execute all the tests in this file
# (e.g., functions beginning with 'test'
#
# We clone to output to pass it to grep as shunit does always return 0
# We parse the output to check if a test failed
#

# Do not follow
# shellcheck disable=SC1090
. "${SHUNIT2}"
