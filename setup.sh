#!/usr/bin/env bash

set -e
set -o pipefail
set +x

SETUP_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$SETUP_DIR/config"
source "$SETUP_DIR/common.sh"
init_colors
export PATH="$HOME/.local/bin:$PATH"

case "$(uname -s)" in
  Linux) source "$SETUP_DIR/linux/setup.sh" ;;
  Darwin) source "$SETUP_DIR/mac/setup.sh" ;;
  *) die "Unsupported platform" ;;
esac

configure_git_identity

if gh auth status >/dev/null 2>&1; then
  log_info "GitHub CLI: authentication confirmed"
else
  log_warn "GitHub CLI: authentication not confirmed. Check with gh auth status."
fi

log "Installing Oh My Zsh"
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
  installer="$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
  KEEP_ZSHRC=yes RUNZSH=no CHSH=no sh -c "$installer" "" --unattended
else
  log_ignored "Oh My Zsh already installed"
fi

log_success "Oh My Zsh installed & configured"

log "Installing Codex"
if ! command -v codex >/dev/null 2>&1; then
    curl -fsSL https://chatgpt.com/codex/install.sh | sh
fi
codex --version || die "Codex CLI unavailable"
log_success "Codex installed"

log "Installing Antigravity CLI"
if ! command -v agy >/dev/null 2>&1; then
  curl -fsSL https://antigravity.google/cli/install.sh | bash -s -- --dir "$HOME/.local/bin"
fi
agy --version || die "Check Antigravity CLI compatibility with $(uname -s) $(uname -m)"
log_success "Antigravity CLI installed"

log "Installing LazyVim"
mkdir -p "$HOME/.config"
if [[ ! -d "$HOME/.config/nvim" ]]; then
  git clone https://github.com/LazyVim/starter "$HOME/.config/nvim"
  rm -rf "$HOME/.config/nvim/.git"
else
  log_ignored "Neovim configuration already present"
fi

log_success "LazyVim installed & configured"

log "Installing Synology Decrypt"
SYNOLOGY_DECRYPT_DIR="$HOME/dev/synology-decrypt"
SYNOLOGY_DECRYPT_REPO="https://github.com/phl0673/synology-decrypt.git"
SYNOLOGY_DECRYPT_BRANCH="fix-absolute-input-path"
VENV_DIR="$HOME/.venv"
PASSWORD_DIR="$HOME/.config/synology-decrypt"
PRIVATE_KEY_FILE="$PASSWORD_DIR/private.pem"

mkdir -p "$HOME/dev" "$PASSWORD_DIR"
chmod 700 "$PASSWORD_DIR"

if [[ ! -d "$SYNOLOGY_DECRYPT_DIR" ]]; then
  git clone --branch "$SYNOLOGY_DECRYPT_BRANCH" "$SYNOLOGY_DECRYPT_REPO" "$SYNOLOGY_DECRYPT_DIR"
else
  if [[ ! -d "$SYNOLOGY_DECRYPT_DIR/.git" ]]; then
    die "Directory exists but is not a Git repository: $SYNOLOGY_DECRYPT_DIR"
  fi

  CURRENT_BRANCH="$(git -C "$SYNOLOGY_DECRYPT_DIR" branch --show-current)"
  if [[ "$CURRENT_BRANCH" != "$SYNOLOGY_DECRYPT_BRANCH" ]]; then
    die "Incorrect branch in Synology Decrypt: $CURRENT_BRANCH (expected: $SYNOLOGY_DECRYPT_BRANCH)"
  fi

  log_ignored "Synology Decrypt repository already present on branch $CURRENT_BRANCH"
fi

if [[ ! -x "$VENV_DIR/bin/python" ]]; then
  python3 -m venv "$VENV_DIR"
else
  "$VENV_DIR/bin/python" -m pip install --upgrade pip
fi

"$VENV_DIR/bin/python" -m pip install pycryptodomex docopt
PYTHONPATH="$SYNOLOGY_DECRYPT_DIR" \
  "$VENV_DIR/bin/python" -m syndecrypt --help

mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
while read -r item filename algorithm; do
  provision_key "$HOME/.ssh/$filename" "op://cli-access-only/$item/private_key?ssh-format=openssh" "$algorithm"
done <<'KEYS'
SSH-GitHub id_ed25519 ssh-ed25519
SSH-LNX id_ed25519_lnx ssh-ed25519
SSH-NAS id_rsa_nas ssh-rsa
SSH-MAC id_ed25519_mac ssh-ed25519
KEYS
provision_key "$PRIVATE_KEY_FILE" "op://cli-access-only/Synology-CloudSync-PrivateKey/private_key" pem
if [[ -s "$PRIVATE_KEY_FILE" ]]; then
  echo
  log_info "Synology private key:"
  log_info "  $PRIVATE_KEY_FILE"
  log_info "Permissions: 600"
  log_info "Decryption command:"
  log_info "  $VENV_DIR/bin/python -m syndecrypt -k \"$PRIVATE_KEY_FILE\" -O <output_dir> <encrypted_file>..."
fi

log_success "Synology Decrypt installed"

log "Deploying configurations"
obsolete_config_links_removed=0
config_sources=()
config_targets=()
while read -r filename destination optional; do
  source_file="$CONFIG_DIR/$filename"
  target="$HOME/$destination"
  if [[ "$optional" == optional && ! -f "$source_file" ]]; then
    continue
  fi
  if [[ "$filename" == ssh_config ]]; then
    chmod 600 "$source_file"
  fi
  link_config "$source_file" "$target"
  config_sources+=("$source_file")
  config_targets+=("$target")
done <<'CONFIGS'
zshrc .zshrc
plosco.zsh-theme .oh-my-zsh/custom/themes/plosco.zsh-theme
vimrc .vimrc
lazy.lua .config/nvim/lua/config/lazy.lua
shell.lua .config/nvim/lua/plugins/shell.lua
theme.lua .config/nvim/lua/plugins/theme.lua
options.lua .config/nvim/lua/config/options.lua
keymaps.lua .config/nvim/lua/config/keymaps.lua
formatting.lua .config/nvim/lua/plugins/formatting.lua optional
ssh_config .ssh/config optional
CONFIGS
log_success "Tools configured (zsh, vim, lazy)"

# ==========================================================
# Sync plugins and LSP tools
# ==========================================================

log "Installing missing LazyVim plugins and Mason tools"
check_npm_cache
nvim --headless "+Lazy! install" +qa || die "Failed to install LazyVim plugins"
nvim --headless -u NONE -i NONE -l "$SETUP_DIR/provision-mason.lua" "$CONFIG_DIR/shell.lua" ||
  die "Mason provisioning failed (see diagnostics above)"
echo
log_success "LSP tools"

config_status=0
for target in "${config_targets[@]}"; do
  cleanup_config_backups "$target" || config_status=1
done
for index in "${!config_targets[@]}"; do
  validate_config_link "${config_sources[index]}" "${config_targets[index]}" || config_status=1
done
log_info "Number of obsolete links removed: $obsolete_config_links_removed"
if [[ "$config_status" != 0 ]]; then
  die "Provisioning failed for ${PLATFORM}"
fi

log_success "Install for ${PLATFORM} completed"

log_box "Setup completed successfully" "$GREEN"
