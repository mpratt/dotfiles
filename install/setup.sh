#!/bin/bash
##################################################################
#  Installs every entry of install/manifest into $HOME.
#  Anything already in the way is backed up to ~/dotfiles_backup.
##################################################################
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_DIR="${HOME}/dotfiles_backup/$(date +%Y-%m-%d_%H_%M)"

backup() {
    local target="${1}"
    if [ -L "${target}" ]; then
        return
    fi

    echo "Backing up ${target}"
    mkdir -p "${BACKUP_DIR}"
    cp -Rf "${target}" "${BACKUP_DIR}/$(basename "${target}" | tr '.' '_')"
}

link() {
    local source="${1}"
    local target="${2}"
    if [ "$(readlink "${target}")" = "${source}" ]; then
        return
    fi

    if [ -e "${target}" ] || [ -L "${target}" ]; then
        backup "${target}"
        rm -rf "${target}"
    fi

    echo "Linking ${target}"
    ln -s "${source}" "${target}"
}

copy() {
    local source="${1}"
    local target="${2}"
    if [ -e "${target}" ]; then
        if cmp -s "${source}" "${target}"; then
            return
        fi
        backup "${target}"
    fi

    echo "Copying ${target}"
    cp "${source}" "${target}"
}

# An Include only applies to the Host block it sits in, so it has to come first.
include_ssh_config() {
    local config="${HOME}/.ssh/config"
    local include="Include ~/.ssh/config.d/*"
    if [ -e "${config}" ] && grep -qxF "${include}" "${config}"; then
        return
    fi

    echo "Adding ${include} to ${config}"
    local previous=""
    if [ -e "${config}" ]; then
        previous=$(cat "${config}")
    fi
    printf '%s\n\n%s\n' "${include}" "${previous}" > "${config}"
}

enable_ssh_agent() {
    if ! systemctl --user enable --now ssh-agent.socket; then
        echo "Could not enable ssh-agent.socket, run: systemctl --user enable --now ssh-agent.socket" >&2
    fi
}

while read -r mode source target; do
    source="${DOTFILES}/${source}"
    target="${HOME}/${target}"
    if [ ! -e "${source}" ]; then
        echo "Missing ${source}" >&2
        exit 1
    fi

    mkdir -p "$(dirname "${target}")"
    case "${mode}" in
        link) link "${source}" "${target}" ;;
        copy) copy "${source}" "${target}" ;;
        *)
            echo "Unknown mode '${mode}' for ${source}" >&2
            exit 1
            ;;
    esac
done < <(grep -v -E '^\s*(#|$)' "${DOTFILES}/install/manifest")

include_ssh_config
enable_ssh_agent

if command -v fc-cache > /dev/null; then
    echo "Running font cache..."
    fc-cache -f "${HOME}/.fonts"
fi
