#!/usr/bin/env bash
set -euo pipefail
python3 "$(dirname -- "${BASH_SOURCE[0]}")/test-ai-agent.py"
python3 "$(dirname -- "${BASH_SOURCE[0]}")/test-ai-citations.py"
bash "$(dirname -- "${BASH_SOURCE[0]}")/test-ai-menu.sh"
