#!/bin/bash
# Exercises the mount check of bin/sync/sync-from-external with a fake user, mountpoint and rsync.
set -uo pipefail
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

world=$(make_temp_dir)
mkdir -p "${world}/bin" "${world}/home"
printf '#!/bin/bash\necho nobody-here\n' > "${world}/bin/whoami"
printf '#!/bin/bash\ntouch "%s/rsync-ran"\n' "${world}" > "${world}/bin/rsync"
chmod +x "${world}/bin/"*

fake_mountpoint() {
    # shellcheck disable=SC2016 # expands when the fake runs
    printf '#!/bin/bash\necho "${@: -1}" > "%s/checked"\nexit %s\n' "${world}" "${1}" > "${world}/bin/mountpoint"
    chmod +x "${world}/bin/mountpoint"
}

pull() {
    env HOME="${world}/home" PATH="${world}/bin:${PATH}" "${REPO}/bin/sync/sync-from-external" "$@" > "${world}/output" 2>&1
}

echo "sync-from-external"
fake_mountpoint 1
refute "fails when the drive is not mounted" pull -f Documents
check "checks the drive, not a folder inside it" [ "$(cat "${world}/checked")" = "/run/media/nobody-here/storage" ]
refute "leaves home alone without the drive" [ -e "${world}/home/Documents" ]
fake_mountpoint 0
pull -f Documents
check "gets past the check when the drive is mounted" [ -e "${world}/home/Documents" ]
refute "copies nothing when the drive lacks the folder" [ -e "${world}/rsync-ran" ]
