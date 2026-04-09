# Dependabot Alert Crawler

A shell script that fetches all Dependabot security alerts from a GitHub repository and generates a detailed Markdown report.

## Prerequisites

- **[GitHub CLI (`gh`)](https://cli.github.com/)** -- install via `brew install gh`
- **[jq](https://jqlang.github.io/jq/)** -- install via `brew install jq`
- **zsh** -- default shell on macOS

### Authentication

```bash
gh auth login -h github.com
```

You need at least `repo` scope. If prompted, select it during login. You can verify with:

```bash
gh auth status
```

## Usage

### Interactive mode

Just run the script with no arguments -- it will prompt you for everything:

```bash
./docs/dependabot/crawl.sh
```

```
GitHub repo [bitsandtea/web3wizz]:      # auto-detected from git remote, press Enter to accept
Output file [docs/dependabot/alerts.md]: # press Enter for default
Severity threshold (low/medium/high/critical) [all]: medium
```

### Non-interactive mode

Pass all options as flags:

```bash
./docs/dependabot/crawl.sh --repo owner/repo --out path/to/output.md --thresh medium
```

### Options

| Flag | Description | Default |
|------|-------------|---------|
| `--repo` | GitHub repo (`owner/repo`) | Detected from `git remote` |
| `--out` | Output Markdown file path | `docs/dependabot/alerts.md` |
| `--thresh` | Minimum severity level | all (no filter) |
| `-h`, `--help` | Show help | |

### Severity threshold

The `--thresh` flag filters alerts to only include the specified severity **and above**:

| Threshold | Includes |
|-----------|----------|
| `low` | low, medium, high, critical |
| `medium` | medium, high, critical |
| `high` | high, critical |
| `critical` | critical only |

## Examples

```bash
# All alerts for current repo
./docs/dependabot/crawl.sh

# Only high and critical, custom output
./docs/dependabot/crawl.sh --thresh high --out reports/security.md

# Different repo entirely
./docs/dependabot/crawl.sh --repo facebook/react --out react-alerts.md --thresh medium
```

## Output

The generated Markdown file includes:

- **Summary table** with counts by status (open / fixed / dismissed)
- **Alerts grouped by status**, each with:
  - Severity, CVSS score, CVE/GHSA ID
  - CWE identifiers
  - Vulnerable version range and first patched version
  - Manifest file path
  - Full advisory description (collapsible)
  - Reference links (collapsible)
