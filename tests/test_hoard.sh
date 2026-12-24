#!/bin/bash
# Exercises bin/sync/hoard against throwaway folders. mountpoint is faked: a folder counts as mounted when it holds .mounted.
set -uo pipefail
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

host=$(uname -n)
user=$(id -un)

new_world() {
    world=$(make_temp_dir)
    home="${world}/home"
    data="${world}/data"
    local_root="${world}/backup/${host}/${user}"
    external_root="${world}/external/${host}/${user}"
    mkdir -p "${home}" "${data}/Documents" "${data}/Projects/acme/site" "${world}/bin" "${local_root}" "${world}/external"
    touch "${world}/backup/.mounted" "${world}/external/.mounted"
    echo one > "${data}/Documents/one"
    echo code > "${data}/Projects/acme/site/index"
    ln -s "${data}/Documents" "${home}/Documents"
    mkdir -p "${home}/.config/hoard"
    cp -R "${REPO}/hoard/groups" "${home}/.config/hoard/groups"
    ln -s "${data}/Projects" "${home}/Projects"
    # shellcheck disable=SC2016 # expands when the fake runs
    printf '#!/bin/bash\n[ -e "${@: -1}/.mounted" ]\n' > "${world}/bin/mountpoint"
    chmod +x "${world}/bin/mountpoint"
}

fake_command() {
    printf '#!/bin/bash\n%s\n' "${2}" > "${world}/bin/${1}"
    chmod +x "${world}/bin/${1}"
}

hoard() {
    env HOME="${home}" XDG_STATE_HOME="${world}/state" PATH="${world}/bin:${PATH}" \
        HOARD_LOCAL_MOUNT="${world}/backup" HOARD_EXTERNAL_MOUNT="${world}/external" HOARD_ETC="${world}/etc" \
        HOARD_MAX_DELETIONS=3 "${REPO}/bin/sync/hoard" "$@" < /dev/null > "${world}/output" 2>&1
}

archives() {
    find "${local_root}/Archive" -type f -name "${1}" 2> /dev/null
}

echo "hoard sync"
new_world
check "succeeds" hoard sync Documents
check "copies the files behind a symlinked folder" [ "$(cat "${local_root}/Documents/one")" = "one" ]
refute "copies only the chosen folders" [ -e "${local_root}/Projects" ]
rm "${data}/Documents/one"
echo two > "${data}/Documents/two"
hoard sync Documents
refute "mirrors deletions" [ -e "${local_root}/Documents/one" ]
refute "rejects unknown names" hoard sync Nonsense
refute "rejects unknown commands" hoard explode

echo "hoard sync without the drive"
new_world
rm "${world}/backup/.mounted"
refute "fails" hoard sync Documents
refute "writes nothing" [ -e "${local_root}/Documents" ]

echo "hoard safety stops"
new_world
hoard sync Documents
rm "${data}/Documents/one"
refute "stops when the source became empty" hoard sync Documents
check "keeps the copy of an emptied source" [ -e "${local_root}/Documents/one" ]
rm "${home}/Documents"
refute "stops when the source is missing" hoard sync Documents
check "keeps the copy of a missing source" [ -e "${local_root}/Documents/one" ]

new_world
touch "${data}/Documents/"{a,b,c,d,e}
hoard sync Documents
rm "${data}/Documents/"{a,b,c,d,e}
refute "stops on many deletions" hoard sync Documents
check "keeps the files" [ -e "${local_root}/Documents/a" ]
check "deletes them with --yes" hoard sync --yes Documents
refute "applied the deletions" [ -e "${local_root}/Documents/a" ]

new_world
mkdir -p "${data}/Documents/node_modules/"{a,b,c,d,e}
hoard sync Documents
rm -r "${data}/Documents/node_modules"
check "ignores node_modules when counting deletions" hoard sync Documents

new_world
mkdir -p "${external_root}/Documents"
echo precious > "${external_root}/Documents/only-here"
hoard sync Documents
refute "stops before the first deletion on a drive hoard never wrote to" hoard external Documents
check "keeps the file that only the drive had" [ -e "${external_root}/Documents/only-here" ]

