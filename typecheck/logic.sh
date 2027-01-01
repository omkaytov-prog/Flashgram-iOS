#!/bin/bash
cd "$(dirname "$0")"; set -e; mkdir -p lib; L=""
for m in SwiftSignalKit Postbox TelegramCore; do swiftc -swift-version 5 -emit-library -emit-module -emit-module-path lib/$m.swiftmodule -module-name $m -parse-as-library -I lib -L lib $L $m/*.swift -o lib/lib$m.so 2>&1 | grep error || true; L="$L -l$m"; done
swiftc -swift-version 5 -I lib -L lib $L logic/*.swift -o lib/logic 2>&1 | grep error || true
LD_LIBRARY_PATH=lib TZ=UTC ./lib/logic
