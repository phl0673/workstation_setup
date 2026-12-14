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
# Read by setup.sh after sourcing this file.
# shellcheck disable=SC2034
PLATFORM=macos

init_homebrew() {
  local binary installer env_script
  case "$(uname -m)" in
    arm64) binary=/opt/homebrew/bin/brew ;;
    x86_64) binary=/usr/local/bin/brew ;;
    *) die "Unsupported macOS architecture: $(uname -m)" ;;
  esac
  if [[ ! -x "$binary" ]]; then
    if command -v brew >/dev/null; then
      binary="$(command -v brew)"
    else
      installer="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" ||
        die "Failed to download Homebrew"
      sudo -v || die "Administrator authorization required for Homebrew"
      NONINTERACTIVE=1 /bin/bash -c "$installer" || die "Failed to install Homebrew"
    fi
  fi
  env_script="$("$binary" shellenv bash)" || die "Failed to initialize Homebrew"
  eval "$env_script"
  export PATH="$HOME/.local/bin:$PATH"
  brew --version || die "Homebrew unavailable"
  brew update || die "brew update failed"
  brew upgrade --no-ask || die "brew upgrade failed"
}

brew_install_missing() {
  local kind="$1" package="$2"
  if ! brew list "--$kind" --versions "$package" >/dev/null 2>&1; then
    brew install --no-ask "--$kind" "$package" || die "Installation failed: $package"
  fi
}

mac_cli() {
  local package="$1" binary="$2" option="${3:---version}" kind="${4:-formula}"
  if ! "$binary" "$option" >/dev/null 2>&1; then
    brew_install_missing "$kind" "$package"
    hash -r
    "$binary" "$option" >/dev/null || die "Command unavailable: $binary $option"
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
    die "Existing Compose plugin is non-functional: $plugin_dir/docker-compose"
  fi
  if ! docker-compose docker-cli-plugin-metadata >/dev/null 2>&1; then
    brew_install_missing formula docker-compose
    binary="$(brew --prefix docker-compose)/bin/docker-compose"
  else
    binary="$(command -v docker-compose)"
  fi
  [[ -x "$binary" ]] || die "Compose plugin not found: $binary"
  mkdir -p "$plugin_dir"
  ln -s "$binary" "$plugin_dir/docker-compose"
  docker compose version || die "Docker Compose unavailable"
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

  work="$(mktemp -d)" || die "Failed to create temporary directory for Guitar Pro"
  trap 'rm -rf "$work"' EXIT
  trap 'exit 1' HUP INT TERM
  pkg="$work/guitar-pro-8.pkg"
  curl -fsSL --proto '=https' --connect-timeout 30 --max-time 1800 \
    https://downloads.guitar-pro.com/gp8/stable/guitar-pro-8-setup.pkg -o "$pkg" ||
    die "Failed to download Guitar Pro"
  signature="$(LC_ALL=C /usr/sbin/pkgutil --check-signature "$pkg")" &&
    grep -Eq '^[[:space:]]*1[.] Developer ID Installer: Arobas Music [(]4S4DG3MFJC[)][[:space:]]*$' <<< "$signature" ||
    die "Guitar Pro Arobas Music signature not verified"
  /usr/sbin/spctl --assess --type install "$pkg" ||
    die "Guitar Pro Gatekeeper validation failed"
  sudo /usr/sbin/installer -pkg "$pkg" -target / ||
    die "Guitar Pro installation failed"
  [[ -d "/Applications/Guitar Pro 8.app" ]] || die "Guitar Pro 8 not found after installation"
)

init_homebrew
mac_cli git git
mac_cli gh gh
mac_cli neovim nvim
mac_cli 1password-cli op --version cask
prepare_service_account
mac_cli node node
npm --version >/dev/null || die "npm required for Mason"
if ! python3 -c 'import venv, ensurepip' >/dev/null 2>&1; then
  brew_install_missing formula python
  python_prefix="$(brew --prefix python)"
  export PATH="$python_prefix/bin:$PATH"
  python3 -c 'import venv, ensurepip' || die "Python with venv required"
fi

# LibreSSL provided by macOS does not support pkey -check.
if ! openssl pkey -help 2>&1 | grep -w check >/dev/null; then
  OPENSSL_BIN="$(brew --prefix openssl)/bin/openssl"
  if [[ ! -x "$OPENSSL_BIN" ]]; then
    brew_install_missing formula openssl
  fi
  "$OPENSSL_BIN" pkey -help 2>&1 | grep -w check >/dev/null || die "OpenSSL pkey -check required"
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
