# Sourced by every test script. Each script ends with `finish`, which fails the run if any check failed.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT=$(mktemp -d)
trap 'rm -rf "${TEST_ROOT}"' EXIT
failures=0

check() {
    local description="${1}"
    shift
    if "$@"; then
        echo "  ok    ${description}"
    else
        echo "  FAIL  ${description}"
        failures=$((failures + 1))
    fi
}

refute() {
    local description="${1}"
    shift
    if "$@"; then
        echo "  FAIL  ${description}"
        failures=$((failures + 1))
    else
        echo "  ok    ${description}"
    fi
}

make_temp_dir() {
    mktemp -d "${TEST_ROOT}/XXXXXX"
}

finish() {
    [ "${failures}" -eq 0 ]
}
