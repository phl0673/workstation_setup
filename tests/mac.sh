#!/bin/bash
# Exercise only helper definitions, redirecting system paths into a disposable tree.
set -eu
cd "$(dirname "$0")/.."
source common.sh
init_colors
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
export HOME="$root/home" TMPDIR="$root/tmp"
mkdir -p "$HOME/Applications" "$root/Applications" "$TMPDIR"
sed -n '/^init_homebrew() {/,/^init_homebrew$/p' mac/setup.sh |
  sed -e '/^init_homebrew$/d' -e 's| /Applications| "$root"/Applications|g' \
      -e 's|"/Applications/|"$root/Applications/|g' -e 's|/usr/sbin/||g' \
      -e 's|binary=/|binary=$root/|g' > "$root/helpers"
source "$root/helpers"
type -t init_homebrew | grep -qx function
brew() {
  echo "$*" >> "$root/brew"
  [[ "$1" != list ]]
}
sudo() {
  echo "$*" >> "$root/admin"
  if [[ "$1" == installer ]]; then
    [[ "$2" == -pkg && -f "$3" && "$4" == -target && "$5" == / ]] || exit 1
    mkdir "$root/Applications/Guitar Pro 8.app"
  fi
}
curl() {
  if [[ "$*" == *Homebrew* ]]; then
    echo '[[ "$NONINTERACTIVE" == 1 ]] && chmod +x "$HOME"/../{opt/homebrew,usr/local}/bin/brew'
    return
  fi
  echo download >> "$root/events"
  [[ "$failure" != download ]] || return 1
  touch "${!#}"
}
pkgutil() {
  [[ -f "$2" && "$failure" != signature ]] || return 1
  if [[ "$failure" == signer ]]; then
    echo '1. Developer ID Installer: Other (123)'
  else
    echo '    1. Developer ID Installer: Arobas Music (4S4DG3MFJC)'
  fi
}
spctl() { [[ "$failure" != gatekeeper ]]; }
# Hide installed brew during bootstrap and supply the fake binary after install.
command() {
  if [[ "$*" == '-v brew' ]]; then return 1; fi
  builtin command "$@"
}
mkdir -p "$root/opt/homebrew/bin" "$root/usr/local/bin"
for binary in "$root/opt/homebrew/bin/brew" "$root/usr/local/bin/brew"; do
  printf '#!/bin/sh\nexit 0\n' > "$binary"
done
init_homebrew
brew_install_missing formula example
mkdir "$HOME/Applications/VLC.app"
mac_app vlc VLC
mac_app firefox Firefox
diff - "$root/brew" <<'EXPECTED'
--version
update
upgrade --no-ask
list --formula --versions example
install --no-ask --formula example
list --cask --versions firefox
install --no-ask --cask firefox
EXPECTED
[[ "$(cat "$root/admin")" == -v ]]
mkdir "$HOME/Applications/Guitar Pro 7.app"
failure=none
install_guitar_pro
[[ ! -e "$root/events" ]]
rmdir "$HOME/Applications/Guitar Pro 7.app"
for failure in download signature signer gatekeeper; do
  if install_guitar_pro; then exit 1; fi
  [[ -z "$(ls -A "$TMPDIR")" && "$(cat "$root/admin")" == -v ]]
done
failure=none
install_guitar_pro
install_guitar_pro
[[ -z "$(ls -A "$TMPDIR")" && "$(wc -l < "$root/events")" -eq 5 ]]
[[ "$(wc -l < "$root/admin")" -eq 2 ]]
echo PASS