new_world
fake_command df 'printf "Avail\n1\n"'
refute "stops when the target lacks space" hoard sync Documents
refute "copies nothing without space" [ -e "${local_root}/Documents/one" ]

echo "hoard external"
new_world
refute "refuses folders that have no local copy yet" hoard external Documents
hoard sync Documents
echo newer > "${data}/Documents/newer"
check "succeeds" hoard external Documents
check "copies from the backup partition" [ -e "${external_root}/Documents/one" ]
refute "does not read the live folder" [ -e "${external_root}/Documents/newer" ]
mkdir -p "${local_root}/Archive/projects" "${external_root}/Archive"
echo new > "${local_root}/Archive/projects/new.zip"
echo old > "${external_root}/Archive/old.zip"
refute "asks before deleting archives" hoard external Archive
check "keeps archives without confirmation" [ -e "${external_root}/Archive/old.zip" ]
check "mirrors the Archive" hoard external --yes Archive
check "adds new archives" [ -e "${external_root}/Archive/projects/new.zip" ]
refute "deletes archives that are gone" [ -e "${external_root}/Archive/old.zip" ]
echo another > "${local_root}/Archive/another.zip"
hoard external Archive
rm "${local_root}/Archive/another.zip"
refute "asks before deleting even one archive" hoard external Archive
check "keeps that archive" [ -e "${external_root}/Archive/another.zip" ]
hoard external --yes
mkdir -p "${external_root}/Gone" "${external_root}/Home/oldgroup" "${external_root}/Secrets"
echo stale > "${external_root}/Gone/file"
echo stale > "${external_root}/Home/oldgroup/file"
echo bundle > "${external_root}/Secrets/bundle.gpg"
check "leaves other folders alone when given names" hoard external --yes Documents
check "kept them" [ -e "${external_root}/Gone/file" ]
refute "asks before deleting folders the partition does not have" hoard external
check "keeps them without confirmation" [ -e "${external_root}/Gone/file" ]
check "mirrors everything" hoard external --yes
refute "deletes folders the partition does not have" [ -e "${external_root}/Gone" ]
refute "deletes groups the partition does not have" [ -e "${external_root}/Home/oldgroup" ]
check "keeps the encrypted secrets" [ -e "${external_root}/Secrets/bundle.gpg" ]
check "keeps the log" [ -e "${external_root}/hoard.log" ]
check "keeps the stamps" [ -e "${external_root}/.hoard/Documents" ]
rm "${world}/external/.mounted"
refute "fails when unplugged" hoard external Documents

echo "hoard status"
new_world
row() {
    hoard status
    grep "^Documents" "${world}/output"
}
check "reports a missing copy" grep -q "never.*never" <<< "$(row)"
hoard sync Documents
check "knows the partition is newer" grep -q "backup partition$" <<< "$(row)"
hoard external Documents
check "knows both match" grep -q "same$" <<< "$(row)"
echo 1 > "${local_root}/.hoard/Documents"
check "knows the external is newer" grep -q "external drive$" <<< "$(row)"
echo 9999999999 > "${local_root}/.hoard/Documents"
rm "${world}/external/.mounted"
mv "${external_root}" "${world}/unplugged"
check "remembers the external while unplugged" grep -q "backup partition$" <<< "$(row)"
refute "does not call an unplugged drive empty" grep -q "never" <<< "$(row)"
mv "${world}/unplugged" "${external_root}"
touch "${world}/external/.mounted"
mkdir -p "${local_root}/Archive"
echo a > "${local_root}/Archive/a.zip"
hoard external Archive
hoard status
check "matches the Archive after a sync" grep -q "^Archive.*same$" "${world}/output"
sleep 1.1
echo b > "${local_root}/Archive/b.zip"
hoard status
check "notices archives added by hand" grep -q "^Archive.*backup partition$" "${world}/output"

