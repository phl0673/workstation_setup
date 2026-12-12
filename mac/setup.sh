#!/usr/bin/env bash

echo ""
echo "             .:'"
echo "         __ :'__"
echo "      .'\`  \`-'  \`\`."
echo "     :             :"
echo "     :            .'"
echo "     :            :"
echo "      :            \`-."
echo "       \`.__.-.__.-'"
echo ""
echo "    M A C   S E T U P"
echo ""
# Lu par setup.sh après le chargement de ce fichier.
# shellcheck disable=SC2034
PLATFORM=macos

init_homebrew() {
  local binary installer env_script
  case "$(uname -m)" in
    arm64) binary=/opt/homebrew/bin/brew ;;
    x86_64) binary=/usr/local/bin/brew ;;
    *) die "Architecture macOS non prise en charge : $(uname -m)" ;;
  esac
  if [[ ! -x "$binary" ]]; then
    if command -v brew >/dev/null; then
      binary="$(command -v brew)"
    else
      installer="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" ||
        die "Téléchargement de Homebrew impossible"
      sudo -v || die "Autorisation administrateur requise pour Homebrew"
      NONINTERACTIVE=1 /bin/bash -c "$installer" || die "Installation de Homebrew impossible"
    fi
  fi
  env_script="$("$binary" shellenv bash)" || die "Initialisation de Homebrew impossible"
  eval "$env_script"
  export PATH="$HOME/.local/bin:$PATH"
  brew --version || die "Homebrew indisponible"
  brew update || die "Échec de brew update"
  brew upgrade --no-ask || die "Échec de brew upgrade"
}

brew_install_missing() {
  local kind="$1" package="$2"
  if ! brew list "--$kind" --versions "$package" >/dev/null 2>&1; then
    brew install --no-ask "--$kind" "$package" || die "Échec de l’installation : $package"
  fi
}

mac_cli() {
  local package="$1" binary="$2" option="${3:---version}" kind="${4:-formula}"
  if ! "$binary" "$option" >/dev/null 2>&1; then
    brew_install_missing "$kind" "$package"
    hash -r
    "$binary" "$option" >/dev/null || die "Commande indisponible : $binary $option"
  fi
}

mac_app() {
  local package="$1" app dir
  shift
  for app in "$@"; do
    for dir in /Applications "$HOME/Applications"; do
      if [[ -d "$dir/$app.app" ]]; then
        log_ignored "$app"
        return
      fi
    done
  done
  brew_install_missing cask "$package"
}

configure_compose() {
  local plugin_dir="${DOCKER_CONFIG:-$HOME/.docker}/cli-plugins" binary
  if docker compose version >/dev/null 2>&1; then
    return
  fi
  if [[ -e "$plugin_dir/docker-compose" || -L "$plugin_dir/docker-compose" ]]; then
    die "Plugin Compose existant non fonctionnel : $plugin_dir/docker-compose"
  fi
  if ! docker-compose docker-cli-plugin-metadata >/dev/null 2>&1; then
    brew_install_missing formula docker-compose
    binary="$(brew --prefix docker-compose)/bin/docker-compose"
  else
    binary="$(command -v docker-compose)"
  fi
  [[ -x "$binary" ]] || die "Plugin Compose introuvable : $binary"
  mkdir -p "$plugin_dir"
  ln -s "$binary" "$plugin_dir/docker-compose"
  docker compose version || die "Docker Compose indisponible"
}

install_guitar_pro() (
  local dir app work pkg signature
  for dir in /Applications "$HOME/Applications"; do
    for app in "$dir"/Guitar\ Pro*.app "$dir"/GuitarPro*.app "$dir"/Guitar\ Pro*/*.app; do
      if [[ -e "$app" || -L "$app" ]]; then
        log_ignored "$app"
        return 0
      fi
    done
  done

  work="$(mktemp -d)" || die "Répertoire temporaire Guitar Pro impossible"
  trap 'rm -rf "$work"' EXIT
  trap 'exit 1' HUP INT TERM
  pkg="$work/guitar-pro-8.pkg"
  curl -fsSL --proto '=https' --connect-timeout 30 --max-time 1800 \
    https://downloads.guitar-pro.com/gp8/stable/guitar-pro-8-setup.pkg -o "$pkg" ||
    die "Téléchargement de Guitar Pro impossible"
  signature="$(LC_ALL=C /usr/sbin/pkgutil --check-signature "$pkg")" &&
    grep -Eq '^[[:space:]]*1[.] Developer ID Installer: Arobas Music [(]4S4DG3MFJC[)][[:space:]]*$' <<< "$signature" ||
    die "Signature Arobas Music de Guitar Pro non vérifiée"
  /usr/sbin/spctl --assess --type install "$pkg" ||
    die "Validation Gatekeeper de Guitar Pro impossible"
  sudo /usr/sbin/installer -pkg "$pkg" -target / ||
    die "Échec de l’installation de Guitar Pro"
  [[ -d "/Applications/Guitar Pro 8.app" ]] || die "Guitar Pro 8 introuvable après installation"
)

init_homebrew
mac_cli git git
mac_cli gh gh
mac_cli neovim nvim
mac_cli 1password-cli op --version cask
prepare_service_account
mac_cli node node
npm --version >/dev/null || die "npm requis pour Mason"
if ! python3 -c 'import venv, ensurepip' >/dev/null 2>&1; then
  brew_install_missing formula python
  python_prefix="$(brew --prefix python)"
  export PATH="$python_prefix/bin:$PATH"
  python3 -c 'import venv, ensurepip' || die "Python avec venv requis"
fi

# LibreSSL fourni par macOS ne prend pas en charge pkey -check.
if ! openssl pkey -help 2>&1 | grep -w check >/dev/null; then
  OPENSSL_BIN="$(brew --prefix openssl)/bin/openssl"
  if [[ ! -x "$OPENSSL_BIN" ]]; then
    brew_install_missing formula openssl
  fi
  "$OPENSSL_BIN" pkey -help 2>&1 | grep -w check >/dev/null || die "OpenSSL pkey -check requis"
fi

mac_cli ripgrep rg
mac_cli tmux tmux -V
mac_cli screen screen -v
mac_cli ffmpeg ffmpeg -version
mac_cli rclone rclone version
for tool in eza bat fd lz4 dos2unix wget htop; do
  mac_cli "$tool" "$tool"
done

mac_cli docker docker
mac_cli colima colima version
configure_compose

mac_app vlc VLC
mac_app visual-studio-code "Visual Studio Code"
mac_app audacity Audacity "Audacity 4"
mac_app pearcleaner Pearcleaner
mac_app firefox Firefox
mac_app whatsapp WhatsApp
mac_app istat-menus "iStat Menus"
mac_app 1password 1Password "1Password 7"
mac_app google-chrome "Google Chrome"
mac_app bartender Bartender "Bartender 4" "Bartender 5" "Bartender 6" "Bartender 7"
mac_app ghostty Ghostty
mac_app nordvpn NordVPN
mac_app caffeine Caffeine
install_guitar_pro
