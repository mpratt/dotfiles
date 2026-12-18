#!/bin/bash
# Exercises the git aliases in git/gitconfig and the scripts in bin/git against throwaway repositories.
set -uo pipefail
# shellcheck source=tests/assert.sh
source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

git_plain() {
    GIT_CONFIG_GLOBAL=/dev/null git -C "${repo}" -c user.name=Test -c user.email=test@example.com "$@" > /dev/null 2>&1
}

git_with_dotfiles() {
    GIT_CONFIG_GLOBAL="${REPO}/git/gitconfig" git -C "${repo}" "$@" > /dev/null 2>&1
}

branch_exists() {
    git -C "${repo}" rev-parse --verify --quiet "refs/heads/${1}" > /dev/null
}

echo "git delete-merged-branches"
repo=$(make_temp_dir)
git_plain init -b master
git_plain commit --allow-empty -m first
git_plain branch merged
git_plain switch -c unmerged
git_plain commit --allow-empty -m unmerged
git_plain switch -c work master
git_plain commit --allow-empty -m work
git_with_dotfiles delete-merged-branches
refute "deletes branches merged into master" branch_exists merged
check "keeps unmerged branches" branch_exists unmerged
check "keeps master" branch_exists master
check "stays on the current branch" [ "$(git -C "${repo}" branch --show-current)" = "work" ]

repo=$(make_temp_dir)
git_plain init -b main
git_plain commit --allow-empty -m first
git_plain branch merged
git_plain update-ref refs/remotes/origin/main HEAD
git_plain symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git_with_dotfiles delete-merged-branches
refute "uses the remote's default branch" branch_exists merged
check "keeps the default branch" branch_exists main

echo "git-run-command-on-revisions"
repo=$(make_temp_dir)
log="$(make_temp_dir)/revisions"
git_plain init -b master
for message in first second third; do
    git_plain commit --allow-empty -m "${message}"
done
expected=$(git -C "${repo}" rev-list --reverse master~2..master)
run_on_revisions() {
    (cd "${repo}" && "${REPO}/bin/git/git-run-command-on-revisions" "$@") > /dev/null 2>&1
}
run_on_revisions master~2 master "git rev-parse HEAD >> ${log}"
check "runs the command on each revision" [ "$(cat "${log}" 2> /dev/null)" = "${expected}" ]
refute "fails without arguments" run_on_revisions

finish