echo "hoard add"
new_world
mkdir -p "${home}/stuff"
echo thing > "${home}/stuff/file"
check "archives a folder" hoard add "${home}/stuff"
check "files other folders by year" [ -n "$(find "${local_root}/Archive/other/$(date +%Y)" -name 'stuff-*.tar.gz')" ]
check "keeps the original" [ -e "${home}/stuff/file" ]
check "stores the contents" [ "$(tar xzOf "$(archives 'stuff-*.tar.gz')" stuff/file)" = "thing" ]
hoard add "${home}/stuff"
check "never overwrites an earlier archive" [ "$(archives 'stuff-*.tar.gz' | wc -l)" -eq 2 ]
hoard add "${home}/Documents"
check "follows a symlinked folder" [ "$(tar xzOf "$(archives 'Documents-*.tar.gz')" Documents/one)" = "one" ]
hoard add "${home}/Projects/acme/site"
check "files projects under their client and year" [ -n "$(find "${local_root}/Archive/projects/acme/$(date +%Y)" -name 'site-*.tar.gz')" ]
refute "fails on a missing path" hoard add "${world}/nothing"

echo "hoard retire"
new_world
refute "does not remove without confirmation" hoard retire acme/site
check "leaves the project" [ -e "${data}/Projects/acme/site/index" ]
check "retires with --yes" hoard retire --yes acme/site
refute "removes the project" [ -e "${data}/Projects/acme/site" ]
check "leaves the client folder" [ -d "${data}/Projects/acme" ]
check "has the project in the archive" [ "$(tar xzOf "$(archives 'site-*.tar.gz' | head -1)" site/index)" = "code" ]
refute "refuses a whole client" hoard retire --yes acme
refute "refuses paths outside Projects" hoard retire --yes "${home}/Documents"
check "leaves refused folders alone" [ -e "${data}/Documents/one" ]
mkdir -p "${data}/Projects/acme/broken"
fake_command tar 'exit 2'
refute "fails when the archive cannot be made" hoard retire --yes acme/broken
check "keeps the project after a failed archive" [ -d "${data}/Projects/acme/broken" ]
check "leaves no partial archive" [ -z "$(archives '*partial*')" ]

echo "hoard retire with the fuzzy finder"
new_world
mkdir -p "${data}/Projects/acme/my shop/src" "${data}/Projects/acme/.hidden" "${data}/Projects/acme/_credentials" "${data}/Projects/other/app"
fake_command fzf "cat > '${world}/offered'; exit 130"
check "accepts a cancelled choice" hoard retire --yes
check "offers only the projects inside each client" [ "$(sort "${world}/offered")" = "$(printf '%s\n' 'acme/my shop' acme/site other/app)" ]
check "removes nothing when cancelled" [ -e "${data}/Projects/acme/site/index" ]
check "archives nothing when cancelled" [ -z "$(archives '*')" ]
mkdir -p "${data}/Projects/acme/stores/"{one,two}/.git "${data}/Projects/acme/stores/plain" "${data}/Projects/acme/wrapper/only/.git"
fake_command fzf "cat > '${world}/offered'; exit 130"
hoard retire
check "offers the projects inside a group" [ "$(grep -c '^acme/stores/\(one\|two\|plain\)$' "${world}/offered")" -eq 3 ]
refute "does not offer the group itself" grep -qx "acme/stores" "${world}/offered"
check "offers a project that holds a single repository" grep -qx "acme/wrapper" "${world}/offered"
fake_command fzf 'grep "stores/plain"'
hoard retire --yes
check "files a grouped project under its client" [ -n "$(find "${local_root}/Archive/projects/acme" -name 'plain-*.tar.gz')" ]
check "leaves the rest of the group" [ -d "${data}/Projects/acme/stores/one" ]
fake_command fzf 'cat > /dev/null; exit 2'
refute "fails when the finder fails" hoard retire --yes
fake_command fzf 'grep "my shop"'
refute "asks before removing the chosen project" hoard retire
check "keeps the chosen project without confirmation" [ -d "${data}/Projects/acme/my shop" ]
check "retires the chosen project" hoard retire --yes
refute "removes the chosen project" [ -e "${data}/Projects/acme/my shop" ]
check "leaves the other projects" [ -e "${data}/Projects/acme/site/index" ]
fake_command fzf "touch '${world}/finder-used'; exit 2"
check "accepts a full path" hoard retire --yes "${home}/Projects/acme/site"
refute "removes the project given by path" [ -e "${data}/Projects/acme/site" ]
refute "skips the finder when given a path" [ -e "${world}/finder-used" ]
refute "refuses more than one project" hoard retire --yes acme/site other/app

