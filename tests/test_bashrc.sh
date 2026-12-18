#!/bin/bash
# Sources bash/bashrc twice in a clean environment and inspects the resulting shell.
set -uo pipefail
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

home=$(make_temp_dir)
stubs=$(make_temp_dir)
mkdir -p "${home}/.bin/git" "${home}/.bin/__pycache__" "${home}/.bin/.claude" \
    "${home}/Android/Sdk/platform-tools" \
    "${home}/.local/share/gem/ruby/3.0.0/bin" "${home}/.local/share/gem/ruby/3.4.0/bin"
printf '#!/bin/sh\necho "$@" >> "%s/xhost.log"\n' "${stubs}" > "${stubs}/xhost"
chmod +x "${stubs}/xhost"

# shellcheck disable=SC2016 # Expanded by the inner shell.
state=$(env -i HOME="${home}" PATH="${stubs}:/usr/bin:/bin" TERM=tmux-256color DISPLAY=:0 CLAUDECODE=1 \
    bash --norc --noprofile -c '
        source "$1" > /dev/null 2>&1
        source "$1" > /dev/null 2>&1
        echo "TERM=${TERM}"
        alias cat > /dev/null 2>&1 && echo "CAT_ALIASED"
        tr ":" "\n" <<< "${PATH}"
    ' _ "${REPO}/bash/bashrc")

echo "PATH"
check "adds ~/.bin subfolders" grep -qx "${home}/.bin/git" <<< "${state}"
refute "skips __pycache__" grep -q "__pycache__" <<< "${state}"
refute "skips hidden folders" grep -q "/\.claude" <<< "${state}"
check "has no duplicates after sourcing twice" [ -z "$(grep '^/' <<< "${state}" | sort | uniq -d)" ]
check "takes Android tools from ANDROID_HOME" grep -qx "${home}/Android/Sdk/platform-tools" <<< "${state}"
check "adds the newest Ruby gem folder" grep -qx "${home}/.local/share/gem/ruby/3.4.0/bin" <<< "${state}"
refute "skips older Ruby gem folders" grep -q "ruby/3.0.0" <<< "${state}"

echo "environment"
check "keeps the TERM it was given" grep -qx "TERM=tmux-256color" <<< "${state}"
refute "does not alias cat (cat -v mangles UTF-8)" grep -qx "CAT_ALIASED" <<< "${state}"
check "only lets local root use the display" [ "$(sort -u "${stubs}/xhost.log")" = "+SI:localuser:root" ]

finish
