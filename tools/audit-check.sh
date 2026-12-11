#!/bin/bash
# Static checks for the root causes behind the ClawHub security audit findings.
#
# Usage: tools/audit-check.sh [DIR] [--only C1,C2,...]
#   DIR defaults to dist/checkly-cli-skills (build it with tools/build-package.sh).
# Prints PASS/FAIL per check, with offending lines under each FAIL. Exits 1 on any FAIL.

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$ROOT/dist/checkly-cli-skills"
ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --only) ONLY=",$2,"; shift 2 ;;
    *) DIR="$1"; shift ;;
  esac
done

if [ ! -d "$DIR" ]; then
  echo "error: package directory not found: $DIR (run tools/build-package.sh)" >&2
  exit 2
fi
DIR="$(cd "$DIR" && pwd)"
CLI_VERSION="$(head -n 1 "$ROOT/tools/CLI_VERSION")"
cd "$DIR"

SEMVER='[0-9]+\.[0-9]+\.[0-9]+'

skill_files() { find . -name SKILL.md | sed 's|^\./||' | sort; }
md_files() { find . -name '*.md' | sed 's|^\./||' | sort; }

c1() { # maintainer-only files must not ship
  for p in PUBLISHING.md PROJECT_SUMMARY.md README.md LICENSE CHANGELOG.md \
           .gitattributes .gitignore .claude tools docs dist node_modules; do
    [ -e "$p" ] && echo "$p"
  done
  return 0
}

c2() { # VERSION is exactly one semver line
  if [ ! -f VERSION ]; then echo "VERSION: missing"; return 0; fi
  [ "$(wc -l < VERSION | tr -d ' ')" = "1" ] || echo "VERSION: expected 1 line, found $(wc -l < VERSION | tr -d ' ')"
  head -n 1 VERSION | grep -qE "^$SEMVER\$" || echo "VERSION:1: not a semver: $(head -n 1 VERSION)"
}

c3() { # package runners may only fetch an exact version; `npx --no-install` never fetches
  grep -rnIE '(npx|pnpm dlx|yarn dlx|bunx)( -[^ ]+)* checkly' . |
    grep -vE "(npx|pnpm dlx|yarn dlx|bunx)( -[^ ]+)* checkly@$SEMVER([^0-9A-Za-z.+-]|\$)" |
    grep -vE 'npx --no-install checkly([^@]|$)' | sed 's|^\./||'
}

c4() { # no floating tags and no unversioned npm installs of the CLI
  grep -rnI '@latest' . | sed 's|^\./||'
  grep -rnIE '(npm (install|i|add|create|init)|yarn (add|create)|pnpm (add|create)|bun (add|create)) (-[^ ]+ )*checkly([^A-Za-z0-9_-]|$)' . |
    grep -vE "checkly@$SEMVER([^0-9A-Za-z.+-]|\$)" | sed 's|^\./||'
  # create-checkly scaffolds a floating "checkly": "latest" dependency even when the initializer is pinned
  # ...and so does `checkly init` when it creates the config, so examples must not run it
  grep -rnIE '^[ \t]*(npx --no-install )?checkly init( |$)' . | sed 's|^\./||'
  grep -rnIE '(npm|yarn|pnpm|bun) (create|init) checkly|(npx|pnpm dlx|yarn dlx|bunx)( -[^ ]+)* create-checkly' . | sed 's|^\./||'
}

c5() { # every SKILL.md frontmatter declares name, description, allowed-tools
  local f
  for f in $(skill_files); do
    awk -v f="$f" '
      NR == 1 { if ($0 != "---") { print f ":1: frontmatter must start on line 1"; bad = 1; exit } next }
      /^---$/ { closed = 1; exit }
      /^name: /          { n = 1 }
      /^description: /   { d = 1 }
      /^allowed-tools: / { a = 1 }
      END {
        if (bad) exit
        if (!closed) print f ": frontmatter is not closed"
        if (!n) print f ": frontmatter lacks top-level name"
        if (!d) print f ": frontmatter lacks top-level description"
        if (!a) print f ": frontmatter lacks top-level allowed-tools"
      }' "$f"
  done
}

