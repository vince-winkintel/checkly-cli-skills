# ClawHub Audit Remediation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove the root causes behind the ClawHub "Suspicious / 400 findings" audit of `checkly-cli-skills` 1.0.29 so the next release audits more favorably.

**Architecture:** A new maintainer-only script, `tools/audit-check.sh`, encodes each audit root cause as a grep-level check and acts as the test suite. A second script, `tools/build-package.sh`, stages the publishable package with `git archive` (which honors `.gitattributes` `export-ignore` and can only contain tracked files), and the checks run against that staged directory. Each task adds its checks first, watches them fail, then edits the skill docs until they pass.

**Tech Stack:** Markdown skill files, Bash (macOS `/bin/bash` 3.2 compatible), awk, git. No new dependencies.

**Spec:** https://github.com/vince-winkintel/checkly-cli-skills/issues/40 (read it before starting; it lists every cited file and line).

## Global Constraints

- Pinned Checkly CLI version: `10.10.0` (current `checkly` and `create-checkly` on npm, both verified 2026-12-11). It is stored once in `tools/CLI_VERSION` and every `checkly@<semver>` in the package must equal it.
- Skill docs write commands as bare `checkly <command>`. Shell scripts in `scripts/` call `npx --no-install checkly <command>` so they work with a project-local install and never download.
- The only permitted `npx checkly` form anywhere in the package is `npx checkly@10.10.0`.
- No `@latest` anywhere in the package.
- Warning copy uses the literal marker `**Warning:**` (the checks look for `Warning:`).
- Example variable names `API_TOKEN`, `TEST_EMAIL`, `TEST_PASSWORD` are **not** renamed (decision: a rename keeps the same secret-shaped words the scanner matches, and `PUBLISHING.md` verifies these names). This deviates from one checkbox in the issue; Task 6 records it there.
- Work on branch `fix/clawhub-audit-40`. One commit per task.
- Commit messages and PR text carry no `Co-Authored-By` trailer and no "Generated with Claude Code" line.
- Do not run `clawhub publish`. Publishing and the re-audit are done by the maintainer after merge.
- New skill release version: `1.0.30`.

## Review Focus

1. **Blanket `npx checkly` → `checkly` replacement changes meaning in prose that is about `npx` itself** (`checkly-cli-skills/SKILL.md:61`, "version-qualified `npx checkly` delegates…"). Expected: that sentence still describes npx delegation. Pinned by check `C3` plus the manual edit in Task 2 Step 4.
2. **A user with only a project-local install runs a bundled script and gets `checkly: command not found`.** Expected: scripts work with a local install. Pinned by check `C11` (Task 2).
3. **`build-package.sh` run with uncommitted edits silently stages the old content**, so checks pass against stale files. Expected: the script refuses a dirty tree. Pinned by Task 1 Step 6.
4. **Adding `allowed-tools` to the root `SKILL.md` breaks its frontmatter**, which contains a multi-line JSON `metadata` value. Expected: `name`, `description`, `allowed-tools` and `metadata` are all top-level keys inside one `---` block. Pinned by check `C5` (Task 3).
5. **Moving the changelog out of `VERSION` and the `.npmrc` section out of `checkly-playwright/SKILL.md` leaves dangling relative links.** Expected: every relative Markdown link in the package resolves. Pinned by check `C12` (Task 1).

## File Structure

| Path | Action | Responsibility |
|---|---|---|
| `tools/CLI_VERSION` | Create | Single line: the pinned Checkly CLI version. |
| `tools/build-package.sh` | Create | Stage the publishable package into `dist/checkly-cli-skills/`. |
| `tools/audit-check.sh` | Create | Run checks `C1`–`C12` against a package directory. |
| `CHANGELOG.md` | Create | Release notes moved out of `VERSION`. Not published. |
| `VERSION` | Modify | Exactly one line: the skill version. |
| `.gitattributes`, `.gitignore` | Modify | Exclude maintainer files from the package; ignore `dist/`. |
| `PUBLISHING.md` | Modify | Publish from the staged directory; add file-list and audit steps. |
| `checkly-playwright/references/private-registries.md` | Create | The `.npmrc` / registry material moved out of the playwright skill. |
| 15 × `*/SKILL.md`, `references/*.md`, `scripts/*.sh`, `templates/*`, `README.md` | Modify | Pinning, warnings, tool scope. |

