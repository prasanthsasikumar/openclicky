#!/usr/bin/env bash
# Keeps the Mac update feed alive. The Mac app's SUFeedURL is
# releases/latest/download/appcast.xml and the Homebrew tap bumps from the latest release, so
# GitHub's "latest" must always be a release that carries appcast.xml (a Mac release). A
# Windows-only or Linux-only release that became latest broke every Mac's "Check for Updates"
# (v0.13.1, 2026-11-27 to 2026-11-30).
#
#   scripts/keep-mac-latest.sh          # repair: point latest back at the newest Mac release
#   scripts/keep-mac-latest.sh --check  # only report; exit 1 when the feed is broken
#
# Exits 0 when the feed is fine (or was repaired), 1 when it is broken and was not repaired.
set -euo pipefail

REPO="${GITHUB_REPOSITORY:-prasanthsasikumar/openclicky}"
CHECK_ONLY=false
[[ "${1:-}" == "--check" ]] && CHECK_ONLY=true
FEED="https://github.com/$REPO/releases/latest/download/appcast.xml"

feed_ok() { [[ "$(curl -sSL -o /dev/null -w '%{http_code}' "$FEED")" == "200" ]]; }

LATEST="$(gh api "repos/$REPO/releases/latest" -q .tag_name 2>/dev/null || true)"
if feed_ok; then
  echo "Mac feed OK: latest is ${LATEST:-?} and has appcast.xml"
  exit 0
fi

# Newest published, non-prerelease release that carries appcast.xml.
MAC_TAG="$(gh api "repos/$REPO/releases?per_page=50" \
  -q '[.[] | select(.draft|not) | select(.prerelease|not) | select(any(.assets[]; .name=="appcast.xml"))] | sort_by(.published_at) | last | .tag_name')"

echo "::error::Mac update feed is broken: latest release is '${LATEST:-none}' and has no appcast.xml ($FEED)." >&2
if [[ -z "$MAC_TAG" || "$MAC_TAG" == "null" ]]; then
  echo "::error::No release with appcast.xml found; nothing to repair with." >&2
  exit 1
fi
if $CHECK_ONLY; then
  echo "Fix: gh release edit $MAC_TAG --latest --repo $REPO" >&2
  exit 1
fi

gh release edit "$MAC_TAG" --latest --repo "$REPO" >/dev/null
for _ in 1 2 3 4 5 6; do feed_ok && break; sleep 10; done
if feed_ok; then
  echo "::warning::Repaired: $MAC_TAG is latest again (was ${LATEST:-none}); the Mac feed answers 200."
  exit 0
fi
echo "::error::Set $MAC_TAG as latest but the feed still does not answer 200." >&2
exit 1