c6() { # a fenced --force example needs "Warning:" in the 15 lines before it
  local f
  for f in $(md_files); do
    awk -v f="$f" '
      { line[NR] = $0 }
      /^[ \t]*(```|~~~)/ { fence = !fence; next }
      fence && (/--force/ || /checkly .* -f( |$)/) && !/\[--force\]/ {
        ok = 0
        for (i = NR - 15; i < NR; i++) if (i > 0 && line[i] ~ /Warning:/) ok = 1
        if (!ok) print f ":" NR ": " $0
      }' "$f"
  done
}

c7() { # purchase example targets a sandbox and carries a warning
  local f=checkly-checks/SKILL.md
  grep -n 'https://shop\.example\.com' "$f" | sed "s|^|$f:|"
  grep -q 'https://shop-staging\.example\.com' "$f" || echo "$f: lacks https://shop-staging.example.com"
  awk -v f="$f" '
    /^### E-commerce flow check/ { start = NR; seen = 1 }
    start && NR > start && NR <= start + 6 && /Warning:/ { ok = 1 }
    END {
      if (!seen) print f ": lacks heading \"### E-commerce flow check\""
      else if (!ok) print f ":" start ": no Warning: within 6 lines of the e-commerce heading"
    }' "$f"
}

c8() { # registry credential details live in a reference page
  grep -nE '_authToken|auth\.ini' checkly-playwright/SKILL.md | sed 's|^|checkly-playwright/SKILL.md:|'
  [ -f checkly-playwright/references/private-registries.md ] || echo "checkly-playwright/references/private-registries.md: missing"
}

c9() {
  grep -q '^## Credentials and data handling$' checkly-cli-skills/SKILL.md ||
    echo "checkly-cli-skills/SKILL.md: lacks \"## Credentials and data handling\""
}

c10() { # every pinned checkly@<semver> equals tools/CLI_VERSION
  local hits
  hits="$(grep -rnIoE "checkly@$SEMVER" . | sed 's|^\./||')"
  if [ -z "$hits" ]; then echo "no checkly@<version> occurrence found (expected checkly@$CLI_VERSION)"; return 0; fi
  echo "$hits" | grep -v ":checkly@$(echo "$CLI_VERSION" | sed 's/\./\\./g')\$"
}

c11() { # scripts must call (and tell users to call) the CLI as `npx --no-install checkly`
  local f
  for f in scripts/*.sh; do
    [ -f "$f" ] || continue
    grep -nE '(^|[^A-Za-z0-9_./@-])checkly( |$)' "$f" |
      grep -vE '^[0-9]+:[ \t]*#' |
      grep -v 'npx --no-install checkly' | sed "s|^|$f:|"
  done
}

c12() { # relative Markdown links resolve
  local f hit ln target path
  for f in $(md_files); do
    grep -noE '\]\([^) ]+\)' "$f" | while IFS= read -r hit; do
      ln="${hit%%:*}"
      target="${hit#*:}"; target="${target#](}"; target="${target%)}"
      case "$target" in http*|\#*|mailto:*) continue ;; esac
      path="${target%%#*}"
      [ -e "$(dirname "$f")/$path" ] || echo "$f:$ln: broken link: $target"
    done
  done
}

c13() { grep -n -- 'deploy --force' checkly-auth/SKILL.md | sed 's|^|checkly-auth/SKILL.md:|'; }

c14() { # CI YAML and blocks that run `npm ci` have no checkly on PATH: use npx --no-install
  local f
  for f in $(md_files); do
    awk -v f="$f" '
      function flush(   i, t) {
        if (ci) for (i = 1; i <= n; i++) {
          t = blk[i]; gsub(/npx --no-install checkly/, "", t)
          if (t !~ /^[ \t]*#/ && t ~ /(^|[^A-Za-z0-9_.\/@-])checkly [a-z]/) print f ":" ln[i] ": " blk[i]
        }
        n = 0; ci = 0
      }
      /^[ \t]*(```|~~~)/ {
        if (fence) { flush(); fence = 0 } else { fence = 1; if ($0 ~ /ya?ml/) ci = 1 }
        next
      }
      fence { n++; blk[n] = $0; ln[n] = NR; if ($0 ~ /npm ci/) ci = 1 }' "$f"
  done
}

