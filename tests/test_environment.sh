#!/bin/bash
# Runs install/environment.sh with every installer stubbed out and checks what it would install.
set -uo pipefail
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

stubs=$(make_temp_dir)
log="${stubs}/installs.log"
for command in yay uv npm yarn gem; do
    printf '#!/bin/sh\necho "%s $*" >> "%s"\n' "${command}" "${log}" > "${stubs}/${command}"
done
printf '#!/bin/sh\nexec "$@"\n' > "${stubs}/sudo"
printf '#!/bin/sh\necho "echo \\"script $*\\" >> %s"\n' "${log}" > "${stubs}/curl"
chmod +x "${stubs}"/*

run_environment() {
    rm -f "${log}"
    printf '%s\n' "${1}" | PATH="${stubs}:${PATH}" "${REPO}/install/environment.sh" > /dev/null 2>&1
}

entries() {
    grep -v -E '^\s*(#|$)' "${REPO}/env/${1}"
}

installed_packages() {
    sed -n 's/^yay -S --noconfirm --needed //p' "${log}" 2> /dev/null
}

expected_tools() {
    while read -r manager name url; do
        case "${manager}" in
            installer) echo "script -fsSL ${url}" ;;
            uv) echo "uv tool install ${name}" ;;
            npm) echo "npm install -g ${name}" ;;
            yarn) echo "yarn global add ${name}" ;;
            gem) echo "gem install --user-install ${name}" ;;
            *) echo "unknown manager ${manager}" ;;
        esac
    done < <(entries tools.list) | sort
}

installed_tools() {
    grep -v '^yay ' "${log}" 2> /dev/null | sort
}

echo "environment"
check "installs the essential list when asked" run_environment 1
check "installs exactly the essential packages" [ "$(installed_packages)" = "$(entries arch_packages.essential.list)" ]
check "installs every tool in env/tools.list" [ "$(installed_tools)" = "$(expected_tools)" ]
check "has tools to install" [ -n "$(installed_tools)" ]
check "installs the essential list by default" run_environment ""
check "defaults to the essential packages" [ "$(installed_packages)" = "$(entries arch_packages.essential.list)" ]
check "installs the full list when asked" run_environment 2
check "installs exactly the full packages" [ "$(installed_packages)" = "$(entries arch_packages.list)" ]
refute "rejects an unknown choice" run_environment 7
check "installs nothing after an unknown choice" [ ! -s "${log}" ]

finish