echo "hoard add detection"
new_world
year=$(date +%Y)
today=$(date +%Y-%m-%d)
stored() {
    [ -e "${local_root}/Archive/${1}" ]
}
mkdir -p "${home}/.config/app" "${home}/stuff"
echo setting > "${home}/.config/app/rc"
echo dump > "${home}/stuff/dump-shop_db-202401051530.sql"
gzip -k "${home}/stuff/dump-shop_db-202401051530.sql"
echo zipped > "${home}/stuff/2022-03-04_site.zip"
echo dump > "${data}/Projects/acme/plain.sql"
hoard add "${home}/stuff/dump-shop_db-202401051530.sql"
check "files dumps under databases with their own date" stored "databases/2024/shop_db-2024-01-05_1530.sql.tar.gz"
hoard add "${home}/stuff/dump-shop_db-202401051530.sql.gz"
check "keeps compressed files as they are" cmp -s "${home}/stuff/dump-shop_db-202401051530.sql.gz" "${local_root}/Archive/databases/2024/shop_db-2024-01-05_1530.sql.gz"
hoard add "${home}/stuff/2022-03-04_site.zip"
check "moves a leading date to the end" stored "other/2022/site-2022-03-04.zip"
hoard add "${data}/Projects/acme/plain.sql"
check "recognises a dump inside a project" stored "databases/${year}/plain-${today}.sql.tar.gz"
hoard add "${home}/.config/app"
check "files hidden home folders under system" stored "system/${host}-${user}/${year}/${today}/app.tar.gz"
hoard add --as projects/beta "${home}/stuff"
check "accepts a chosen place" stored "projects/beta/${year}/stuff-${today}.tar.gz"
refute "rejects an unknown place" hoard add --as nonsense "${home}/stuff"
refute "rejects a place outside the archive" hoard add --as projects/../../x "${home}/stuff"
refute "refuses to archive the archive" hoard add "${local_root}/Archive/other"

echo "hoard config"
new_world
mkdir -p "${home}/.claude/cache" "${home}/.claude/plans" "${home}/.config/google-chrome" "${home}/.config/rclone" "${home}/.ssh" "${home}/.aws"
echo token > "${home}/.claude/.credentials.json"
echo junk > "${home}/.claude/cache/junk"
echo plan > "${home}/.claude/plans/plan"
echo theme > "${home}/.config/kdeglobals"
echo big > "${home}/.config/google-chrome/big"
echo token > "${home}/.config/rclone/rclone.conf"
echo key > "${home}/.ssh/id"
echo key > "${home}/.aws/credentials"
hoard sync
refute "is not part of a normal sync" [ -e "${local_root}/Home" ]
check "copies the chosen groups" hoard config claude ssh
check "includes Claude data" [ -e "${local_root}/Home/claude/_claude/plans/plan" ]
refute "leaves out Claude credentials" [ -e "${local_root}/Home/claude/_claude/.credentials.json" ]
refute "leaves out caches" [ -e "${local_root}/Home/claude/_claude/cache" ]
refute "skips groups that were not chosen" [ -e "${local_root}/Secrets/aws" ]
check "stores secrets privately" [ "$(stat -c %a "${local_root}/Secrets")" = "700" ]
hoard config config
check "copies .config" [ -e "${local_root}/Home/config/_config/kdeglobals" ]
refute "leaves out browsers" [ -e "${local_root}/Home/config/_config/google-chrome" ]
refute "keeps secrets out of the config group" [ -e "${local_root}/Home/config/_config/rclone" ]
hoard config all
check "copies every group with all" [ -e "${local_root}/Secrets/aws/_aws/credentials" ]
refute "rejects unknown groups" hoard config nonsense
rm "${home}/.claude/plans/plan"
hoard config claude
refute "mirrors deletions inside a group" [ -e "${local_root}/Home/claude/_claude/plans/plan" ]

