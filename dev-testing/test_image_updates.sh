#!/bin/bash
# =============================================================================
# Pinned image update path tests (Bash)
# =============================================================================
# The images are pinned (VERSIONS.md), so nothing updates them by itself.
# Dependabot is the update path: it proposes a PR for each newer pinned tag.
#
# Acceptance criteria tested here:
#   1. .github/dependabot.yml exists, version 2
#   2. It watches the docker-compose ecosystem at the repository root, on a schedule
#   3. Every compose file's linuxserver/plex tag matches the VERSIONS.md row
#
# Usage:
#   ./dev-testing/test_image_updates.sh
#
# Exit Codes:
#   0 - All tests passed
#   1 - One or more tests failed
# =============================================================================

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DEPENDABOT_FILE="${PROJECT_ROOT}/.github/dependabot.yml"
VERSIONS_FILE="${PROJECT_ROOT}/VERSIONS.md"
COMPOSE_FILES=(docker-compose-unified.yml docker-compose-nas.yml)

failures=0
pass() { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1"; failures=$((failures + 1)); }

if [[ -f "$DEPENDABOT_FILE" ]]; then
    pass "dependabot.yml exists"
else
    fail "dependabot.yml exists (${DEPENDABOT_FILE})"
fi

if grep -Eq '^version:[[:space:]]*2[[:space:]]*$' "$DEPENDABOT_FILE" 2>/dev/null; then
    pass "dependabot.yml is version 2"
else
    fail "dependabot.yml is version 2"
fi

if grep -Eq 'package-ecosystem:[[:space:]]*"?docker-compose"?' "$DEPENDABOT_FILE" 2>/dev/null \
    && grep -Eq 'directory:[[:space:]]*"?/"?[[:space:]]*$' "$DEPENDABOT_FILE" 2>/dev/null \
    && grep -Eq 'interval:[[:space:]]*"?(daily|weekly|monthly)"?' "$DEPENDABOT_FILE" 2>/dev/null; then
    pass "dependabot watches docker-compose at the root on a schedule"
else
    fail "dependabot watches docker-compose at the root on a schedule"
fi

versions_tag="$(grep -E '^\| Plex Media Server \|' "$VERSIONS_FILE" | sed -E 's/.*`linuxserver\/plex` \| `([^`]+)`.*/\1/')"
for f in "${COMPOSE_FILES[@]}"; do
    tag="$(grep -E '^[[:space:]]*image:[[:space:]]*linuxserver/plex:' "${PROJECT_ROOT}/${f}" | sed -E 's/.*linuxserver\/plex:([^[:space:]]+).*/\1/')"
    if [[ -n "$tag" && "$tag" == "$versions_tag" ]]; then
        pass "${f} Plex tag matches VERSIONS.md (${tag})"
    else
        fail "${f} Plex tag '${tag}' matches VERSIONS.md '${versions_tag}'"
    fi
done

if (( failures > 0 )); then
    printf '%d failed\n' "$failures"
    exit 1
fi
printf 'all passed\n'
