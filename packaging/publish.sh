#!/bin/bash
# Adds the installers in a folder to a GitHub release, creating it if needed.
# Usage: publish.sh <tag> <folder>
set -euo pipefail
export GH_REPO=$GITHUB_REPOSITORY
notes=$(dirname "$0")/release-notes.md
if ! gh release view "$1" >/dev/null 2>&1; then
  # The installer jobs may race here; losing is fine as long as it exists.
  gh release create "$1" --verify-tag --title "Whisper Subtitles $1" --notes-file "$notes" || gh release view "$1" >/dev/null
fi
if [ -z "$(gh release view "$1" --json body --jq .body)" ]; then
  gh release edit "$1" --notes-file "$notes"
fi
gh release upload "$1" "$2"/* --clobber