echo "hoard secrets"
check "copies everything that has a local copy" hoard external
check "copies plain groups to the external" [ -e "${external_root}/Home/config/_config/kdeglobals" ]
refute "never copies plain secrets to the external" [ -e "${external_root}/Secrets" ]
refute "refuses secret groups by name" hoard external ssh
fake_command gpg 'cat > /dev/null; exit 2'
refute "fails when encryption fails" hoard secrets
check "leaves nothing behind after a failure" [ -z "$(find "${external_root}/Secrets" -type f 2> /dev/null)" ]
rm "${world}/bin/gpg"
real_gpg=$(type -P gpg)
fake_command gpg "exec ${real_gpg} --batch --pinentry-mode loopback --passphrase test \"\$@\""
mkdir -m 700 "${home}/.gnupg"
check "encrypts to the external" hoard secrets
bundle=$(find "${external_root}/Secrets" -name '*.tar.gpg')
decrypted=$(GNUPGHOME="${home}/.gnupg" "${real_gpg}" --batch --pinentry-mode loopback --passphrase test -d "${bundle}" 2> /dev/null | tar xO Secrets/ssh/_ssh/id)
check "can be decrypted" [ "${decrypted}" = "key" ]
GNUPGHOME="${home}/.gnupg" gpgconf --kill gpg-agent

echo "hoard group files"
new_world
groups="${home}/.config/hoard/groups"
mkdir -p "${home}/.app/cache" "${home}/.config/vault" "${home}/my notes" "${home}/.dotfiles"
echo setting > "${home}/.app/rc"
echo junk > "${home}/.app/cache/junk"
echo key > "${home}/.config/vault/key"
echo note > "${home}/my notes/note"
echo script > "${home}/.dotfiles/script"
hoard config config
check "copies a folder no group calls secret" [ -e "${local_root}/Home/config/_config/vault/key" ]
printf '# my app\n\n.app/\n!.app/cache\nmy notes\n.missing\n' > "${groups}/app"
printf 'secrets\n.config/vault\n' > "${groups}/vault"
check "copies a new group" hoard config app
check "includes its paths" [ -e "${local_root}/Home/app/_app/rc" ]
check "includes paths with spaces" [ -e "${local_root}/Home/app/my notes/note" ]
refute "leaves out what it excludes" [ -e "${local_root}/Home/app/_app/cache" ]
check "mentions paths that do not exist" grep -q "\.missing" "${world}/output"
hoard status
check "shows new groups in status" grep -q "^app " "${world}/output"
hoard config config vault dotfiles
check "stores new secret groups under Secrets" [ -e "${local_root}/Secrets/vault/_config/vault/key" ]
refute "removes from plain groups what became secret" [ -e "${local_root}/Home/config/_config/vault" ]
check "copies the dotfiles" [ -e "${local_root}/Home/dotfiles/_dotfiles/script" ]
check "sends new plain groups to the external" hoard external app
refute "refuses to send new secret groups in plain" hoard external vault
rm "${groups}/app"
check "ignores a removed group" hoard config vault
check "keeps the copy of a removed group" [ -e "${local_root}/Home/app/_app/rc" ]
ln -s "${home}/.dotfiles" "${home}/.linked"
echo .linked > "${groups}/linked"
hoard config linked
check "copies what a linked path points to" [ -f "${local_root}/Home/linked/_linked/script" ]
for bad in /etc ../outside .config/../../outside '.app*' _app '!.app' ''; do
    printf '%s\n' "${bad}" > "${groups}/bad"
    refute "rejects a group with '${bad}'" hoard config bad
done
refute "reports a broken group with all" hoard config all
check "still copies the other groups" grep -q "config vault ok" "${world}/state/hoard/hoard.log"
check "still syncs folders" hoard sync Documents
rm "${groups}/bad"
echo .app > "${groups}/Documents"
hoard config all
refute "does not take over the name of a folder" [ -e "${local_root}/Home/Documents" ]

echo "hoard status after the external is wiped"
new_world
hoard sync Documents
hoard external Documents
rm "${world}/external/.mounted"
hoard status
check "remembers the copy while unplugged" grep -qE "^Documents .* same$" "${world}/output"
rm -r "${world}/external/${host}"
touch "${world}/external/.mounted"
hoard status
check "forgets copies that are gone" grep -qE "^Documents .* never +backup partition$" "${world}/output"
rm "${world}/external/.mounted"
hoard status
check "still knows they are gone once unplugged" grep -qE "^Documents .* never +backup partition$" "${world}/output"

