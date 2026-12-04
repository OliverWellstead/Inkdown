#!/usr/bin/env bash
# Validate the in-repo wiki: generated version table, links, anchors and navigation.
set -euo pipefail
cd "$(dirname "$0")/../.."

python3 wiki/scripts/refresh-status.py --check
python3 wiki/scripts/check-links.py
