#!/usr/bin/env zsh
# Crawls Dependabot alerts for a GitHub repo and writes a detailed markdown report.
# Can be used with flags (non-interactive) or without (interactive prompts).
# Requires: gh (GitHub CLI), jq

set -euo pipefail

REPO=""
OUT=""
THRESH=""

# --- Requirements check ---
for cmd in gh jq; do
  if ! command -v "$cmd" &> /dev/null; then
    echo "Error: '$cmd' is not installed. Please install it first." >&2
    exit 1
  fi
done

if ! gh auth status &> /dev/null; then
  echo "Error: Not logged into GitHub CLI. Please run 'gh auth login'." >&2
  exit 1
fi

# --- Parse args ---
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)
      REPO="$2"
      shift 2
      ;;
    --out)
      OUT="$2"
      shift 2
      ;;
    --thresh)
      THRESH=$(echo "$2" | tr '[:upper:]' '[:lower:]')
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--repo owner/repo] [--out path.md] [--thresh low|medium|high|critical]"
      echo ""
      echo "Options:"
      echo "  --repo    GitHub repo in owner/repo format"
      echo "  --out     Output markdown file path"
      echo "  --thresh  Minimum severity: low, medium, high, critical"
      echo ""
      echo "If --repo or --out are omitted, you'll be prompted interactively."
      exit 0
      ;;
    *)
      echo "Unknown option: $1 (use --help for usage)"
      exit 1
      ;;
  esac
done

# --- Interactive prompts for missing values (only if stdin is a terminal) ---
is_interactive() { [ -t 0 ]; }

if [ -z "$REPO" ]; then
  default_repo=$(git remote get-url origin 2>/dev/null | sed -E 's#.*github\.com[:/]([^/]+/[^/.]+)(\.git)?$#\1#' || true)
  if is_interactive; then
    if [ -n "$default_repo" ]; then
      printf "GitHub repo [%s]: " "$default_repo"
      read -r REPO
      [ -z "$REPO" ] && REPO="$default_repo"
    else
      printf "GitHub repo (owner/repo): "
      read -r REPO
    fi
  else
    REPO="$default_repo"
  fi
  if [ -z "$REPO" ]; then
    echo "Error: repo is required. Use --repo owner/repo"
    exit 1
  fi
fi

if [ -z "$OUT" ]; then
  default_out="alerts.md"
  if is_interactive; then
    printf "Output file [%s]: " "$default_out"
    read -r OUT
  fi
  [ -z "$OUT" ] && OUT="$default_out"
fi

if [ -z "$THRESH" ]; then
  if is_interactive; then
    printf "Severity threshold (low/medium/high/critical) [all]: "
    read -r THRESH
    THRESH=$(echo "$THRESH" | tr '[:upper:]' '[:lower:]')
  fi
fi

# Create output directory if needed
mkdir -p "$(dirname "$OUT")"

# --- Severity ranking ---
sev_rank() {
  local val=$(echo "$1" | tr '[:upper:]' '[:lower:]')
  case "$val" in
    critical) echo 4 ;;
    high)     echo 3 ;;
    medium)   echo 2 ;;
    low)      echo 1 ;;
    *)        echo 0 ;;
  esac
}

if [ -n "$THRESH" ]; then
  MIN_RANK=$(sev_rank "$THRESH")
  if [ "$MIN_RANK" -eq 0 ]; then
    echo "Invalid threshold: $THRESH (must be low, medium, high, or critical)"
    exit 1
  fi
  echo "Severity threshold: $THRESH and above"
else
  MIN_RANK=0
fi

echo "Fetching Dependabot alerts for $REPO ..."

# Fetch all alerts into a temp file (avoids shell variable control-char corruption)
TMPRAW=$(mktemp)
TMPALERTS=$(mktemp)
trap 'rm -f "$TMPRAW" "$TMPALERTS"' EXIT

gh api "repos/$REPO/dependabot/alerts?per_page=100" \
  --paginate \
  -H "Accept: application/vnd.github+json" > "$TMPRAW" || {
    echo "Error fetching alerts. Make sure 'gh auth login' is done and you have access to $REPO."
    exit 1
  }

# gh --paginate concatenates JSON arrays; -s merges them into one
jq -s 'add' "$TMPRAW" > "$TMPALERTS"

total_fetched=$(jq 'length' "$TMPALERTS")
echo "Fetched $total_fetched total alerts."

