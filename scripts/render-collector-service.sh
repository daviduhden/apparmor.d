#!/bin/sh
# Render the runtime path without the packaging root. Do not copy
# arbitrary unit directives or systemd specifiers from a build path.
set -eu
dir=$1
root=${2%/}
case "$dir" in
  "$root"/*) dir=${dir#"$root"} ;;
  *) echo "BINDIR must be an absolute path under DESTDIR" >&2; exit 1 ;;
esac
while [ "${dir#//}" != "$dir" ]; do dir=${dir#/}; done
case "$dir/" in
  *[!A-Za-z0-9_./+-]*|*/../*|*/./*)
    echo "Unsupported collector runtime directory: $dir" >&2
    exit 1 ;;
esac
awk -v path="${dir%/}/collect-apparmor-denials" '
  /^ExecStart=/ { print "ExecStart=" path; count++; next }
  { print }
  END { if (count != 1) exit 1 }
' systemd/collect-apparmor-denials.service
