#!/bin/bash
# Runs install/setup.sh and install/uninstall.sh against throwaway home directories.
set -uo pipefail
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

stubs=$(make_temp_dir)
export SYSTEMCTL_LOG="${stubs}/systemctl.log"
# shellcheck disable=SC2016
printf '#!/bin/bash\necho "$*" >> "${SYSTEMCTL_LOG}"\nexit "${SYSTEMCTL_EXIT:-0}"\n' > "${stubs}/systemctl"
chmod +x "${stubs}/systemctl"
export PATH="${stubs}:${PATH}"

run_setup() {
    HOME="${1}" "${REPO}/install/setup.sh" > /dev/null 2>&1
}

run_uninstall() {
    HOME="${1}" "${REPO}/install/uninstall.sh" > /dev/null 2>&1
}

manifest_entries() {
    grep -v -E '^\s*(#|$)' "${REPO}/install/manifest"
}

echo "setup on an empty home"
home=$(make_temp_dir)
check "setup succeeds" run_setup "${home}"
while read -r mode source target; do
    refute "git does not ignore ${source}" git -C "${REPO}" check-ignore -q "${source}"
    case "${mode}" in
        link) check "links ~/${target}" [ "$(readlink "${home}/${target}")" = "${REPO}/${source}" ] ;;
        copy) check "copies ~/${target}" cmp -s "${REPO}/${source}" "${home}/${target}" ;;
        *) check "manifest mode '${mode}' for ${source} is link or copy" false ;;
    esac
done < <(manifest_entries)
check "links ~/.bin" [ "$(readlink "${home}/.bin")" = "${REPO}/bin" ]
check "links Dolphin menus where Plasma 6 reads them" [ -L "${home}/.local/share/kio/servicemenus/media-info.desktop" ]
check "a second setup succeeds" run_setup "${home}"
refute "a second setup backs nothing up" [ -e "${home}/dotfiles_backup" ]

echo "setup over existing files"
home=$(make_temp_dir)
echo "previous bashrc" > "${home}/.bashrc"
run_setup "${home}"
check "backs up the previous ~/.bashrc" grep -rqx "previous bashrc" "${home}/dotfiles_backup"

echo "ssh config"
home=$(make_temp_dir)
mkdir -p "${home}/.ssh"
printf 'Host example\n    User someone\n' > "${home}/.ssh/config"
run_setup "${home}"
run_setup "${home}"
check "puts the Include before any Host block" [ "$(head -n 1 "${home}/.ssh/config")" = "Include ~/.ssh/config.d/*" ]
check "adds the Include only once" [ "$(grep -c '^Include ~/.ssh/config.d/\*$' "${home}/.ssh/config")" -eq 1 ]
check "keeps the existing hosts" grep -qx "Host example" "${home}/.ssh/config"
run_uninstall "${home}"
refute "uninstall removes the Include" grep -q "config.d" "${home}/.ssh/config"

echo "ssh agent"
home=$(make_temp_dir)
: > "${SYSTEMCTL_LOG}"
run_setup "${home}"
# shellcheck disable=SC2016
check "points the login session at the agent socket" grep -qxF 'SSH_AUTH_SOCK=${XDG_RUNTIME_DIR}/ssh-agent.socket' "${home}/.config/environment.d/ssh-agent.conf"
check "enables the agent socket" grep -qxF -- "--user enable --now ssh-agent.socket" "${SYSTEMCTL_LOG}"
run_uninstall "${home}"
check "uninstall disables the agent socket" grep -qxF -- "--user disable ssh-agent.socket" "${SYSTEMCTL_LOG}"
home=$(make_temp_dir)
export SYSTEMCTL_EXIT=1
check "setup succeeds without a user session" run_setup "${home}"
check "uninstall succeeds without a user session" run_uninstall "${home}"
unset SYSTEMCTL_EXIT

echo "uninstall"
home=$(make_temp_dir)
run_setup "${home}"
rm "${home}/.gitmessage"
ln -s /dev/null "${home}/.gitmessage"
check "uninstall succeeds" run_uninstall "${home}"
check "removes every link into the repo" [ -z "$(find "${home}" -type l -lname "${REPO}/*")" ]
check "leaves links it did not make" [ -L "${home}/.gitmessage" ]

finish