# Apply severity filter if threshold is set
if [ "$MIN_RANK" -gt 0 ]; then
  jq --argjson min "$MIN_RANK" '
    [.[] | select(
      (if (.security_advisory.severity // "unknown" | ascii_downcase) == "critical" then 4
       elif (.security_advisory.severity // "unknown" | ascii_downcase) == "high" then 3
       elif (.security_advisory.severity // "unknown" | ascii_downcase) == "medium" then 2
       elif (.security_advisory.severity // "unknown" | ascii_downcase) == "low" then 1
       else 0 end) >= $min
    )]
  ' "$TMPALERTS" > "${TMPALERTS}.tmp" && mv "${TMPALERTS}.tmp" "$TMPALERTS"
fi

total=$(jq 'length' "$TMPALERTS")
open=$(jq '[.[] | select(.state == "open")] | length' "$TMPALERTS")
fixed=$(jq '[.[] | select(.state == "fixed")] | length' "$TMPALERTS")
dismissed=$(jq '[.[] | select(.state == "dismissed")] | length' "$TMPALERTS")

date_now=$(date -u +"%Y-%m-%d %H:%M UTC")

thresh_label=""
if [ -n "$THRESH" ]; then
  thresh_label=" (threshold: **$THRESH** and above)"
fi

echo "After filtering: $total alerts ($open open, $fixed fixed, $dismissed dismissed)"

# --- Write markdown ---
{
cat <<HEADER
# Dependabot Alerts — $REPO

> Auto-generated on **$date_now** by \`crawl.sh\`$thresh_label

## Summary

| Status | Count |
|--------|------:|
| Open | $open |
| Fixed | $fixed |
| Dismissed | $dismissed |
| **Total** | **$total** |

---

HEADER

# Emit each alert grouped by state
for state in open dismissed fixed; do
  state_upper=$(echo "$state" | awk '{print toupper(substr($0,1,1)) tolower(substr($0,2))}')
  count=$(jq "[.[] | select(.state == \"$state\")] | length" "$TMPALERTS")
  echo "## $state_upper ($count)"
  echo ""

  if [ "$count" -eq 0 ]; then
    echo "_None._"
    echo ""
    continue
  fi

  jq -c ".[] | select(.state == \"$state\")" "$TMPALERTS" | while IFS= read -r alert; do
    number=$(printf '%s' "$alert"       | jq -r '.number')
    pkg=$(printf '%s' "$alert"          | jq -r '.security_vulnerability.package.name // "unknown"')
    ecosystem=$(printf '%s' "$alert"    | jq -r '.security_vulnerability.package.ecosystem // "unknown"')
    severity=$(printf '%s' "$alert"     | jq -r '.security_advisory.severity // "unknown"')
    cvss=$(printf '%s' "$alert"         | jq -r '.security_advisory.cvss.score // "n/a"')
    cve=$(printf '%s' "$alert"          | jq -r '(.security_advisory.cve_id // .security_advisory.ghsa_id) // "n/a"')
    summary=$(printf '%s' "$alert"      | jq -r '.security_advisory.summary // "No summary"')
    description=$(printf '%s' "$alert"  | jq -r '.security_advisory.description // ""' | head -20)
    vuln_range=$(printf '%s' "$alert"   | jq -r '.security_vulnerability.vulnerable_version_range // "n/a"')
    first_patched=$(printf '%s' "$alert"| jq -r '.security_vulnerability.first_patched_version.identifier // "no fix yet"')
    created=$(printf '%s' "$alert"      | jq -r '.created_at // ""' | cut -dT -f1)
    html_url=$(printf '%s' "$alert"     | jq -r '.html_url // ""')
    manifest=$(printf '%s' "$alert"     | jq -r '.dependency.manifest_path // "n/a"')

    # CWEs
    cwes=$(printf '%s' "$alert" | jq -r '[.security_advisory.cwes[]?.cwe_id] | join(", ")' 2>/dev/null)
    [ -z "$cwes" ] && cwes="n/a"

    # References
    refs=$(printf '%s' "$alert" | jq -r '[.security_advisory.references[]?.url] | join("\n")' 2>/dev/null)

    cat <<ALERT
### #$number — $pkg ($ecosystem)

| Field | Value |
|-------|-------|
| Severity | **$severity** |
| CVSS | $cvss |
| CVE / GHSA | \`$cve\` |
| CWEs | $cwes |
| Vulnerable range | \`$vuln_range\` |
| First patched | \`$first_patched\` |
| Manifest | \`$manifest\` |
| Created | $created |
| URL | $html_url |

**Summary:** $summary

ALERT

    if [ -n "$description" ]; then
      echo "<details><summary>Full description</summary>"
      echo ""
      echo "$description"
      echo ""
      echo "</details>"
      echo ""
    fi

    if [ -n "$refs" ]; then
      echo "<details><summary>References</summary>"
      echo ""
      echo "$refs" | while IFS= read -r ref; do
        [ -n "$ref" ] && echo "- $ref"
      done
      echo ""
      echo "</details>"
      echo ""
    fi

    echo "---"
    echo ""
  done
done

} > "$OUT"

echo "Done — wrote $total alerts to $OUT"