`tools/`, `docs/`, `CHANGELOG.md`, `PUBLISHING.md`, `PROJECT_SUMMARY.md`, `README.md` and `LICENSE` are maintainer-only and never published.

---

### Task 1: Package staging, check harness, and packaging fixes

**Files:**
- Create: `tools/CLI_VERSION`, `tools/build-package.sh`, `tools/audit-check.sh`, `CHANGELOG.md`
- Modify: `VERSION`, `.gitattributes`, `.gitignore`, `PUBLISHING.md:106-113` and its "Common Issues" area

**Interfaces:**
- Produces: `tools/build-package.sh` (no arguments; writes `dist/checkly-cli-skills/`; exits non-zero on a dirty tree unless `ALLOW_DIRTY=1`, in which case it stages the working tree's tracked files instead of `HEAD`).
- Produces: `tools/audit-check.sh [DIR] [--only C1,C2,…]` (default `DIR` is `dist/checkly-cli-skills`; prints one `PASS Cn <name>` or `FAIL Cn <name>` line per check followed by offending `file:line` lines; exits 1 if any selected check fails). Later tasks add checks to this file and run it with `--only`.
- Produces: `tools/CLI_VERSION` containing `10.10.0`.

- [ ] **Step 1: Create the branch and `tools/CLI_VERSION`**

```bash
git switch -c fix/clawhub-audit-40
mkdir -p tools && printf '10.10.0\n' > tools/CLI_VERSION
```

- [ ] **Step 2: Write `tools/build-package.sh`**

Behavior: `set -euo pipefail`; resolve the repo root from the script location; if `git status --porcelain` is non-empty and `ALLOW_DIRTY` is not `1`, print `error: working tree is dirty; commit first or set ALLOW_DIRTY=1` to stderr and exit 1; remove and recreate `dist/checkly-cli-skills`; clean tree: `git archive --format=tar HEAD | tar -x -C dist/checkly-cli-skills`; dirty tree with `ALLOW_DIRTY=1`: `git archive --format=tar "$(git stash create)" | tar -x -C dist/checkly-cli-skills` (untracked files must be `git add`ed first to be included; say so in a comment); finally print the staged file list with `find … -type f | sort`.

- [ ] **Step 3: Write `tools/audit-check.sh` with the packaging checks**

Each check is a function that prints offending lines; empty output means pass. Implement the runner and these three checks now:

| ID | Name | Fails when |
|---|---|---|
| `C1` | `no-maintainer-files` | any of `PUBLISHING.md`, `PROJECT_SUMMARY.md`, `README.md`, `LICENSE`, `CHANGELOG.md`, `.gitattributes`, `.gitignore`, `.claude`, `tools`, `docs`, `dist`, `node_modules` exists in `DIR` |
| `C2` | `version-file-single-line` | `DIR/VERSION` is not exactly one line matching `^[0-9]+\.[0-9]+\.[0-9]+$` |
| `C12` | `relative-links-resolve` | a Markdown link `](target)` in any `.md` file, where `target` does not start with `http`, `#` or `mailto:`, does not resolve (after stripping any `#anchor`) relative to the linking file |

- [ ] **Step 4: Run the checks to verify they fail**

Run: `git add tools && ALLOW_DIRTY=1 tools/build-package.sh && tools/audit-check.sh`
Expected: `FAIL C1 no-maintainer-files` listing `PUBLISHING.md` and `tools`; `FAIL C2 version-file-single-line`; `C12` passes or lists real pre-existing broken links (fix any it lists in this task).

- [ ] **Step 5: Fix packaging**

- `CHANGELOG.md`: title `# Changelog`, then everything in `VERSION` from line 3 onward, unchanged. `VERSION` becomes the single line `1.0.29`.
- `.gitattributes`: add `export-ignore` lines for `PUBLISHING.md`, `CHANGELOG.md`, `tools`, `docs`, keeping the existing six.
- `.gitignore`: add `dist/` and `.claude/`.
- `grep -rn "VERSION" --include='*.md' .` and repoint any sentence that sends readers to `VERSION` for release notes to `CHANGELOG.md` (maintainer docs only; remove such sentences from published skill files).
- `PUBLISHING.md`: before the publish command add `tools/build-package.sh && tools/audit-check.sh`; change `clawhub publish .` to `clawhub publish dist/checkly-cli-skills`; add a step "Verify the published file list contains no `PUBLISHING.md`, `CHANGELOG.md`, `tools/`, `docs/` or `.claude/`"; add a step "Open the ClawHub security audit for the new version and record verdict and finding count on the tracking issue". Version lookups stay `head -n 1 VERSION`.

- [ ] **Step 6: Verify the dirty-tree guard**

Run: `tools/build-package.sh; echo "exit=$?"`
Expected: `error: working tree is dirty…` and `exit=1`.

- [ ] **Step 7: Run the checks to verify they pass**

Run: `git add -A && ALLOW_DIRTY=1 tools/build-package.sh && tools/audit-check.sh`
Expected: `PASS C1`, `PASS C2`, `PASS C12`, exit 0.

- [ ] **Step 8: Commit**

```bash
git commit -m "chore: stage publishable package and move release notes to CHANGELOG"
```

---

### Task 2: Pin the Checkly CLI

**Files:**
- Modify: `tools/audit-check.sh`; every published file containing `npx checkly` (list with `grep -rlI "npx checkly" . --exclude-dir=.git --exclude-dir=.claude --exclude-dir=dist --exclude=CHANGELOG.md --exclude-dir=docs`); `checkly-cli-skills/SKILL.md` frontmatter and body; all 15 `*/SKILL.md`; `scripts/*.sh`; `README.md:89,95,108`

**Interfaces:**
- Consumes: `tools/audit-check.sh --only`, `tools/CLI_VERSION`, `tools/build-package.sh` from Task 1.
- Produces: a `## CLI invocation` section in `checkly-cli-skills/SKILL.md` that sub-skills reference by that exact name.

- [ ] **Step 1: Add the failing checks**

| ID | Name | Fails when |
|---|---|---|
| `C3` | `no-unpinned-npx` | a line contains `npx checkly` that is not `npx checkly@<semver>` (`grep -rnE 'npx checkly' \| grep -vE 'npx checkly@[0-9]+\.[0-9]+\.[0-9]+'`) |
| `C4` | `no-latest-tag` | any line contains `@latest` |
| `C10` | `cli-version-consistent` | any `checkly@<semver>` occurrence differs from `tools/CLI_VERSION`, or no occurrence exists at all |
| `C11` | `scripts-use-local-cli` | a line in `scripts/*.sh` invokes `checkly` as a command without `npx --no-install ` directly before it (lines that only `echo` are exempt) |

- [ ] **Step 2: Run to verify they fail**

Run: `git add -A && ALLOW_DIRTY=1 tools/build-package.sh >/dev/null && tools/audit-check.sh --only C3,C4,C10,C11`
Expected: all four `FAIL`; `C3` lists roughly 320 lines.

- [ ] **Step 3: Mechanical replacement**

In every file from the list above except `scripts/*.sh`, replace `npx checkly` with `checkly`. In `scripts/*.sh`, replace command invocations with `npx --no-install checkly` and `echo`ed hints with `checkly`.

- [ ] **Step 4: Repair prose that was about `npx`**

Read every changed prose line (`git diff -U0 | grep '^+' | grep -v '^+ *\(#\|checkly\|npx\)'`) and fix any that no longer make sense. Known cases in `checkly-cli-skills/SKILL.md`: line 61 must read "A global CLI, `pnpm dlx checkly`, or version-qualified `npx checkly@10.10.0` delegates to the project's installed CLI."; line 75 must read "This skill pack drives the `checkly` CLI in a shell."

- [ ] **Step 5: Add the invocation section and pin installs**

- `checkly-cli-skills/SKILL.md`, directly after the Node.js requirement paragraph (line 44), add:

```markdown
## CLI invocation

Commands in this skill pack are written as `checkly <command>`. Run them with a version-pinned Checkly CLI: install it in the project with `npm install --save-dev checkly@10.10.0`, commit the lockfile, and invoke it through the package manager (`npx --no-install checkly <command>` or `pnpm exec checkly <command>`), or install the same version globally. Do not run Checkly through a package runner that downloads an unpinned version on demand.
```

- In each of the other 14 `*/SKILL.md`, directly after the H1, add: ``Commands are written as `checkly <command>`; see "CLI invocation" in `checkly-cli-skills` for the required version-pinned install.``
- Root `SKILL.md` frontmatter: `install[0].command` becomes `npm create checkly@10.10.0`; replace the `npm-global` entry with `{ "id": "npm-local", "kind": "node", "package": "checkly", "bins": ["checkly"], "label": "Install pinned Checkly CLI in the project (npm)", "command": "npm install --save-dev checkly@10.10.0" }`; in `notes`, the phrases `'npx checkly login'` become `'checkly login'` (Step 3 already did this; confirm).
- `scripts/init-project.sh:11`: `npm create checkly@10.10.0 "$PROJECT_NAME" -- --yes`.
- `README.md:89,95,108`: `npm create checkly@10.10.0`.
- `PUBLISHING.md`: in the release checklist add "Update `tools/CLI_VERSION` and every `checkly@<version>`; `tools/audit-check.sh --only C10` must pass".

- [ ] **Step 6: Run to verify they pass**

Run: `git add -A && ALLOW_DIRTY=1 tools/build-package.sh >/dev/null && tools/audit-check.sh`
Expected: `PASS` for `C1 C2 C3 C4 C10 C11 C12`. Also `bash -n scripts/*.sh` exits 0.

- [ ] **Step 7: Commit**

```bash
git commit -m "docs: pin Checkly CLI to 10.10.0 and drop unpinned npx invocations"
```

---

### Task 3: Declare tool scope and credential handling

**Files:**
- Modify: `tools/audit-check.sh`; frontmatter of all 15 `*/SKILL.md`; body of `checkly-cli-skills/SKILL.md`

**Interfaces:**
- Consumes: Task 1 scripts.

- [ ] **Step 1: Add the failing checks**

| ID | Name | Fails when |
|---|---|---|
| `C5` | `frontmatter-declares-tools` | a `SKILL.md` does not start with `---` on line 1, or its first `---`…`---` block lacks a top-level `name:`, `description:` or `allowed-tools:` line (column 0) |
| `C9` | `credentials-section` | `checkly-cli-skills/SKILL.md` has no line `## Credentials and data handling` |

- [ ] **Step 2: Run to verify they fail**

Run: `git add -A && ALLOW_DIRTY=1 tools/build-package.sh >/dev/null && tools/audit-check.sh --only C5,C9`
Expected: `FAIL C5` listing 15 files; `FAIL C9`.

- [ ] **Step 3: Add `allowed-tools`**

Insert directly after the `description:` line in every `SKILL.md` (in the root skill this is before `metadata:`):

```yaml
allowed-tools: Read Bash(checkly:*) Bash(npx:*) Bash(npm:*)
```

- [ ] **Step 4: Add the credentials section**

In `checkly-cli-skills/SKILL.md`, directly after the `## CLI invocation` section:

```markdown
## Credentials and data handling

This skill pack needs two credentials, read by the Checkly CLI from the environment or from `checkly login`: `CHECKLY_API_KEY` and `CHECKLY_ACCOUNT_ID`. Every other variable in the examples (`API_TOKEN`, `TEST_EMAIL`, `TEST_PASSWORD`, `NPM_TOKEN`, `API_BASE_URL`) is a placeholder for the user's own application and is not required by Checkly. Do not open, print, copy or transmit credential files such as `.npmrc`, `auth.ini` or `.env`; pass secrets only as environment-variable references. Commands that change a Checkly account (`deploy`, `destroy`, `import commit`, `members update`, `members delete`, `account spending-cap`) need explicit user approval before they run.
```

- [ ] **Step 5: Run to verify they pass**

Run: `git add -A && ALLOW_DIRTY=1 tools/build-package.sh >/dev/null && tools/audit-check.sh`
Expected: all checks so far `PASS`.

- [ ] **Step 6: Commit**

```bash
git commit -m "docs: declare allowed-tools and credential handling for all skills"
```

---

### Task 4: Warn on forced and state-changing examples

**Files:**
- Modify: `tools/audit-check.sh`; `checkly-auth/SKILL.md:155-168`; `references/best-practices.md:150-178`; `checkly-members/SKILL.md:18-28,53-62,76-83`; `checkly-assets/SKILL.md:60-65`; `checkly-import/SKILL.md:105-110`; `checkly-checks/SKILL.md:251-311`; `templates/browser-check-login.spec.ts`

**Interfaces:**
- Consumes: Task 1 scripts.

- [ ] **Step 1: Add the failing checks**

| ID | Name | Fails when |
|---|---|---|
| `C6` | `force-has-warning` | a line inside a fenced code block contains `--force` (but not `[--force]`) and none of the 15 lines before it contains `Warning:` |
| `C7` | `purchase-example-sandboxed` | `checkly-checks/SKILL.md` contains `https://shop.example.com`, or lacks `https://shop-staging.example.com`, or has no `Warning:` within the 6 lines after `### E-commerce flow check` |
| `C13` | `auth-skill-does-not-deploy` | `checkly-auth/SKILL.md` contains `--force` |

- [ ] **Step 2: Run to verify they fail**

Run: `git add -A && ALLOW_DIRTY=1 tools/build-package.sh >/dev/null && tools/audit-check.sh --only C6,C7,C13`
Expected: three `FAIL`s; `C6` lists lines in `best-practices.md`, `checkly-members`, `checkly-assets`, `checkly-import`, `checkly-auth`.

- [ ] **Step 3: Edit the examples**

- `checkly-auth/SKILL.md`: delete the "Deploy checks" pipeline step (lines 163-167); replace it with a "Verify authentication" step running `checkly whoami`, and add below the block: "To deploy from CI, follow `checkly-deploy`."
- `references/best-practices.md` "Test Locally First": step 3 becomes two commands, `checkly deploy --preview` then `checkly deploy` (no `--force`), with comment `# 3. Preview, then deploy and confirm the plan`.
- `references/best-practices.md` "CI/CD Integration": directly above the YAML block add: "**Warning:** `checkly deploy --force` changes hosted monitoring without a confirmation prompt and deletes resources removed from code. Use it only in CI on a protected branch, review `checkly deploy --preview` output in the pull request, and add `--preserve-resources` to keep removed resources."
- `checkly-members/SKILL.md`: above each of the three bash blocks that contain `--force` add: "**Warning:** `--force` skips confirmation and changes account access immediately. Run the `--dry-run` form first and get explicit approval for the exact member and role."
- `checkly-assets/SKILL.md`: above the overwrite block add: "**Warning:** `--force` overwrites existing local files in the target directory."
- `checkly-import/SKILL.md`: above the block at line 109 add: "**Warning:** `--force` skips confirmation and finalizes the import in the Checkly account. Run it only as an approved `confirmCommand`."
- `checkly-checks/SKILL.md` "E-commerce flow check": directly under the heading add: "**Warning:** this check submits an order on every scheduled run. Point it only at a sandbox or test-mode storefront with a test payment method; never run it against live checkout."; change the URL to `https://shop-staging.example.com`; change the comment to `// Fill payment info (sandbox test card only)`.
- `checkly-checks/SKILL.md` login example (line 258 comment block) and `templates/browser-check-login.spec.ts`: add a comment line `// Use a dedicated test account, never a real user's credentials.`

- [ ] **Step 4: Sweep for other state-changing examples**

Run: `grep -rnE "destroy|members delete|spending-cap (set|remove)|import commit|method: '(POST|PUT|DELETE)'" --include='*.md' --include='*.ts' . --exclude-dir=.git --exclude-dir=.claude --exclude-dir=dist --exclude-dir=docs --exclude=CHANGELOG.md`
For each fenced example that mutates a Checkly account or a target application and has no caution in the surrounding paragraph, add a one-line `**Warning:**` stating what it changes. Do not add warnings to synopsis lines or flag tables.

- [ ] **Step 5: Run to verify they pass**

Run: `git add -A && ALLOW_DIRTY=1 tools/build-package.sh >/dev/null && tools/audit-check.sh`
Expected: all checks `PASS`.

- [ ] **Step 6: Commit**

```bash
git commit -m "docs: add warnings to forced and state-changing examples"
```

---

### Task 5: Reduce credential false positives

**Files:**
- Create: `checkly-playwright/references/private-registries.md`
- Modify: `tools/audit-check.sh`; `checkly-playwright/SKILL.md:126-137,163,219-221`; `checkly-config/SKILL.md:74`

**Interfaces:**
- Consumes: Task 1 scripts (`C12` verifies the new link).

- [ ] **Step 1: Add the failing check**

| ID | Name | Fails when |
|---|---|---|
| `C8` | `playwright-registry-docs-moved` | `checkly-playwright/SKILL.md` contains `_authToken` or `auth.ini`, or `checkly-playwright/references/private-registries.md` does not exist |

- [ ] **Step 2: Run to verify it fails**

Run: `git add -A && ALLOW_DIRTY=1 tools/build-package.sh >/dev/null && tools/audit-check.sh --only C8`
Expected: `FAIL C8`.

- [ ] **Step 3: Move and reword**

- Move the body of `## Private package registries` (the two paragraphs and the `ini` block at lines 128-137, not the `###` subsections after it) into `checkly-playwright/references/private-registries.md` under `# Private package registries`. Open that file with: "This page describes what the Checkly CLI does with registry configuration. The agent does not read or edit these files." Rephrase sentences so the Checkly CLI is the grammatical subject of every file read.
- In `checkly-playwright/SKILL.md`, the section body becomes: "The Checkly CLI resolves private registry settings for Playwright Check Suites on its own; do not add registry config files to `include`. Keep registry credentials as environment-variable references. See [private registries](references/private-registries.md)." The `###` subsections stay.
- `checkly-playwright/SKILL.md:163`: rephrase "warn on stderr" as "report the mismatch on stderr" and "absent warning" as "absent report", keeping the technical content.
- `checkly-playwright/SKILL.md:221` and `checkly-config/SKILL.md:74`: replace "`package.json` and `.npmrc`" with "`package.json` and registry configuration".

- [ ] **Step 4: Run to verify it passes**

Run: `git add -A && ALLOW_DIRTY=1 tools/build-package.sh >/dev/null && tools/audit-check.sh`
Expected: all checks `PASS`, including `C12`.

- [ ] **Step 5: Commit**

```bash
git commit -m "docs: move private registry details to a reference page"
```

---

### Task 6: Release 1.0.30 and hand off

**Files:**
- Modify: `VERSION`, `CHANGELOG.md`, `PROJECT_SUMMARY.md` and `README.md` (only where they state the skill version or `npx checkly` usage)

**Interfaces:**
- Consumes: all checks from Tasks 1–5.

- [ ] **Step 1: Bump the version**

`VERSION` becomes `1.0.30`. Add at the top of `CHANGELOG.md`:

```markdown
- 1.0.30 — ClawHub audit remediation (#40)
  - Pinned Checkly CLI to 10.10.0; commands are written as `checkly <command>`.
  - Added warnings to forced and state-changing examples; declared `allowed-tools`.
  - Package is staged with `tools/build-package.sh`; maintainer files and release notes are no longer published.
```

Run `grep -rn "1\.0\.29" . --exclude-dir=.git --exclude-dir=.claude --exclude-dir=dist --exclude-dir=docs` and update any stated current version.

- [ ] **Step 2: Full verification from a clean tree**

```bash
git add -A && git commit -m "chore: release 1.0.30"
tools/build-package.sh && tools/audit-check.sh
```

Expected: file list contains only `VERSION`, the 15 skill directories, `references/`, `scripts/`, `templates/`; every check `PASS`; exit 0. Then confirm `git status --short` shows nothing but ignored `dist/`.

- [ ] **Step 3: Open the pull request**

Push the branch and open a PR titled `Address ClawHub security audit findings (#40)` whose body lists the checks and their results and says `Closes` is **not** used: the issue stays open until the re-audit.

- [ ] **Step 4: Comment on issue #40**

Post a comment that: links the PR; ticks off work items 1–7; states that `API_TOKEN` / `TEST_EMAIL` / `TEST_PASSWORD` were deliberately not renamed and why (see Global Constraints); and lists the remaining maintainer steps: merge, `clawhub publish dist/checkly-cli-skills`, verify the published file list, re-run the audit, read the full findings list, record before/after verdict and count.
