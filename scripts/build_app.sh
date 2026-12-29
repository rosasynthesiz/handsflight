#!/bin/zsh
# Builds "dist/HandsFlight.app" and signs it for this Mac. Launches nothing by itself.
# With --open it closes the running HandsFlight, puts the new one in its place and opens that.
# macOS ties permissions to the signature, so every build must be signed the same way as the first one.
# A free Apple account in Xcode gives such a signature. Without one the app still works, but macOS forgets its permissions at every build.
set -euo pipefail
root=${0:A:h:h}
app="$root/dist/HandsFlight.app"
pin="$root/App/.signing.sha256"
again=
if [[ ${1:-} == --open ]]; then again=1; elif (( $# )); then print -u2 "build_app: the only option is --open"; exit 1; fi
fail() { print -u2 "build_app: $1"; exit 1 }
anew="To start over with another signature, delete App/.signing.sha256 and dist, then build again. macOS will ask for the permissions once more."

# With several identities, HANDS_SIGNING_IDENTITY names the right one by its 40-character fingerprint.
found=(${(f)"$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2}')"})
identity=${HANDS_SIGNING_IDENTITY:-}
if [[ -n $identity ]]; then
  (( ${found[(Ie)$identity]} )) || fail "HANDS_SIGNING_IDENTITY is not a valid Apple Development identity on this Mac."
elif (( $#found == 1 )); then
  identity=$found[1]
elif (( $#found == 0 )); then
  [[ ! -f $pin ]] || fail "The Apple Development identity of the first build is gone. The old app was kept. $anew"
  identity=-
  print "build_app: no Apple Development identity on this Mac. The app will work, but macOS asks for its permissions again after every build."
else
  fail "Several Apple Development identities found. Set HANDS_SIGNING_IDENTITY to the right fingerprint."
fi

swift build --package-path "$root/App" -c release --product HandsFlight
bin=$(swift build --package-path "$root/App" -c release --show-bin-path)

mkdir -p "$root/dist"
work=$(mktemp -d "$root/dist/.new.XXXXXX")
trap 'rm -rf "$work"' EXIT
new="$work/HandsFlight.app"
mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources"
cp "$bin/HandsFlight" "$new/Contents/MacOS/"
# The symbols hold the path of this folder, and with it the name of whoever built the app.
strip -S "$new/Contents/MacOS/HandsFlight" 2>/dev/null
cp "$root/App/Resources/AppIcon.icns" "$root/NOTICE.txt" "$new/Contents/Resources/"
cp "$root/App/Resources/Info.plist" "$new/Contents/"
plutil -replace CFBundleVersion -string "$(date +%Y%m%d.%H%M%S)" "$new/Contents/Info.plist"

codesign --force --sign "$identity" --options runtime --timestamp=none \
  --entitlements "$root/App/Resources/HandsFlight.entitlements" "$new"
codesign --verify --strict "$new"

# The requirement is what macOS remembers with each permission. Only its digest is kept.
requirement() { codesign -d -r- "$1" 2>/dev/null | sed -n 's/^designated => //p' }
rule=$(requirement "$new")
if [[ $identity != - ]]; then
  [[ $rule == *io.github.handsflight.HandsFlight* && $rule != *cdhash* ]] || fail "The signature has no lasting identity. The old app was kept."
  digest=$(print -r -- "$rule" | shasum -a 256 | cut -d' ' -f1)
  if [[ -f $pin && $(<$pin) != $digest ]]; then
    fail "This signature does not match the first build, so permissions would be lost. The old app was kept. $anew"
  fi
  # An app that was signed without an identity has no lasting rule to keep.
  old=
  if [[ -d $app ]]; then old=$(requirement "$app"); fi
  if [[ -n $old && $old != *cdhash* ]]; then
    codesign --verify --strict -R="$old" "$new" ||
      fail "The new app does not satisfy the old app's requirement. The old app was kept. $anew"
  fi
fi
# The path as it is, also with brackets in it.
program="^$(print -r -- "$app" | sed 's/[][(){}.*+?^$|\\]/\\&/g')/Contents/MacOS/"
if pgrep -qf "$program"; then
  [[ -n $again ]] || fail "HandsFlight is running. Quit it, then build again, or use --open."
  "$root/scripts/quit_app.sh" "$app" || fail "The old app is still open and was kept."
fi

rm -rf "$app"
mv "$new" "$app"
if [[ $identity != - ]]; then print $digest > "$pin"; fi
print "Built $app"
if [[ -n $again ]]; then open "$app"; fi
