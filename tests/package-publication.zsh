#!/bin/zsh
# Smoke-test only the filesystem transaction. No Xcode or real apps needed.
set -euo pipefail
publish="${0:A:h:h}/scripts/publish-package.zsh"
root="$(mktemp -d "${TMPDIR:-/tmp}/package-test.XXXXXX")"
trap 'rm -rf "$root"' EXIT
dist="$root/output with spaces"
stage="$dist/.incoming.123456"
zip=FocusThread-macOS.zip
dmg=FocusThread.dmg
manifest=SHA256SUMS.txt
mkdir -p "$stage" "$root/bin" "$dist/FocusThread.app"
echo legacy > "$dist/FocusThread.app/marker"
echo old-zip > "$dist/$zip"
echo old-dmg > "$dist/$dmg"
echo old-sums > "$dist/$manifest"
echo new-zip > "$stage/$zip"
echo new-dmg > "$stage/$dmg"

check_previous() {
  [[ "$(<"$dist/$zip")" == old-zip && "$(<"$dist/$dmg")" == old-dmg ]]
  [[ "$(<"$dist/$manifest")" == old-sums && "$(<"$dist/FocusThread.app/marker")" == legacy ]]
}
check_clean_failure() {
  check_previous
  [[ ! -e "$dist/.publish-lock" ]]
  [[ "$(<"$stage/$zip")" == new-zip && "$(<"$stage/$dmg")" == new-dmg ]]
  local -a leftovers=("$dist"/.previous.*(N) "$stage"/.*(N))
  [[ ${#leftovers} -eq 0 ]]
}

# A stale manifest must never redirect writes outside the staging area.
echo untouched > "$root/sentinel"
for kind in symlink dangling hardlink directory; do
  case "$kind" in
    symlink) ln -s "$root/sentinel" "$stage/$manifest" ;;
    dangling) ln -s "$root/missing" "$stage/$manifest" ;;
    hardlink) ln "$root/sentinel" "$stage/$manifest" ;;
    directory) mkdir "$stage/$manifest" ;;
  esac
  for skip in 0 1; do
    if SKIP_DMG="$skip" zsh "$publish" "$dist" "$stage"; then
      echo "Accepted a $kind as a staged manifest" >&2
      exit 1
    fi
    check_clean_failure
    [[ "$(<"$root/sentinel")" == untouched && ! -e "$root/missing" ]]
  done
  if [[ "$kind" == directory ]]; then
    rmdir "$stage/$manifest"
  else
    rm "$stage/$manifest"
  fi
done

# A failed checksum run must leave an ordinary stale file intact for retry.
echo stale > "$stage/$manifest"
cat > "$root/bin/shasum" <<'STUB'
#!/bin/sh
echo partial
exit 26
STUB
chmod +x "$root/bin/shasum"
if PATH="$root/bin:$PATH" SKIP_DMG=1 zsh "$publish" "$dist" "$stage"; then exit 1; fi
check_clean_failure
[[ "$(<"$stage/$manifest")" == stale ]]
rm "$root/bin/shasum"

# A later move fails after the new ZIP reaches its destination.
cat > "$root/bin/mv" <<'STUB'
#!/bin/sh
case "$1" in */.incoming.*/SHA256SUMS.txt) exit 27;; esac
exec /bin/mv "$@"
STUB
chmod +x "$root/bin/mv"
if PATH="$root/bin:$PATH" SKIP_DMG=0 zsh "$publish" "$dist" "$stage"; then
  echo "Injected move failure was ignored" >&2
  exit 1
fi
check_clean_failure
[[ "$(wc -l < "$stage/$manifest")" -eq 2 ]]

mkdir "$dist/.publish-lock"
echo stale > "$stage/$manifest"
if SKIP_DMG=0 zsh "$publish" "$dist" "$stage"; then exit 1; fi
check_previous
[[ "$(<"$stage/$manifest")" == stale ]]
rmdir "$dist/.publish-lock"

SKIP_DMG=1 zsh "$publish" "$dist" "$stage"
[[ ! -e "$dist/$dmg" && "$(<"$dist/$zip")" == new-zip ]]
archives=("$dist"/.previous.*(N/))
[[ "${#archives}" == 1 && "$(<"$archives[1]/$dmg")" == old-dmg ]]
[[ "$(<"$archives[1]/FocusThread.app/marker")" == legacy ]]
[[ "$(wc -l < "$dist/$manifest")" -eq 1 ]]
(cd "$dist" && shasum -a 256 -c "$manifest")

echo latest-zip > "$stage/$zip"
SKIP_DMG=0 zsh "$publish" "$dist" "$stage"
[[ "$(<"$dist/$zip")" == latest-zip && "$(<"$dist/$dmg")" == new-dmg ]]
[[ "$(wc -l < "$dist/$manifest")" -eq 2 ]]
(cd "$dist" && shasum -a 256 -c "$manifest")
echo "Package publication checks passed"
