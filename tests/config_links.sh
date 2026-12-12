#!/usr/bin/env bash
# Run the shared entry point with disposable homes and stubbed provisioning.
set -eu
set -o pipefail
cd "$(dirname "$0")/.."
root="$(mktemp -d)"
trap 'rm -rf -- "$root"' EXIT
repo="$root/repo with spaces"
mkdir -p "$repo/linux" "$repo/mac" "$repo/config"
cp setup.sh common.sh "$repo/"
cp config/* "$repo/config/"

cat > "$repo/linux/setup.sh" <<'STUB'
PLATFORM="$scenario"
STUB
cat > "$repo/mac/setup.sh" <<'STUB'
PLATFORM=macos
STUB
cat >> "$repo/common.sh" <<'STUB'
configure_git_identity() { :; }
provision_key() { :; }
check_npm_cache() { :; }
uname() {
  case "$scenario" in
    macos) echo Darwin ;;
    *) echo Linux ;;
  esac
}
git() { echo fix-absolute-input-path; }
gh() { :; }
codex() { :; }
agy() { :; }
nvim() {
  if [[ "${break_validation:-}" == yes && "$*" == *provision-mason.lua* ]]; then
    command rm -- "$HOME/.vimrc"
    ln -s "$HOME/missing-vimrc" "$HOME/.vimrc"
  fi
}
rm() {
  if [[ "${fail_removal:-}" == yes && "$2" == "$HOME/.ssh/config.bak.20261212-115021" ]]; then
    return 1
  fi
  command rm "$@"
}
STUB

fail() { printf '%s: %s\n' "$scenario" "$*" >&2; cat "$root/output" >&2; exit 1; }
run_setup() { bash "$repo/setup.sh" > "$root/output" 2>&1; }
assert_target() {
  [[ -L "$1" && "$(readlink "$1")" == "$2" ]] || fail "Unexpected link at $1"
}
assert_absent() {
  [[ ! -e "$1" && ! -L "$1" ]] || fail "Expected absent path: $1"
}
assert_output() { grep -Fq -- "$1" "$root/output" || fail "Missing output: $1"; }

for scenario in macos ubuntu googlebook; do
  export scenario HOME="$root/$scenario"
  mkdir -p "$HOME/.ssh" "$HOME/.config/nvim" "$HOME/.oh-my-zsh" \
    "$HOME/dev/synology-decrypt/.git" "$HOME/.venv/bin"
  printf '#!/bin/sh\nexit 0\n' > "$HOME/.venv/bin/python"
  chmod +x "$HOME/.venv/bin/python"
  ssh_config="$HOME/.ssh/config"
  dangling_backup="$ssh_config.bak.20261212-115021"
  regular_backup="$ssh_config.bak.20261212-094249"
  valid_backup="$ssh_config.bak.20261212-090000"
  intermediate="$HOME/old-config"
  unrelated="$HOME/.ssh/unrelated.bak.20261212-115021"
  ln -s "$HOME/missing/ssh_config" "$intermediate"
  ln -s "$intermediate" "$ssh_config"
  ln -s "$intermediate" "$dangling_backup"
  ln -s "$intermediate" "$dangling_backup.bak"
  ln -s "$intermediate" "$unrelated"
  printf 'regular backup\n' > "$regular_backup"
  printf 'valid target\n' > "$HOME/valid-config"
  ln -s ../valid-config "$valid_backup"
  mkdir "$ssh_config.bak.directory"
  for file in id_ed25519 authorized_keys known_hosts; do
    printf '%s\n' "$file" > "$HOME/.ssh/$file"
    ln -s "$intermediate" "$HOME/.ssh/$file.bak.20261212-115021"
  done

  run_setup || fail "Initial setup failed"
  assert_output "Nombre de liens obsolètes supprimés : 3"
  assert_output "$ssh_config -> $intermediate"
  assert_output "$dangling_backup -> $intermediate"
  assert_output "$dangling_backup.bak -> $intermediate"
  assert_output "Install for $scenario completed"
  assert_target "$ssh_config" "$repo/config/ssh_config"
  assert_absent "$dangling_backup"
  assert_absent "$dangling_backup.bak"
  [[ "$(find "$HOME/.ssh" -name 'config.bak.*' | wc -l)" -eq 3 ]] ||
    fail "Unexpected SSH config backups"
  cmp -s "$regular_backup" <(printf 'regular backup\n') || fail "Regular backup changed"
  assert_target "$valid_backup" ../valid-config
  cmp -s "$HOME/valid-config" <(printf 'valid target\n') || fail "Valid target changed"
  assert_target "$intermediate" "$HOME/missing/ssh_config"
  assert_target "$unrelated" "$intermediate"
  [[ -d "$ssh_config.bak.directory" ]] || fail "Backup directory removed"
  for file in id_ed25519 authorized_keys known_hosts; do
    cmp -s "$HOME/.ssh/$file" <(printf '%s\n' "$file") || fail "$file changed"
    assert_target "$HOME/.ssh/$file.bak.20261212-115021" "$intermediate"
  done

  run_setup || fail "Repeat setup failed"
  assert_output "Nombre de liens obsolètes supprimés : 0"
  if grep -Fq 'Lien obsolète supprimé' "$root/output"; then fail "Cleanup repeated"; fi

  ln -s "$intermediate" "$dangling_backup"
  ln -s "$intermediate" "$dangling_backup.bak"
  if fail_removal=yes run_setup; then fail "Cleanup failure reported success"; fi
  assert_output "Suppression du lien obsolète impossible : $dangling_backup"
  assert_output "Nombre de liens obsolètes supprimés : 1"
  assert_output "Échec du provisionnement pour $scenario"
  assert_target "$dangling_backup" "$intermediate"
  assert_absent "$dangling_backup.bak"
  if grep -Fq "Install for $scenario completed" "$root/output"; then fail "Success logged"; fi

  if break_validation=yes run_setup; then fail "Validation failure reported success"; fi
  assert_absent "$dangling_backup"
  assert_output "Lien de configuration invalide : $HOME/.vimrc"
  assert_target "$HOME/.vimrc" "$HOME/missing-vimrc"
  printf 'PASS %s shared configuration links\n' "$scenario"
done