echo "hoard links"
new_world
groups="${home}/.config/hoard/groups"
site="${data}/Projects/acme/site"
app="${local_root}/Home/app/_app"
copy="${local_root}/Projects/acme/site"
mkdir -p "${home}/.app/sub" "${home}/.ssh" "${home}/.dotfiles/theme" "${site}/deep"
echo real > "${home}/.dotfiles/rc"
echo real > "${home}/.dotfiles/theme/colors"
echo key > "${home}/.ssh/id"
ln -s id "${home}/.ssh/default"
ln -s "${home}/.dotfiles/rc" "${home}/.app/rc"
ln -s ../.dotfiles/rc "${home}/.app/relative"
ln -s "${home}/.dotfiles/theme" "${home}/.app/theme"
ln -s "${world}/nowhere" "${home}/.app/broken[1]"
ln -s "${world}/nowhere" "${home}/.dotfiles/theme/broken"
ln -s .. "${home}/.app/sub/loop"
ln -s "${home}/.app" "${home}/.dotfiles/theme/back"
ln -s "${home}/.ssh/id" "${home}/.app/key"
ln -s "${home}" "${home}/.app/everything"
echo .app > "${groups}/app"
check "copies a group with every kind of link" hoard config app ssh
check "says which links it left out" grep -q "/\.app/key" "${world}/output"
check "stores the real file" [ "$(cat "${app}/rc")" = "real" ]
check "stores the real file of a relative link" [ "$(cat "${app}/relative")" = "real" ]
check "stores the real folder" [ -f "${app}/theme/colors" ]
check "leaves no links in the copy" [ -z "$(find "${app}" -type l)" ]
refute "does not follow loops" [ -e "${app}/sub/loop" ]
refute "does not follow loops through another folder" [ -e "${app}/theme/back" ]
refute "does not follow links to secrets" [ -e "${app}/key" ]
refute "does not follow links to a folder that holds secrets" [ -e "${app}/everything" ]
check "stores real files inside a secret group" [ ! -L "${local_root}/Secrets/ssh/_ssh/default" ]
hoard config app
check "copies nothing again when nothing changed" [ "$(grep -c "config app ok (.*), copied 0 files (0), deleted 0" "${world}/state/hoard/hoard.log")" -eq 1 ]
rm "${home}/.dotfiles/rc"
hoard config app
check "keeps the last real file when its link breaks" [ "$(cat "${app}/rc")" = "real" ]
echo outside > "${world}/outside"
ln -s "${world}/outside" "${site}/linked"
ln -s ../index "${site}/deep/inside"
ln -s missing "${site}/pending"
ln -s "${world}/nowhere" "${site}/broken"
ln -s "${home}/.ssh/id" "${site}/key"
check "syncs a folder with every kind of link" hoard sync Projects
check "stores real files from outside the folder" [ ! -L "${copy}/linked" ]
check "stores their contents" [ "$(cat "${copy}/linked")" = "outside" ]
check "keeps links whose file is in the same folder" [ "$(readlink "${copy}/deep/inside")" = "../index" ]
check "keeps unfinished links inside the folder" [ -L "${copy}/pending" ]
refute "skips broken links to other places" [ -L "${copy}/broken" ]
refute "keeps secrets out of folders" [ -L "${copy}/key" ]
refute "keeps the contents of secrets out of folders" [ -e "${copy}/key" ]
rm "${site}/index"
check "still mirrors deletions next to broken links" hoard sync Projects
refute "applied the deletion" [ -e "${copy}/index" ]

