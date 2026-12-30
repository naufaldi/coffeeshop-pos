#!/system/bin/sh
# One HTTP POST from inside the Android emulator (session.sh pushes this
# plus a capability file and a JSON body to /sdcard/foreign-check, runs it
# via adb shell, then deletes that directory).
#
#   device_http.sh <capability-file> <body-file> <url> <status-out> <body-out>
#
# The capability is read only from its file, into a request config/header
# that is never printed; stdout stays silent. The status file receives
# the numeric HTTP status and the body file the response body, so the
# runner can record the server's answer without ever seeing the request.
# curl is preferred; toybox nc is the fallback on images without it.

cap=$1
body=$2
url=$3
status_out=$4
body_out=$5
dir=${body%/*}

if command -v curl >/dev/null 2>&1; then
  conf="$dir/.curl-conf.$$"
  printf 'header = "Authorization: Bearer %s"\nheader = "Content-Type: application/json"\n' "$(cat "$cap")" > "$conf"
  code=$(curl -sS -m 20 -o "$body_out" -w '%{http_code}' -K "$conf" -X POST --data-binary "@$body" "$url" 2>/dev/null) || code=000
  printf '%s' "${code:-000}" > "$status_out"
  rm -f "$conf"
  exit 0
fi

if command -v nc >/dev/null 2>&1; then
  path=$(printf '%s' "$url" | sed 's|^[a-z]*://[^/]*||')
  hostport=$(printf '%s' "$url" | sed 's|^[a-z]*://||' | cut -d/ -f1)
  host=$(printf '%s' "$hostport" | cut -d: -f1)
  port=$(printf '%s' "$hostport" | cut -d: -f2)
  len=$(wc -c < "$body" | tr -d ' ')
  req="$dir/.req.$$"
  resp="$dir/.resp.$$"
  {
    printf 'POST %s HTTP/1.1\r\n' "$path"
    printf 'Host: %s\r\n' "$hostport"
    printf 'Authorization: Bearer %s\r\n' "$(cat "$cap")"
    printf 'Content-Type: application/json\r\n'
    printf 'Content-Length: %s\r\n' "$len"
    printf 'Connection: close\r\n\r\n'
    cat "$body"
  } > "$req"
  nc -w 20 "$host" "$port" < "$req" > "$resp" 2>/dev/null || true
  rm -f "$req"
  code=$(head -n 1 "$resp" | awk '{print $2}' | tr -d '\r')
  printf '%s' "${code:-000}" > "$status_out"
  tr -d '\r' < "$resp" | sed '1,/^$/d' > "$body_out"
  rm -f "$resp"
  exit 0
fi

printf '000' > "$status_out"
printf '{"error":"no_http_tool_on_device"}' > "$body_out"
