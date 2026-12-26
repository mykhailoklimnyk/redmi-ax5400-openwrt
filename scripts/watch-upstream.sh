#!/bin/bash
# Compare the pinned sources with what is upstream now. Prints a short report;
# exit code 10 means "something changed that a human should look at".
# Needs the GitHub CLI (gh) with a token in GH_TOKEN.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
. "$ROOT/sources.env"
changed=0

# gh prints the error body on stdout when a request fails, so take the output only on success.
api() {
	local out
	out="$(gh api "$@" 2>/dev/null)" || return 1
	printf '%s\n' "$out"
}

# The NSS source publishes tags, not releases: use the latest release if there is one,
# otherwise the highest tag name (the names start with a date).
nss_slug="$(echo "$NSS_REPO" | sed -E 's#https://github.com/##; s#\.git$##')"
latest_tag="$(api "repos/$nss_slug/releases/latest" --jq .tag_name || true)"
[ -n "$latest_tag" ] || latest_tag="$(api "repos/$nss_slug/tags?per_page=100" --jq '.[].name' | sort -V | tail -n 1 || true)"
if [ -z "$latest_tag" ]; then
	echo "- NSS source: could not read its releases or tags (pinned \`$NSS_TAG\`)."
elif [ "$latest_tag" != "$NSS_TAG" ]; then
	echo "- NSS source has a new release: \`$latest_tag\` (pinned: \`$NSS_TAG\`). Review the changes, then update \`sources.env\`."
	changed=1
else
	echo "- NSS source: no new release (pinned \`$NSS_TAG\`)."
fi

for pr in $WATCH_PRS; do
	state="$(api "repos/openwrt/openwrt/pulls/$pr" --jq 'if .merged then "merged" else .state end' || echo unknown)"
	case "$state" in
	open) echo "- openwrt PR #$pr: still open, the patch stays." ;;
	merged) echo "- openwrt PR #$pr was **merged**: the carried patch can be dropped once the source includes it."; changed=1 ;;
	unknown) echo "- openwrt PR #$pr: could not read its state." ;;
	*) echo "- openwrt PR #$pr is now **$state**: check what replaced it."; changed=1 ;;
	esac
done

off_slug="$(echo "$OFFICIAL_REPO" | sed -E 's#https://github.com/##; s#\.git$##')"
head="$(api "repos/$off_slug/commits/$OFFICIAL_REF" --jq '.sha[0:12] + " " + .commit.committer.date' || echo unknown)"
echo "- OpenWrt \`$OFFICIAL_REF\` is at $head (the monthly build takes whatever is current)."

[ "$changed" = 0 ] || exit 10
