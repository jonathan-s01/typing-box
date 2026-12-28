#!/bin/bash
# Tests for drafts, snippets and Markdown. Builds and runs in a temporary folder.
# Never opens the app or touches your real drafts, snippets or settings.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
swiftc -swift-version 5 Drafts.swift Snippets.swift Markdown.swift tests/main.swift -o "$OUT/tests"
"$OUT/tests" "$OUT"
