#!/bin/sh
# Run from a checkout. No network, actual credentials, or writes to its Git dir.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd -P)
for var in $(git rev-parse --local-env-vars); do unset "$var"; done
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
# Avoid inheriting hook paths, Git templates or signing requirements.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TEMPLATE_DIR=
export GIT_AUTHOR_NAME=QA GIT_COMMITTER_NAME=QA
export GIT_AUTHOR_EMAIL=qa@localhost GIT_COMMITTER_EMAIL=qa@localhost

blocked() {
    if "$@" >"$tmp/output" 2>&1 || ! grep -Fq "$expected" "$tmp/output" ||
        grep -Fq "$marker" "$tmp/output"; then
        echo "Expected a redacted rejection from $1 $2" >&2
        exit 1
    fi
}

marker=$(openssl rand -hex 10)
expected='Refusing to overwrite'
git init -q -b main "$tmp/local tree"
git init -q --bare -b main "$tmp/upstream"
cd "$tmp/local tree"
installer="$root/scripts/install-secret-hooks.sh"
mkdir -p .git/hooks
git config core.hooksPath "$tmp/local tree/.git/hooks"
echo preserve > .git/hooks/pre-push
blocked "$installer" "$PWD"
test ! -f .git/hooks/pre-commit
grep -Fxq preserve .git/hooks/pre-push
mv .git/hooks/pre-push "$tmp/backup"
"$installer" "$PWD"
"$installer"
git remote add origin "$tmp/upstream"
echo clean > report
git add report
printf 'Password: %s\n' "$marker" > report
git commit -qm 'Only the clean index should be scanned'
git push -q origin main
git switch -qc feature
git add report
echo clean > report
expected='Possible credential'
blocked git commit -qm 'staged only'
git commit --no-verify -qm 'simulate a skipped hook'
git add report
git commit -qm 'remove finding from the final snapshot'
blocked git push -q origin feature
blocked git push -q origin feature:main
git switch -q main
git branch clean
blocked git push -q origin clean feature
git push -q origin clean
git push -q origin --delete clean

# Simulate known legacy content present on origin/main. A new destination
# should still get a scan of the full history, even with a clean tip.
git update-ref refs/remotes/origin/main feature
git init -q --bare -b main "$tmp/other"
blocked git push -q "$tmp/other" feature
git remote set-url origin https://qa@github.com/Example/Project/
printf 'refs/heads/feature %s refs/heads/feature %040d\n' "$(git rev-parse feature)" 0 |
    .git/hooks/pre-push git@github.com:example/project.git

# Simulate a default branch other than main, including a nested name.
git update-ref refs/remotes/origin/main main
git update-ref refs/remotes/origin/feat/initial feature
git remote set-head origin feat/initial
printf 'refs/heads/feature %s refs/heads/feature %040d\n' "$(git rev-parse feature)" 0 |
    .git/hooks/pre-push origin git@github.com:example/project.git
printf 'refs/heads/feature %s refs/heads/feature %040d\n' "$(git rev-parse feature)" 0 |
    blocked .git/hooks/pre-push origin git@github.com:other/project.git
git remote set-url --push origin "$tmp/other"
blocked git push -q origin feature

printf 'token = "%s" # gitleaks:allow\n' "$(openssl rand -hex 32)" > report
git add report
blocked git commit -qm 'inline ignore should not suppress a token'
touch .gitleaksignore
expected='Remove .gitleaksignore'
blocked git commit -qm 'ignore file'
mv .gitleaksignore "$tmp/ignore"
mkdir "$tmp/bin"
printf '#!/bin/sh\necho "%s" >&2\nexit 0\n' "$marker" > "$tmp/bin/gitleaks"
chmod +x "$tmp/bin/gitleaks"
expected='Gitleaks failed'
PATH="$tmp/bin:$PATH" blocked git commit -qm 'zero status with scanner errors'
echo 'Secret hook checks passed.'
