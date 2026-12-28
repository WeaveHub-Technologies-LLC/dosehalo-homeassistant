# Secret scanning

Install the free [Gitleaks CLI](https://github.com/gitleaks/gitleaks) (tested with 8.30.1)
and Git 2.31 or newer. On macOS, run `brew install gitleaks`. From a trusted
checkout of the default branch, run the following once per clone and after hook or rule changes.

```sh
./scripts/install-secret-hooks.sh
./scripts/test-secret-hooks.sh
python3 scripts/test-reviewer-rule.py
```

The shared scanner uses `.githooks/weavehub-gitleaks.toml` independently of any
repository-specific Gitleaks checks.

The installer copies the hooks and policy into the shared Git directory for all
linked worktrees. Changing branches does not change those copies. Existing
custom hooks and external hook directories are preserved. If installation stops,
have the owner of the existing hooks integrate both checks. Pass Git's original
arguments to the hooks and give each pre-push check its own copy of stdin.
GUI clients need to run Git hooks and have Gitleaks on PATH. The hooks also
check the standard Homebrew bin directories.

- **Pre-commit** scans staged additions, including the store reviewer password
  format. Unstaged edits do not hide a staged credential.
- **Pre-push** checks outgoing commits, even if a later commit deletes the
  secret. New branches use the destination’s tracked default branch as a baseline,
  falling back to tracked main when the default is unknown. Without a matching
  tracking ref the full reachable history is scanned. Fetch first to refresh
  tracking refs. Use `git remote set-head origin --auto` if the default changed.
- **Secret scan** runs the CLI in GitHub Actions for branch pushes and pull
  requests targeting the default branch. The `weavehub-gitleaks` job reports failures after upload.
  It cannot prevent a push made from a client that skips local hooks.

## If blocked

Review staged changes or outgoing commits privately. The hooks and CI suppress
raw findings to keep credentials out of logs. To locate matches locally, run
`gitleaks git --pre-commit --staged --config .githooks/weavehub-gitleaks.toml --ignore-gitleaks-allow --redact=100 --verbose`
from a trusted checkout. For a new branch, replace `--pre-commit --staged`
with `--log-opts="origin/HEAD..HEAD"`. Use the tracked default branch if origin/HEAD is absent. Keep the output private, even redacted.

Remove the credential and replace it with a reference to a secure store.
Correct every affected unpublished commit before retrying. If it reached a
remote or log, rotate or revoke the credential immediately and notify the
repository owner. Review false positives with the team. Inline allow comments
and root ignore files are disabled.

These checks detect patterns in text diffs. They cannot guarantee detection
in binaries, commit messages, encoded material or every password format.
