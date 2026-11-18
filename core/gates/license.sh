#!/bin/sh
# Gate: license. A LICENSE file must exist.
for f in LICENSE LICENSE.md LICENSE.txt COPYING; do [ -f "$f" ] && { echo "$f present"; exit 0; }; done
echo "no LICENSE file"; exit 1
