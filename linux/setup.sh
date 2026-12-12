#!/usr/bin/env bash

if [[ "$(uname -r | tr '[:upper:]' '[:lower:]')" == *android* ]]; then
  PLATFORM=googlebook
else
  require_file /etc/os-release
  source /etc/os-release
  [[ "$ID" == ubuntu ]] || die "Distribution Linux non prise en charge"
  if [[ ! -d /run/systemd/system ]] || ! command -v systemctl >/dev/null; then
    die "Ubuntu nécessite systemd"
  fi
  PLATFORM=ubuntu
fi

NVIM_VERSION="0.12.6"
ARCH="$(uname -m)"
case "$ARCH" in
  aarch64|arm64) NVIM_PKG="nvim-linux-arm64" ;;
  x86_64|amd64) NVIM_PKG="nvim-linux-x86_64" ;;
  *) die "Architecture non prise en charge par ce script : $ARCH" ;;
esac

if [[ "$PLATFORM" == googlebook ]]; then
  source "$SETUP_DIR/linux/setup_googlebook.sh"
else
  source "$SETUP_DIR/linux/setup_ubuntu.sh"
fi

log "Mise à jour du système et installation des paquets de base"
sudo apt update
sudo apt upgrade -y
sudo apt install -y git curl wget gnupg zsh zenity xdg-desktop-portal-gtk eza bat tmux \
  build-essential ripgrep fd-find unzip nodejs lz4 python3 python3-venv openssl shellcheck openssh-client gh ca-certificates

if ! command -v npm >/dev/null 2>&1; then
  sudo apt install -y npm
fi

log_success "Mise à jour du système et installation des paquets de base"

if [[ "$PLATFORM" == ubuntu ]]; then
  install_ubuntu_services
fi

log "Installation de Neovim"
CURRENT_NVIM=""
if command -v nvim >/dev/null 2>&1; then
  CURRENT_NVIM="$(nvim --version | sed -n '1s/^NVIM v//p')"
fi

if [[ "$CURRENT_NVIM" != "$NVIM_VERSION" ]]; then
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  NVIM_ARCHIVE="${NVIM_PKG}.tar.gz"
  curl -fL "https://github.com/neovim/neovim/releases/download/v${NVIM_VERSION}/${NVIM_ARCHIVE}" \
    -o "$TMP_DIR/$NVIM_ARCHIVE"
  tar -xzf "$TMP_DIR/$NVIM_ARCHIVE" -C "$TMP_DIR"
  sudo rm -rf /opt/nvim
  sudo mv "$TMP_DIR/$NVIM_PKG" /opt/nvim
  sudo ln -sfn /opt/nvim/bin/nvim /usr/local/bin/nvim
  rm -rf "$TMP_DIR"
  trap - EXIT
else
  log_ignored "Neovim $NVIM_VERSION déjà installé"
fi

log_success "Installation & config de Neovim"
# ==========================================================
# 1Password CLI
# ==========================================================

log "Installation de 1Password CLI"

if ! command -v op >/dev/null 2>&1; then
  OP_ARCH="$(dpkg --print-architecture)"

  case "$OP_ARCH" in
    amd64|arm64) ;;
    *) die "Architecture non prise en charge par 1Password CLI : $OP_ARCH" ;;
  esac

  sudo install -d -m 755 /usr/share/keyrings

  curl -fsS https://downloads.1password.com/linux/keys/1password.asc |
    sudo gpg --dearmor --yes \
      --output /usr/share/keyrings/1password-archive-keyring.gpg

  echo "deb [arch=$OP_ARCH signed-by=/usr/share/keyrings/1password-archive-keyring.gpg] https://downloads.1password.com/linux/debian/$OP_ARCH stable main" |
    sudo tee /etc/apt/sources.list.d/1password.list >/dev/null

  sudo install -d /etc/debsig/policies/AC2D62742012EA22
  curl -fsS https://downloads.1password.com/linux/debian/debsig/1password.pol |
    sudo tee /etc/debsig/policies/AC2D62742012EA22/1password.pol >/dev/null

  sudo install -d /usr/share/debsig/keyrings/AC2D62742012EA22
  curl -fsS https://downloads.1password.com/linux/keys/1password.asc |
    sudo gpg --dearmor --yes \
      --output /usr/share/debsig/keyrings/AC2D62742012EA22/debsig.gpg

  sudo apt update
  sudo apt install -y 1password-cli
else
  log_ignored "1Password CLI déjà installé : $(op --version)"
fi

log_success "Installation de 1Password CLI"
prepare_service_account

log "Configuration du switch automatique vers Zsh dans ~/.bashrc"
# shellcheck disable=SC2016
BASHRC_HOOK='if [ -t 1 ] && [ -x "$(command -v zsh)" ] && [ "$SHELL" != "$(command -v zsh)" ]; then
    export SHELL="$(command -v zsh)"
    exec zsh -l
fi'

if [[ ! -f "$HOME/.bashrc" ]] || ! grep -qF 'exec zsh -l' "$HOME/.bashrc"; then
  printf '\n# Bascule automatique vers ZSH\n%s\n' "$BASHRC_HOOK" >> "$HOME/.bashrc"
else
  log_ignored "Bascule vers Zsh déjà configurée"
fi
