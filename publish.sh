#!/bin/bash
# Uploads your changes and gives them a new version number, so phones pick them up.
#   bash publish.sh "What changed"
set -euo pipefail
cd "$(dirname "$0")"
[ -n "$(git status --porcelain)" ] || { echo "Nothing has changed since the last upload."; exit 0; }
OLD=$(sed -n "s/.*keytrue-\([0-9][0-9]*\)'.*/\1/p" sw.js | head -1)
LAST=$(git show HEAD:sw.js | sed -n "s/.*keytrue-\([0-9][0-9]*\)'.*/\1/p" | head -1)
NEW=$OLD
if [ "$OLD" -le "$LAST" ]; then NEW=$((LAST + 1)); fi
DAY=$(LC_ALL=C date "+%d %b %Y" | sed 's/^0//')
sed -i.bak "s/keytrue-[0-9][0-9]*'/keytrue-$NEW'/" sw.js
sed -i.bak "s/^const VERSION = [0-9]*, RELEASED = '[^']*'/const VERSION = $NEW, RELEASED = '$DAY'/" app.js
rm -f sw.js.bak app.js.bak
grep -q "^const VERSION = $NEW," app.js && grep -q "keytrue-$NEW'" sw.js || { echo "The version number could not be set. Nothing was uploaded."; exit 1; }
git add -A
git commit -m "Version $NEW: ${1:-Update KeyTrue}"
git push
echo "Uploaded version $NEW. It reaches the website in a few minutes."
