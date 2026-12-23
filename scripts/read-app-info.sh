#!/bin/bash
set -euo pipefail

if [[ $# != 3 || ( $3 != raw && $3 != json ) ]]; then
    echo "Usage: $0 <path.app> <keypath> raw|json" >&2
    exit 2
fi

# Give plutil only a read-only stream, never the installed file's path.
exec /usr/bin/plutil -extract "$2" "$3" -o - - < "$1/Contents/Info.plist"
