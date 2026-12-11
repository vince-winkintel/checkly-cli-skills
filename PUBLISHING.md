# Publishing to ClawHub

This document provides verification steps for publishing this skill to ClawHub.

## Pre-Publish Checklist

Before running `clawhub publish`, verify:

### 1. Metadata Format Validation

The primary `checkly-cli-skills/SKILL.md` frontmatter must use the **ClawHub metadata format**, not the legacy `requirements:` format.

**✅ Correct format:**
```yaml
metadata:
  {
    "openclaw":
      {
        "emoji": "✓",
        "requires": { "bins": ["node", "npx"], "env": ["CHECKLY_API_KEY", "CHECKLY_ACCOUNT_ID"] },
        "primaryEnv": "CHECKLY_API_KEY",
        ...
      },
  }
```

**❌ Incorrect format (will not publish metadata correctly):**
```yaml
requirements:
  binaries:
    - checkly
  env_vars:
    - CHECKLY_API_KEY
```

### 2. Required Metadata Fields

Ensure `checkly-cli-skills/SKILL.md` frontmatter includes:

- ✅ `metadata.openclaw.requires.bins` - Array of required binaries
- ✅ `metadata.openclaw.requires.env` - Array of required environment variables
- ✅ `metadata.openclaw.primaryEnv` - Primary authentication env var (if applicable)
- ✅ `metadata.openclaw.emoji` - Display emoji (optional but recommended)
- ✅ `metadata.openclaw.install` - Array of installation methods (optional but helpful)

### 3. Example Variables Are Clearly Marked

Check documentation files for user-defined example variables:

- `API_TOKEN` - User's API authentication token (NOT Checkly CLI requirement)
- `TEST_EMAIL` - User's test login email (NOT Checkly CLI requirement)
- `TEST_PASSWORD` - User's test login password (NOT Checkly CLI requirement)
- `API_BASE_URL` - User's API base URL (NOT Checkly CLI requirement)

These should be clearly documented as **examples** for user-specific checks, not as skill installation requirements.

**Look for clarifying comments like:**
- "Note: API_TOKEN is a user-defined environment variable for YOUR API checks."
- "Example variables for YOUR checks - NOT required by Checkly CLI itself."

### 4. Actual Runtime Requirements

Verify the actual skill requirements:

**Required binaries:**
- `checkly` - Checkly CLI
- `npx` - npm package runner (usually bundled with Node.js)

**Required environment variables:**
- `CHECKLY_API_KEY` - Checkly API key for deployment
- `CHECKLY_ACCOUNT_ID` - Checkly account ID

**Optional binaries:**
- `playwright` - For browser checks (documented in notes, not in strict requires)

**Optional environment variables:**
- User-defined variables (API_TOKEN, TEST_EMAIL, etc.) - These are for user's own checks

## Publishing Steps

### 1. Authenticate

```bash
clawhub login
clawhub whoami  # Verify authentication
```

### 2. Test Locally

Before publishing, verify the skill works:

```bash
# In a test environment
cd /path/to/checkly-cli-skills
export CHECKLY_API_KEY=your_test_key
export CHECKLY_ACCOUNT_ID=your_test_account

# Verify binaries are available
npx --no-install checkly --version
which npx

# Test sub-skill invocation (if applicable)
```

### 3. Stage and Check the Package

Publish from a staged copy, never from the repository root. The staged copy contains only tracked files and honors the `export-ignore` entries in `.gitattributes`, so maintainer documents, tooling and local scratch directories cannot ship.

```bash
tools/build-package.sh   # requires a clean, committed working tree; writes dist/checkly-cli-skills/
tools/audit-check.sh     # every check must print PASS
```

When the supported Checkly CLI version changes, update `tools/CLI_VERSION` and every `checkly@<version>` in the skill files; `tools/audit-check.sh --only C10` must pass.

`tools/audit-check.sh` encodes the root causes of earlier ClawHub security-audit findings (unpinned CLI invocations, unwarned `--force` examples, missing `allowed-tools`, maintainer files in the package). Do not publish with a failing check.

### 3a. Publish

```bash
clawhub publish dist/checkly-cli-skills \
  --slug checkly-cli-skills \
  --name "Checkly CLI Skills" \
  --version "$(head -n 1 VERSION)" \
  --changelog "Refresh Checkly CLI contracts and validated examples"
```

### 3b. Verify the Published File List

Confirm the published package contains no `PUBLISHING.md`, `PROJECT_SUMMARY.md`, `README.md`, `CHANGELOG.md`, `tools/`, `docs/` or `.claude/`. It should contain only `VERSION`, the `checkly-*` skill directories, `references/`, `scripts/` and `templates/`.

### 4. Verify Published Metadata

After publishing, verify the registry shows correct metadata:

```bash
clawhub search checkly-cli-skills
```

**Check the output shows:**
- ✅ Required binaries: `node`, `npx`
- ✅ Required env vars: `CHECKLY_API_KEY`, `CHECKLY_ACCOUNT_ID`
- ✅ NO mention of `API_TOKEN`, `TEST_EMAIL`, `TEST_PASSWORD` as required

If metadata is missing or incorrect, the frontmatter format may be wrong.

### 5. Test Installation

In a clean environment, test installation:

```bash
clawhub install checkly-cli-skills --version "$(head -n 1 VERSION)"
```

Verify ClawHub warns about missing binaries/env vars if they're not available.

### 6. Review the Security Audit

Open the ClawHub security audit for the new version and record the verdict and finding count on the tracking issue. Compare against the previous version; file follow-ups for any new finding category.

## Common Issues

### Issue: ClawHub shows no required binaries or env vars

**Cause:** Frontmatter uses `requirements:` format instead of `metadata.openclaw.requires`

**Fix:** Convert frontmatter to ClawHub metadata format (see section 1 above)

### Issue: Example variables (API_TOKEN, etc.) shown as required

**Cause:** Documentation doesn't clearly distinguish user-defined variables from skill requirements

**Fix:** Add clarifying comments in code examples (see section 3 above)

### Issue: Metadata format validation error

**Cause:** YAML/JSON syntax error in frontmatter

**Fix:** Validate frontmatter JSON structure:
```bash
# Extract and validate frontmatter
head -40 checkly-cli-skills/SKILL.md | grep -A 30 "metadata:" | python3 -m json.tool
```

## Package layout and version

`VERSION` is the release-version source. This is a multi-skill repository: keep each nested `checkly-*/SKILL.md`, including `checkly-cli-skills/SKILL.md`. Do not create a root `SKILL.md`. `.gitattributes` `export-ignore` entries control what `tools/build-package.sh` stages; there is no npm package in this repository. `VERSION` is a single line. Skill and upstream CLI release history belongs only in `CHANGELOG.md`, which is not published.

## References

- ClawHub metadata format: See `/opt/homebrew/lib/node_modules/openclaw/skills/*/SKILL.md` for examples
- ClawHub CLI: `clawhub --help` and `clawhub publish --help`
