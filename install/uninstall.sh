#!/bin/bash
##################################################################
#  Removes the links install/setup.sh made from install/manifest.
#  Copied files and links pointing elsewhere are left in place.
##################################################################
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

while read -r mode source target; do
    if [ "${mode}" = "link" ] && [ "$(readlink "${HOME}/${target}")" = "${DOTFILES}/${source}" ]; then
        echo "Removing ${HOME}/${target}"
        rm "${HOME}/${target}"
    fi
done < <(grep -v -E '^\s*(#|$)' "${DOTFILES}/install/manifest")

if [ -e "${HOME}/.ssh/config" ]; then
    echo "Removing the config.d Include from ${HOME}/.ssh/config"
    sed -i '\#^Include ~/\.ssh/config\.d/\*$#d' "${HOME}/.ssh/config"
fi

if ! systemctl --user disable ssh-agent.socket; then
    echo "Could not disable ssh-agent.socket" >&2
fi
