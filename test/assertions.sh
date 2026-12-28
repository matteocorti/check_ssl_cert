#!/bin/sh
# Some distributions ship shUnit2 without literal substring assertions.
# Source this during setup so native implementations take precedence.
assertSubstringMatch() {
    expected_match=$1
    shift
    case "$#" in
    2) set -- "Substring '$2' in '$1'" "$1" "$2" ;;
    3) ;;
    *)
        fail "Expected two or three arguments"; return 1
        ;;
    esac
    case "$2" in
    *"$3"*) actual_match=present ;;
    *) actual_match=absent ;;
    esac
    assertEquals "$1" "${expected_match}" "${actual_match}"
}

if ! command -v assertContains >/dev/null 2>&1; then
    assertContains() { assertSubstringMatch present "$@"; }
fi
if ! command -v assertNotContains >/dev/null 2>&1; then
    assertNotContains() { assertSubstringMatch absent "$@"; }
fi