c15() { # required bins must be satisfiable by the recommended project-local install
  grep -n '"requires":' checkly-cli-skills/SKILL.md | grep '"checkly"' | sed 's|^|checkly-cli-skills/SKILL.md:|'
}

c16() { # allowed-tools pre-approves read-only commands only, never a whole binary
  local f
  for f in $(skill_files); do
    grep -nE '^allowed-tools: .*Bash\((checkly|npx|npm|node|sh|bash)(:[^)]*)?\)' "$f" | sed "s|^|$f:|"
    grep -nE '^allowed-tools: .*(checkly skills|checkly deploy|checkly test|checkly validate|destroy|delete|update|commit|cancel|login|logout|spending-cap|trigger|checks run)' "$f" | sed "s|^|$f:|"
  done
}

c17() { # mechanical-replacement leftovers that read as nonsense
  grep -rnIE 'Use `checkly` instead|use with npx' . | sed 's|^\./||'
}

c18() { # no agent-executed install recipe may resolve to an unpinned or global CLI
  awk -v f=checkly-cli-skills/SKILL.md '
    NR > 1 && /^---$/ { exit }
    /"command":/ { print f ":" NR ": install entries must not rely on \"command\" (ignored by the node installer): " $0 }
    /"package": "checkly"/ { print f ":" NR ": unpinned package: " $0 }' checkly-cli-skills/SKILL.md
}

c19() { # each skill is installable on its own, so each must say how to run its commands
  local f
  for f in $(skill_files); do
    grep -q 'npx --no-install checkly' "$f" || echo "$f: lacks the npx --no-install checkly invocation"
    grep -q "checkly@$CLI_VERSION" "$f" || echo "$f: lacks the pinned install (checkly@$CLI_VERSION)"
  done
}

KNOWN=",C18,C19,C1,C2,C3,C4,C5,C6,C7,C8,C9,C10,C11,C12,C13,C14,C15,C16,C17,"
if [ -n "$ONLY" ]; then
  for id in $(echo "$ONLY" | tr ',' ' '); do
    if [ "${KNOWN#*,$id,}" = "$KNOWN" ]; then echo "error: unknown check id: $id" >&2; exit 2; fi
  done
fi

FAILED=0
run() { # id name function
  if [ -n "$ONLY" ] && [ "${ONLY#*,$1,}" = "$ONLY" ]; then return 0; fi
  local out
  out="$($3 2>&1)"
  if [ -z "$out" ]; then
    echo "PASS $1 $2"
  else
    echo "FAIL $1 $2"
    echo "$out" | sed 's/^/  /'
    FAILED=1
  fi
}

run C1  no-maintainer-files            c1
run C2  version-file-single-line       c2
run C3  no-unpinned-npx                c3
run C4  no-floating-cli-version             c4
run C5  frontmatter-declares-tools     c5
run C6  force-has-warning              c6
run C7  purchase-example-sandboxed     c7
run C8  playwright-registry-docs-moved c8
run C9  credentials-section            c9
run C10 cli-version-consistent         c10
run C11 scripts-use-local-cli          c11
run C12 relative-links-resolve         c12
run C13 auth-skill-does-not-deploy     c13
run C14 ci-examples-use-local-cli      c14
run C15 requires-match-local-install   c15
run C16 allowed-tools-read-only        c16
run C17 no-replacement-leftovers       c17
run C18 no-unpinned-install-metadata   c18
run C19 skills-self-contained          c19

exit $FAILED
