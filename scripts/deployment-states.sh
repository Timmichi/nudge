#!/usr/bin/env bash
# Prints every state a GitHub deployment record has had, newest first, one per line (none if it has no status yet).
# Newest means the highest status id: created_at has one-second resolution, and a deploy that fails fast posts
# in_progress and failure in the same second (deployment 8250988373), so ordering by time can read it as unfinished.
# Usage (GH_TOKEN and GITHUB_REPOSITORY set): scripts/deployment-states.sh <deployment id>
set -euo pipefail

statuses=$(gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/deployments/${1:?usage: deployment-states.sh <id>}/statuses")
jq -r 'add // [] | sort_by(.id) | reverse | .[].state' <<<"$statuses"
