#!/bin/sh
# Compare rendered service files without installing or starting anything.
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
render() {
  sh scripts/render-collector-service.sh "$1" "$2" >"$tmp/rendered"
}
render /usr/local/bin ""
cmp systemd/collect-apparmor-denials.service "$tmp/rendered"
render /stage/usr/local/bin /stage
cmp systemd/collect-apparmor-denials.service "$tmp/rendered"
render /stage//opt/apparmor/bin /stage/
grep -Fx 'ExecStart=/opt/apparmor/bin/collect-apparmor-denials' "$tmp/rendered"
render /usr/local/local/bin ""
grep -Fx 'ExecStart=/usr/local/local/bin/collect-apparmor-denials' "$tmp/rendered"
if render /stage2/bin /stage; then exit 1; fi
if render /stage/../bin /stage; then exit 1; fi
if render '/opt/%i' ""; then exit 1; fi
