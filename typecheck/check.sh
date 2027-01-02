#!/bin/bash
# Type-checks the Flashgram sources against small stand-ins for Telegram's modules: minutes instead of a whole build.
cd "$(dirname "$0")"; mkdir -p out; rc=0
m() { n=$1; shift; echo "== $n"; swiftc -swift-version 5 -emit-module -emit-module-path out/$n.swiftmodule -module-name $n -I out "$@" -parse-as-library 2>&1 | grep -E "error|warning: (var|imm|unused|will|init|result)" | sort -u | head -60; [ "${PIPESTATUS[0]}" = 0 ] || rc=1; }
swift --version
m UIKit UIKit/*.swift
m SwiftSignalKit SwiftSignalKit/*.swift
m Postbox Postbox/*.swift
m TelegramCore TelegramCore/*.swift
for x in CryptoKit Security AppBundle LocalizedPeerData Display TelegramPresentationData AccountContext ItemListUI PresentationDataUtils PromptUI WalletContext QrCodeUI; do e=""; [ -d extra/$x ] && e="extra/$x/*.swift"; m $x UI/$x.swift $e; done
echo "== Flashgram screens"
swiftc -swift-version 5 -typecheck -module-name ChatListUI -I out real/*.swift 2>&1 | grep -E "error|warning" | sort -u | head -80
[ "${PIPESTATUS[0]}" = 0 ] || rc=1
echo "== warnings in TelegramCore"; swiftc -swift-version 5 -typecheck -module-name TelegramCore -I out TelegramCore/*.swift 2>&1 | grep -E "warning|error" | grep FlashgramLocal | sort -u
echo "== syntax of every changed Telegram file"; mkdir -p out/p; for f in parse/*.txt; do cp $f out/p/$(basename $f .txt).swift; done; ls out/p | wc -l
swiftc -swift-version 5 -parse out/p/*.swift 2>&1 | grep -E "error" | sort -u | head -40; [ "${PIPESTATUS[0]}" = 0 ] || rc=1
echo "== canary, must fail"; swiftc -swift-version 5 -typecheck -I out canary/c.swift 2>&1 | grep -E "error|warning" | sort -u; swiftc -typecheck canary/w.swift 2>&1 | grep warning | sort -u; echo "RESULT rc=$rc"
exit $rc