echo "hoard visible names"
new_world
mkdir -p "${home}/.claude/.nested" "${home}/.local/share/kwalletd"
for item in a b c d e; do echo "${item}" > "${home}/.claude/${item}"; done
echo hidden > "${home}/.claude/.nested/file"
echo token > "${home}/.claude.json"
echo history > "${home}/.bash_history"
echo wallet > "${home}/.local/share/kwalletd/wallet"
hoard config claude shell wallet tokens
hoard external claude
check "leaves no hidden names at the top of a group" [ -z "$(find "${local_root}/Home" "${local_root}/Secrets" "${external_root}/Home" -mindepth 2 -maxdepth 2 -name '.*')" ]
check "shows hidden files" [ "$(cat "${local_root}/Home/shell/_bash_history" "${local_root}/Secrets/tokens/_claude.json")" = "$(printf 'history\ntoken')" ]
check "shows nested groups" [ -e "${local_root}/Secrets/wallet/_local/share/kwalletd/wallet" ]
check "keeps the names inside as they are" [ -e "${local_root}/Home/claude/_claude/.nested/file" ]
inode=$(stat -c %i "${local_root}/Home/claude/_claude/a")
hoard config claude
check "copies nothing again when nothing changed" grep -q "config claude ok (.*), copied 0 files (0), deleted 0" "${world}/state/hoard/hoard.log"
for root in "${local_root}" "${external_root}"; do mv "${root}/Home/claude/_claude" "${root}/Home/claude/.claude"; done
check "accepts copies with the old hidden names" hoard external claude
check "renames them on the partition without copying" [ "$(stat -c %i "${local_root}/Home/claude/_claude/a")" = "${inode}" ]
check "renames them on the external" [ -e "${external_root}/Home/claude/_claude/a" ]
refute "leaves no hidden copy behind" [ -e "${external_root}/Home/claude/.claude" ]
rm "${home}/.claude/"{a,b,c,d,e}
refute "still stops on many deletions" hoard config claude
check "shows the names after stopping" [ -e "${local_root}/Home/claude/_claude/a" ]

echo "hoard duplicates"
new_world
store="${local_root}/Archive"
mkdir -p "${store}/a" "${store}/b" "${world}/src/music/deep"
echo song > "${world}/src/music/deep/song"
echo other > "${world}/src/music/other"
tar czf "${store}/a/whole-2021-01-01.tar.gz" -C "${world}/src" music
tar czf "${store}/b/part-2021-01-01.tar.gz" -C "${world}/src/music" deep
python3 -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], "w"); z.write(sys.argv[2], "song")' "${store}/b/zipped-2020-01-01.zip" "${world}/src/music/deep/song"
echo changed > "${world}/src/music/other"
tar czf "${store}/a/changed-2022-01-01.tar.gz" -C "${world}/src" music
echo broken > "${store}/b/broken.tar.gz"
before=$(find "${store}" -type f | sort | xargs sha256sum)
check "succeeds" hoard duplicates
removable=$(sed -n '/^Fully contained/,/^$/p' "${world}/output")
check "finds an archive contained in a larger one" grep -q "b/part-2021-01-01.tar.gz" <<< "${removable}"
check "compares zip with tar" grep -q "b/zipped-2020-01-01.zip" <<< "${removable}"
refute "keeps archives with unique files" grep -qE "^ .*a/(whole|changed)[^ ]*$" <<< "$(grep -v 'kept in' <<< "${removable}")"
refute "never calls a broken archive removable" grep -q "broken" <<< "${removable}"
check "mentions what it could not read" grep -q "b/broken.tar.gz" "${world}/output"
check "deletes nothing" [ "${before}" = "$(find "${store}" -type f | sort | xargs sha256sum)" ]
cp "${store}/a/whole-2021-01-01.tar.gz" "${store}/a/whole-2021-01-02.tar.gz"
hoard duplicates
check "lists only one of two identical archives" [ "$(sed -n '/^Fully contained/,/^$/p' "${world}/output" | grep -v 'kept in' | grep -c 'a/whole')" -eq 1 ]

new_world
store="${local_root}/Archive/system/pc"
mkdir -p "${world}/src/config"
head -c 100000 /dev/urandom > "${world}/src/config/large"
for day in 2020-01-01 2021-01-01 2022-01-01; do
    mkdir -p "${store}/${day%%-*}/${day}"
    echo "${day}" > "${world}/src/config/small"
    tar czf "${store}/${day%%-*}/${day}/config.tar.gz" -C "${world}/src" config
