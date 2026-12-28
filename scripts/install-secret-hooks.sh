#!/bin/sh
# Install reviewed copies so switching branches never executes new hook code.
set -eu
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
export PATH

if [ "$#" -gt 1 ]; then
    echo 'Usage: install-secret-hooks.sh [target-clone]' >&2
    exit 1
fi
source_dir=$(CDPATH='' cd -- "$(dirname "$0")/.." && pwd -P)
root=$(git -C "${1:-.}" rev-parse --show-toplevel)
cd "$root"
common=$(git rev-parse --path-format=absolute --git-common-dir)
hooks=$(git rev-parse --path-format=absolute --git-path hooks)
if [ "$hooks" != "$common/hooks" ] || [ -L "$hooks" ]; then
    echo 'Custom hooks path detected. Preserve it and integrate the checks manually.' >&2
    exit 1
fi
if ! command -v gitleaks >/dev/null; then
    echo 'Install Gitleaks first. See docs/secret-scanning.md.' >&2
    exit 1
fi
mkdir -p "$hooks"
# Check everything before replacing anything, including disabled hooks.
for file in weavehub-rules.toml weavehub-scan pre-commit pre-push; do
    dest="$hooks/$file"
    if [ -L "$dest" ] || { [ -e "$dest" ] && [ ! -f "$dest" ]; } || { [ -e "$dest" ] && ! head -n 2 "$dest" | grep -Fxq '# WeaveHub managed secret hook'; }; then
        echo "Refusing to overwrite existing $file. See docs/secret-scanning.md." >&2
        exit 1
    fi
done
tmp=$(mktemp -d "$hooks/.install.XXXXXXXX")
trap 'rm -r "$tmp"' EXIT
echo '# WeaveHub managed secret hook' > "$tmp/weavehub-rules.toml"
cat "$source_dir/.githooks/weavehub-gitleaks.toml" >> "$tmp/weavehub-rules.toml"
for file in weavehub-scan pre-commit pre-push; do
    install -m 755 "$source_dir/.githooks/$file" "$tmp/$file"
done
# Validate the installed rules against an empty input without printing raw errors.
if ! gitleaks stdin --config "$tmp/weavehub-rules.toml" --ignore-gitleaks-allow --redact=100 </dev/null >/dev/null 2>&1; then
    echo 'Cannot load the secret rules. Check Gitleaks and .githooks/weavehub-gitleaks.toml.' >&2
    exit 1
fi
for file in weavehub-rules.toml weavehub-scan pre-commit pre-push; do
    mv -f "$tmp/$file" "$hooks/$file"
done
echo 'Installed WeaveHub pre-commit and pre-push checks for this repository.'
