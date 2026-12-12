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
  *) die "Plateforme non prise en charge" ;;
esac

if gh auth status >/dev/null 2>&1; then
  log_info "GitHub CLI : authentification confirmée"
else
  log_warn "GitHub CLI : authentification non confirmée. Vérifier avec gh auth status."
fi

log "Installation de Oh My Zsh"
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
  installer="$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
  RUNZSH=no CHSH=no sh -c "$installer" "" --unattended
else
  log_ignored "Oh My Zsh déjà installé"
fi

log_success  "Installation & config de Oh My Zsh"

log "Installation de Codex"
if ! command -v codex >/dev/null 2>&1; then
    curl -fsSL https://chatgpt.com/codex/install.sh | sh
fi
log_success "Codex installed"

log "Installation de Antigravity CLI"
if ! command -v agy >/dev/null 2>&1; then
  curl -fsSL https://antigravity.google/cli/install.sh | bash
fi
agy --version || die "Vérifier la compatibilité Antigravity CLI avec $(uname -m) et la glibc"
log_success "Antigravity CLI installé"

log "Installation de LazyVim"
mkdir -p "$HOME/.config"
if [[ ! -d "$HOME/.config/nvim" ]]; then
  git clone https://github.com/LazyVim/starter "$HOME/.config/nvim"
  rm -rf "$HOME/.config/nvim/.git"
else
  log_ignored "Configuration Neovim déjà présente"
fi

log_success "Installation & config de LazyVim"

log "Préparation de 1Password CLI"

OP_CONFIG_DIR="$HOME/.config/1password"
OP_TOKEN_FILE="$OP_CONFIG_DIR/service-account-token"

mkdir -p "$OP_CONFIG_DIR"
chmod 700 "$OP_CONFIG_DIR"

[[ ! -L "$OP_TOKEN_FILE" ]] || die "Lien symbolique inattendu : $OP_TOKEN_FILE"
if [[ ! -e "$OP_TOKEN_FILE" ]]; then
  install -m 600 /dev/null "$OP_TOKEN_FILE"
  log_info "Token file created: $OP_TOKEN_FILE"
else
  chmod 600 "$OP_TOKEN_FILE"
  log_ignored "Token 1Password déjà présent"
fi

log_success "Préparation de 1Password CLI"

log "Installation de Synology Decrypt"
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
    die "Le dossier existe mais n'est pas un dépôt Git : $SYNOLOGY_DECRYPT_DIR"
  fi

  CURRENT_BRANCH="$(git -C "$SYNOLOGY_DECRYPT_DIR" branch --show-current)"
  if [[ "$CURRENT_BRANCH" != "$SYNOLOGY_DECRYPT_BRANCH" ]]; then
    die "Branche incorrecte dans Synology Decrypt : $CURRENT_BRANCH (attendu : $SYNOLOGY_DECRYPT_BRANCH)"
  fi

  log_ignored "Dépôt Synology Decrypt déjà présent sur la branche $CURRENT_BRANCH"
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
# La connexion n'est nécessaire que pour les clés absentes.
prepare_service_account() {
  if [[ -z "${OP_SERVICE_ACCOUNT_TOKEN:-}" && -s "$OP_TOKEN_FILE" ]]; then
    OP_SERVICE_ACCOUNT_TOKEN="$(< "$OP_TOKEN_FILE")"
  fi
  if [[ ! "${OP_SERVICE_ACCOUNT_TOKEN:-}" =~ [^[:space:]] ]]; then
    log_warn "Jeton 1Password absent. Renseigner $OP_TOKEN_FILE ou OP_SERVICE_ACCOUNT_TOKEN puis relancer."
    return 1
  fi
  export OP_SERVICE_ACCOUNT_TOKEN
  if ! op vault list </dev/null >/dev/null 2>&1; then
    log_warn "Authentification 1Password indisponible. Vérifier le jeton de service et la connexion puis relancer."
    return 1
  fi
}

# Vérifier le compte une seule fois, sans bloquer la validation des clés locales.
provision_account_key() {
  if [[ ! -e "$1" && ! -L "$1" ]]; then
    if [[ "$auth" == unchecked ]]; then
      if prepare_service_account; then
        auth=ready
      else
        auth=unavailable
      fi
    fi
    [[ "$auth" == ready ]] || return 0
  fi
  provision_key "$@"
}

# Le jeton lu depuis le fichier reste limité à ce sous-shell.
(
  auth=unchecked
  while read -r item filename algorithm; do
    provision_account_key "$HOME/.ssh/$filename" "op://cli-access-only/$item/private_key?ssh-format=openssh" "$algorithm"
  done <<'KEYS'
SSH-GitHub id_ed25519 ssh-ed25519
SSH-LNX id_ed25519_lnx ssh-ed25519
SSH-NAS id_rsa_nas ssh-rsa
SSH-MAC id_ed25519_mac ssh-ed25519
KEYS
  provision_account_key "$PRIVATE_KEY_FILE" "op://cli-access-only/Synology-CloudSync-PrivateKey/private_key" pem
)
if [[ -s "$PRIVATE_KEY_FILE" ]]; then
  echo
  log_info "Clé privée Synology :"
  log_info "  $PRIVATE_KEY_FILE"
  log_info "Permissions : 600"
  log_info "Commande de déchiffrement :"
  log_info "  $VENV_DIR/bin/python -m syndecrypt -k \"$PRIVATE_KEY_FILE\" -O <dossier_sortie> <fichier_chiffré>..."
fi

log_success "Installation de Synology Decrypt"

log "Déploiement des configurations"
# Zsh
link_config "$CONFIG_DIR/zshrc" "$HOME/.zshrc"

# Thème Oh My Zsh
mkdir -p "$HOME/.oh-my-zsh/custom/themes"
link_config "$CONFIG_DIR/plosco.zsh-theme" "$HOME/.oh-my-zsh/custom/themes/plosco.zsh-theme"

# Vim
link_config "$CONFIG_DIR/vimrc" "$HOME/.vimrc"

# Neovim / LazyVim
link_config "$CONFIG_DIR/lazy.lua" "$HOME/.config/nvim/lua/config/lazy.lua"
link_config "$CONFIG_DIR/shell.lua" "$HOME/.config/nvim/lua/plugins/shell.lua"
link_config "$CONFIG_DIR/theme.lua" "$HOME/.config/nvim/lua/plugins/theme.lua"
link_config "$CONFIG_DIR/options.lua" "$HOME/.config/nvim/lua/config/options.lua"
link_config "$CONFIG_DIR/keymaps.lua" "$HOME/.config/nvim/lua/config/keymaps.lua"
if [[ -f "$CONFIG_DIR/formatting.lua" ]]; then
  link_config "$CONFIG_DIR/formatting.lua" "$HOME/.config/nvim/lua/plugins/formatting.lua"
fi

if [[ -f "$CONFIG_DIR/ssh_config" ]]; then
  chmod 600 "$CONFIG_DIR/ssh_config"
  link_config "$CONFIG_DIR/ssh_config" "$HOME/.ssh/config"
fi
log_success "Configuration des outils (zsh, vim, lazy)"

# ==========================================================
# Synchronisation des plugins et outils LSP
# ==========================================================

log "Synchronisation de LazyVim et installation des outils Mason"
nvim --headless "+Lazy! sync" +qa
nvim --headless "+Lazy! load mason.nvim" \
  "+MasonInstall bash-language-server shellcheck shfmt" +qa
echo
log_success "Outils LSP"

log_success "Install for ${PLATFORM} completed"

log_box "Setup terminé avec succès" "$GREEN"
