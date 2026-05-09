#!/bin/bash

set -euo pipefail

EDGEONE_FILE_PATH=${1:-/etc/nginx/edgeone}
EDGEONE_API_URL="https://api.edgeone.ai/ips"

BODY_FILE=$(mktemp)
NORMALIZED_FILE=$(mktemp)
CONFIG_FILE=$(mktemp)

cleanup() {
    rm -f "$BODY_FILE" "$NORMALIZED_FILE" "$CONFIG_FILE"
}

trap cleanup EXIT

validate_ip_list() {
    awk '
        BEGIN { count = 0 }
        /^[[:space:]]*$/ { next }
        /^[0-9]{1,3}(\.[0-9]{1,3}){3}\/[0-9]{1,2}$/ { count++; next }
        /^[0-9A-Fa-f:]+\/[0-9]{1,3}$/ { count++; next }
        { exit 1 }
        END { exit(count == 0) }
    ' "$1"
}

HTTP_STATUS=$(curl -sS -L -o "$BODY_FILE" -w "%{http_code}" "$EDGEONE_API_URL")

if [ "$HTTP_STATUS" != "200" ]; then
    echo "Failed to fetch $EDGEONE_API_URL: HTTP $HTTP_STATUS" >&2
    exit 1
fi

tr -d '\r' < "$BODY_FILE" > "$NORMALIZED_FILE"

if ! validate_ip_list "$NORMALIZED_FILE"; then
    echo "Invalid or empty response from $EDGEONE_API_URL" >&2
    exit 1
fi

{
    echo "#EdgeOne"
    echo
    while IFS= read -r ip; do
        [ -n "$ip" ] || continue
        echo "set_real_ip_from $ip;"
    done < "$NORMALIZED_FILE"
    echo
    echo "real_ip_header EO-Connecting-IP;"
} > "$CONFIG_FILE"

mv "$CONFIG_FILE" "$EDGEONE_FILE_PATH"

# test configuration and reload nginx
nginx -t && systemctl reload nginx
