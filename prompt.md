# Dependabot Fix Prompt

Use this prompt with Claude Code to remediate dependabot alerts.

## Prerequisites

1. Ensure you are logged into GitHub CLI:

```bash
gh auth login
```

2. Run the crawler first to generate a fresh `alerts.md`:

```bash
./crawl.sh --thresh medium
```

2. Then paste one of the prompts below into Claude Code.

---

## Fix high and critical alerts

```
can you start to fix @alerts.md only items above high
```

## Fix medium and above

```
can you start to fix @alerts.md only items medium and above
```

## Fix everything

```
can you start to fix @alerts.md
```

---

## What the fix process does

1. **Reads `alerts.md`** and extracts all open alerts at the requested severity threshold
2. **Bumps direct dependencies** in `package.json` when a newer version resolves the alert
3. **Adds/updates pnpm overrides** for transitive dependencies that can't be bumped directly
4. **Removes packages** when a vulnerable dependency is unused or replaceable (e.g. `react-loaders-kit` was replaced with CSS animations)
5. **Runs `pnpm install`** to regenerate the lock file
6. **Type-checks** the project to verify nothing broke
7. **Updates `status.md` incrementally** as you go along (after each fix or major step) to maintain a live progress report

## After fixing

- Review `status.md` for the current state
- Run the crawler again to verify alerts are resolved on GitHub:

```bash
./crawl.sh --thresh high
```

- Commit the changes:

```
/commit
```

## Notes

- Some alerts have no upstream fix (e.g. `ip` CVE-2024-29415). These are tracked in the status file under "Unfixable".
- Aggressive overrides (e.g. forcing `minimatch >=9.0.7` across all transitive deps) can break packages that expect older major versions. If the build fails after a fix pass, check the overrides first.
- The `resolutions` field is for Yarn, `overrides` is for npm, and `pnpm.overrides` is for pnpm. This project uses pnpm, so `pnpm.overrides` is the authoritative section.
