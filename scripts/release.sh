#!/bin/sh
# Builds, signs and publishes a Margin.app release; installed copies update themselves.
#   bun run release
# Needs a clean, committed tree, pushed. The build number is the commit count, so each release
# is newer than the last. It also goes on GitHub's Releases page (tag vX.Y.Z) with its changes. Signing uses the Sparkle key in this Mac's Keychain (account
# "margin"); uploading uses the release token saved there by the server setup.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
server=${MARGIN_SERVER:-https://margin-api.fly.dev}
export MARGIN_SERVER=$server
export MARGIN_GITHUB_CLIENT_ID=${MARGIN_GITHUB_CLIENT_ID:-Ov23lih46hAtRfO5kTd3}

if [ -n "$(git -C "$root" status --porcelain)" ]; then
  echo "commit your changes first: a release is built from what's committed" >&2
  exit 1
fi
# Each release is tagged on GitHub at the commit it was built from, so that commit has to be there.
git -C "$root" fetch -q origin
if [ -z "$(git -C "$root" branch -r --contains HEAD)" ]; then
  echo "push first: the GitHub release is tagged at this commit" >&2
  exit 1
fi
# Every string in the app translated, and the catalog in step with the code, so a release
# never goes out half in English.
if ! "$root/scripts/strings.sh"; then
  echo "translate the missing strings first (bun run strings lists them), then commit" >&2
  exit 1
fi
if [ -n "$(git -C "$root" status --porcelain)" ]; then
  echo "the string catalog was behind the code: translate what's new, commit apps/mac/Resources/Localizable.xcstrings" >&2
  exit 1
fi
export MARGIN_BUILD=$(git -C "$root" rev-list --count HEAD)
export MARGIN_VERSION=0.1.$MARGIN_BUILD
# What's New inside the app: this release's changes and the 14 before, from the release tags.
git -C "$root" fetch -q origin --tags
mkdir -p "$root/apps/mac/build"
export MARGIN_NOTES="$root/apps/mac/build/ReleaseNotes.json"
(cd "$root" && bun scripts/release-notes.ts "$MARGIN_VERSION" "$MARGIN_BUILD") > "$MARGIN_NOTES"

zip=$("$root/scripts/package.sh")
signature=$("$root/apps/mac/.build/artifacts/sparkle/Sparkle/bin/sign_update" --account margin -p "$zip")

# The token goes to curl in a private file, not on the command line.
headers=$(mktemp)
trap 'rm -f "$headers"' EXIT
chmod 600 "$headers"
printf 'authorization: Bearer %s\n' "$(security find-generic-password -s margin-release -a release-token -w)" > "$headers"
curl -fsS -X POST "$server/updates/releases" -H @"$headers" \
  -H "x-release-version: $MARGIN_VERSION" -H "x-release-build: $MARGIN_BUILD" \
  -H "x-release-signature: $signature" -H "x-release-min-system: 26.0" \
  -H "content-type: application/zip" --data-binary @"$zip"
echo
curl -fsS -X POST "$server/updates/releases/$MARGIN_BUILD/dmg" -H @"$headers" \
  -H "content-type: application/x-apple-diskimage" --data-binary @"$root/apps/mac/build/Margin.dmg"
echo

# The same build on GitHub's Releases page, tagged vX.Y.Z, with what changed since the last one
# (the commits' own subjects; merges left out).
previous=$(gh release view --json tagName -q .tagName 2>/dev/null || true)
if [ -n "$previous" ]; then
  git -C "$root" fetch -q origin tag "$previous"
  changes=$(git -C "$root" log --no-merges --format='- %s' "$previous..HEAD")
else
  changes=$(git -C "$root" log --no-merges --format='- %s' -n 20)
fi
build="$root/apps/mac/build"
cp "$zip" "$build/Margin-$MARGIN_VERSION.zip"
cp "$build/Margin.dmg" "$build/Margin-$MARGIN_VERSION.dmg"
gh release create "v$MARGIN_VERSION" --target "$(git -C "$root" rev-parse HEAD)" \
  --title "Margin $MARGIN_VERSION" --notes "$(printf '%s — %s\n\n%s\n' "$MARGIN_VERSION" "$(date '+%b %-d, %Y')" "${changes:-- Maintenance}")" \
  "$build/Margin-$MARGIN_VERSION.zip" "$build/Margin-$MARGIN_VERSION.dmg"
echo "released Margin $MARGIN_VERSION (build $MARGIN_BUILD): $server/download"
