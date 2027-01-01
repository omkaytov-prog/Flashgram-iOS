#!/bin/bash
# push the check and print its findings
cd "$(dirname "$0")"; git add -A; git -c user.name=omkaytov-prog -c user.email=omkaytov-prog@users.noreply.github.com commit -qm "Type check update

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"; git push -q origin typecheck 2>/dev/null; sha=$(git rev-parse HEAD)
for i in $(seq 20); do id=$(gh run list -b typecheck --limit 1 --json databaseId,headSha -q '.[]|select(.headSha=="'$sha'")|.databaseId'); [ -n "$id" ] && break; sleep 2; done
for i in $(seq 40); do [ "$(gh run view $id --json status -q .status)" = completed ] && break; sleep 3; done
gh run view $id --log | sed 's/^[^\t]*\t[^\t]*\t[0-9T:.Z-]* //' | sed -n '/Swift version/,/Process completed\|Post job cleanup/p' | cut -c1-300 | grep -v '^ *| *[|`]' | head -120
