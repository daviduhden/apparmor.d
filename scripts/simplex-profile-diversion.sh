# Manage one default or optional AppArmor diversion.
# Invoked by the Makefile with sh.
set -eu
action=$1
src=$2
dst=$3
divert=$4
query=$5
mode=${6:-optional}
case "$mode" in
  default|optional|distro-only) ;;
  *) exit 2 ;;
esac
case "$action" in
  add|remove) ;;
  *) exit 2 ;;
esac

owner=$("$divert" --listpackage "$src")
if [ -n "$owner" ]; then
  target=$("$divert" --truename "$src")
  if [ "$owner" != LOCAL ] || [ "$target" != "$dst" ]; then
    echo "==> Conflicting diversion for $src ($owner, $target)" >&2
    exit 1
  fi
  if [ "$action" = remove ]; then
    echo "==> Restoring Debian profile $src from $dst"
    # system_tor has no replacement in this project.
    if [ "$mode" != distro-only ]; then rm -f -- "$src"; fi
    "$divert" --local --divert "$dst" --rename --remove "$src"
  else
    echo "==> Diversion already present: $src -> $dst"
  fi
  exit 0
fi

# Default paths always have a diversion after a successful install,
# even when there was no original file. Without one we cannot claim
# ownership, especially after an earlier uninstall restored the file.
if [ "$mode" != optional ]; then
  if [ "$action" = remove ]; then
    echo "==> Preserving undiverted path $src"
    exit 0
  fi
  mkdir -p -- "${dst%/*}"
  rename=--no-rename
  if [ -e "$src" ] || [ -L "$src" ]; then rename=--rename; fi
  "$divert" --local --divert "$dst" "$rename" --add "$src"
  exit 0
fi

if "$query" --search "$src" >/dev/null 2>&1; then
  if [ "$action" = remove ]; then
    echo "==> Preserving Debian profile $src"
    exit 0
  fi
  echo "==> Diverting Debian profile $src -> $dst"
  mkdir -p -- "${dst%/*}"
  "$divert" --local --divert "$dst" --rename --add "$src"
else
  status=$?
  if [ "$status" -ne 1 ]; then echo "==> Package lookup failed for $src (exit $status)" >&2; exit "$status"; fi
  if [ "$action" = remove ]; then
    echo "==> Removing $src"
    rm -f -- "$src"
  fi
fi
