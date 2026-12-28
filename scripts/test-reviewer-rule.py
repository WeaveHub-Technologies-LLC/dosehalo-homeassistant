"""Run synthetic regression checks against the same Gitleaks config as Git."""

import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def scan(content):
    result = subprocess.run(
        [
            "gitleaks", "stdin", "--config", str(ROOT / ".githooks/weavehub-gitleaks.toml"),
            "--redact=100", "--ignore-gitleaks-allow", "--exit-code", "42",
            "--report-format", "json", "--report-path", "-", "--no-banner",
        ],
        input=content.encode(),
        cwd=ROOT,
        capture_output=True,
        check=False,
    )
    if result.returncode not in (0, 42):
        raise RuntimeError(f"Gitleaks failed ({result.returncode})")
    return {(item["StartLine"], item["RuleID"]) for item in json.loads(result.stdout)}


def main():
    # Assemble fixtures at runtime so this test source is safe to commit.
    value = "Synthe" + "!8|tic#"
    examples = [
        "- Password: {}",
        "- **Password:** `{}`",
        "**Password**: {}",
        "| password | {} |",
        "Password: {}",
        "reviewerPassword = '{}'",
        '"reviewer_password": "{}",',
        "APPLE_REVIEW_PASSWORD={}",
        "Google Play reviewer password: {}",
        "Demo PWD: {}",
        "  * password: {} # gitleaks:allow",
    ]
    findings = scan("\n".join(line.format(value) for line in examples))
    for number in range(1, len(examples) + 1):
        if (number, "reviewer-password") not in findings:
            raise AssertionError(f"Missed reviewer test case {number}")
    safe = [
        "- Password: [REDACTED]",
        "Password: <enter here>",
        "Reviewer password: ${REVIEW_PASSWORD}",
        "reviewerPassword = $REVIEW_PASSWORD",
        "Password: op://vault/item/password",
        "- Password: **********",
        "password: myVariable",
        '  "password": "user_password_field",',
        "Use the password in the review sign-in fields.",
    ]
    if scan("\n".join(safe)):
        raise AssertionError("Unexpected finding in safe placeholders or source code")
    token = "ghp_" + hashlib.sha256(b"synthetic").hexdigest()[:36]
    if (1, "github-pat") not in scan(token):
        raise AssertionError("Missing default GitHub token detection")
    print(f"Passed {len(examples)} reviewer, {len(safe)} safe and 1 default rule cases")


if __name__ == "__main__":
    main()
