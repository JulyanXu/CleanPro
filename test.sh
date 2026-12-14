#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -warnings-as-errors Sources/{Backup,Cleanup,CodexLogin,Index,Library,SafeFile,Sessions}.swift Tests/*.swift -o "$tmp/tests"
CODEX_HOME="$tmp" "$tmp/tests"