done
hoard duplicates
mostly=$(sed -n '/^At least/,/^$/p' "${world}/output")
check "lists both older snapshots" [ "$(grep -v 'kept in' <<< "${mostly}" | grep -cE '2020-01-01|2021-01-01')" -eq 2 ]
check "compares them with the newest one, which stays" [ "$(grep -c 'kept in.*2022-01-01' <<< "${mostly}")" -eq 2 ]

echo "hoard etc"
new_world
mkdir -p "${world}/etc"
echo setting > "${world}/etc/readable"
echo secret > "${world}/etc/shadow"
chmod 000 "${world}/etc/shadow"
check "archives /etc despite private files" hoard etc
check "files it under the host and year" [ -n "$(find "${local_root}/Archive/system/${host}-${user}/$(date +%Y)/$(date +%Y-%m-%d)" -name 'etc*.tar.gz' 2> /dev/null)" ]

echo "hoard menu"
new_world
fake_command dialog 'case "$*" in *--checklist*) echo Documents ;; *--menu*) [ -e "'"${world}"'/asked" ] && exit 1; touch "'"${world}"'/asked"; echo sync ;; esac'
hoard
check "backs up the ticked folders" [ -e "${local_root}/Documents/one" ]
refute "skips the unticked folders" [ -e "${local_root}/Projects" ]

echo "hoard locking and log"
new_world
mkdir -p "${world}/state/hoard"
exec 8> "${world}/state/hoard/lock"
flock -n 8
refute "refuses to run twice at once" hoard sync Documents
exec 8>&-
hoard sync Documents
check "logs successes" grep -q "sync Documents ok" "${world}/state/hoard/hoard.log"
rm "${data}/Documents/one"
hoard sync Documents
check "logs failures" grep -q "sync Documents FAILED" "${world}/state/hoard/hoard.log"

echo "hoard log details"
new_world
log_file="${world}/state/hoard/hoard.log"
mkdir -p "${data}/Documents/node_modules" "${home}/.ssh"
touch "${data}/Documents/node_modules/dependency"
echo gone > "${data}/Documents/gone é"
echo key > "${home}/.ssh/private-name"
echo key > "${home}/.ssh/config"
hoard sync Documents
check "logs how much was copied" grep -q "sync Documents ok (.*), copied 3 files (.*), deleted 0" "${log_file}"
check "copies the log to the partition" cmp -s "${log_file}" "${local_root}/hoard.log"
refute "does not create folders on a drive it never wrote to" [ -e "${external_root}" ]
rm -r "${data}/Documents/gone é" "${data}/Documents/node_modules"
hoard sync Documents
check "logs the names of deleted files" grep -qF "deleted ${local_root}/Documents/gone é" "${log_file}"
refute "leaves dependency folders out of the names" grep -q "deleted .*node_modules" "${log_file}"
check "counts every deletion" grep -q "sync Documents ok (.*), deleted 3" "${log_file}"
hoard status
refute "leaves deleted names out of status" grep -q "deleted ${local_root}" "${world}/output"
hoard external Documents
check "copies the log to the external" cmp -s "${log_file}" "${external_root}/hoard.log"
hoard config ssh
rm "${home}/.ssh/private-name"
hoard config ssh
check "counts deleted secrets" grep -q "config ssh ok (.*), deleted 1" "${log_file}"
refute "keeps the names of secrets out of the log" grep -q "private-name" "${log_file}"
if [ "$(id -u)" -ne 0 ]; then
    echo locked > "${data}/Documents/locked"
    chmod 000 "${data}/Documents/locked"
    rm "${data}/Documents/one"
    refute "fails on an unreadable file" hoard sync Documents
    check "logs why rsync failed" grep -q "rsync: .*locked.*Permission denied" "${log_file}"
    check "logs only deletions that happened" [ "$([ -e "${local_root}/Documents/one" ] && echo kept || echo gone)" = "$(grep -q "deleted ${local_root}/Documents/one$" "${log_file}" && echo gone || echo kept)" ]
fi
rm "${log_file}"
hoard sync Nonsense
check "recovers a lost log from the partition" grep -q "config ssh ok" "${log_file}"
check "keeps the recovered history on the partition" grep -q "config ssh ok" "${local_root}/hoard.log"

finish
