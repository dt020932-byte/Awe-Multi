#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
set -eu
cd "$(dirname "$0")/.."
core=Packages/AweCore/Sources/AweCore
tmp=$(mktemp -d)
trap 'rm -f "$tmp/tests"; rmdir "$tmp"' EXIT
set --
if [ "$(uname -s)" = Linux ] && command -v ld.bfd >/dev/null; then set -- -use-ld=bfd; fi
swiftc -swift-version 5 "$@" "$core/Login/AccountBook.swift" "$core/Message/DYIMMessage.swift" scripts/AccountChatTests.swift -o "$tmp/tests"
"$tmp/tests"
node scripts/test-message-pages.mjs
