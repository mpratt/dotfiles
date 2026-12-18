#!/bin/bash
##################################################################
#  Installs yay, the Arch packages from env/ (the essential list
#  or the full snapshot) and the tools listed in env/tools.list.
##################################################################
set -uo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "$(whoami)" == "root" ]]; then
    echo "Running as root is not recommended"
    exit 0
fi

choose_package_list() {
    local answer
    {
        echo "Which packages do you want to install?"
        echo "  1) essential: what I actually use (env/arch_packages.essential.list)"
        echo "  2) full: everything I had explicitly installed (env/arch_packages.list)"
    } >&2
    read -r -p "Choice [1]: " answer
    case "${answer:-1}" in
        1 | essential) echo "${DOTFILES}/env/arch_packages.essential.list" ;;
        2 | full) echo "${DOTFILES}/env/arch_packages.list" ;;
        *)
            echo "Unknown choice: ${answer}" >&2
            return 1
            ;;
    esac
}

entries() {
    grep -v -E '^\s*(#|$)' "${1}"
}

install_tool() {
    local manager="${1}" name="${2}" url="${3}"
    case "${manager}" in
        installer) curl -fsSL "${url}" | bash ;;
        uv) uv tool install "${name}" ;;
        npm) sudo npm install -g "${name}" ;;
        yarn) yarn global add "${name}" ;;
        gem) gem install --user-install "${name}" ;;
        *) echo "Unknown tool manager '${manager}' for ${name}" >&2 ;;
    esac
}

package_list=$(choose_package_list) || exit 1

if ! command -v yay > /dev/null; then
    git clone https://aur.archlinux.org/yay.git ~/yay-tmp
    (cd ~/yay-tmp && makepkg -si)
fi

yay -Syu
yay -S archlinux-keyring

# The lists are read from fd 3 so installers that read stdin can't swallow them.
while read -r -u 3 package; do
    echo "Installing: ${package}"
    yay -S --noconfirm --needed "${package}"
    echo ""
done 3< <(entries "${package_list}")

while read -r -u 3 manager name url; do
    echo "Installing ${manager} tool: ${name}"
    install_tool "${manager}" "${name}" "${url:-}"
    echo ""
done 3< <(entries "${DOTFILES}/env/tools.list")
