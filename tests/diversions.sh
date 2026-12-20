#!/bin/sh
# Use temporary paths and a private diversion database, never host dpkg.
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export DB="$tmp/db"
cat >"$tmp/divert" <<'SH'
#!/bin/sh
set -eu
case "$1" in
  --listpackage) if [ -f "$DB" ]; then echo "${OWNER:-LOCAL}"; fi ;;
  --truename) cat "$DB" ;;
  --local)
    case "$5" in
      --add)
        if [ "$4" = --rename ]; then mv "$6" "$3"; fi
        echo "$3" >"$DB" ;;
      --remove)
        if [ -f "$3" ]; then mv "$3" "$6"; fi
        rm "$DB" ;;
      *) exit 2 ;;
    esac ;;
  *) exit 2 ;;
esac
SH
chmod 700 "$tmp/divert"
manage() {
  sh scripts/simplex-profile-diversion.sh "$1" "$tmp/profile" "$tmp/backups/orig" "$tmp/divert" false "$2"
}
echo original >"$tmp/profile"
manage add default
echo replacement >"$tmp/profile"
manage add default
if OWNER=other manage remove default; then exit 1; fi
test "$(cat "$tmp/profile")" = replacement
manage remove default
manage remove default
test "$(cat "$tmp/profile")" = original
manage add default
manage remove distro-only
manage remove distro-only
test "$(cat "$tmp/profile")" = original
rm "$tmp/profile"
manage add default
echo replacement >"$tmp/profile"
manage remove default
test ! -e "$tmp/profile"
echo wrong >"$DB"
if manage add default; then exit 1; fi
