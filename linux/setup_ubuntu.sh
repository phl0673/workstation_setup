#!/usr/bin/env bash

echo ""
echo "          .--."
echo "         |o_o |"
echo "         |:_/ |"
echo "        //   \\ \\"
echo "       (|     | )"
echo "      /'\\_   _/\`\\"
echo "      \\___)=(___/"
echo ""
echo "   U B U N T U"
echo "     S E T U P"
echo ""

# https://docs.docker.com/engine/install/ubuntu/
for package in docker.io docker-compose docker-compose-v2 docker-doc docker-buildx podman-docker containerd runc; do
  if [[ "$(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null)" == installed ]]; then
    die "Docker conflict: check package $package before rerunning"
  fi
done

configure_ubuntu_region() {
  local keyboard=/etc/default/keyboard settings
  log "Configuring Ubuntu regional settings"
  sudo env DEBIAN_FRONTEND=noninteractive apt install -y locales keyboard-configuration console-setup
  sudo locale-gen en_US.UTF-8
  sudo update-locale --reset LANG=en_US.UTF-8 LANGUAGE=en_US:en

  # X and the console share this file. KMAP can override XKB settings.
  settings="$(awk '
    !/^[[:space:]]*(KMAP|XKBLAYOUT|XKBVARIANT)[[:space:]]*=/
    END {
      print "XKBLAYOUT=\"fr\""
      print "XKBVARIANT=\"\""
    }
  ' "$keyboard")"
  if [[ "$settings" != "$(< "$keyboard")" ]]; then
    printf '%s\n' "$settings" | sudo tee "$keyboard" >/dev/null
  fi
  sudo setupcon --keyboard-only --save-only
}

install_ubuntu_services() {
  local docker_arch service installer_user user_groups
  configure_ubuntu_region
  log "Installing Ubuntu services"

  if [[ ! -f /etc/apt/sources.list.d/docker.sources && ! -f /etc/apt/sources.list.d/docker.list ]]; then
    sudo install -m 0755 -d /etc/apt/keyrings
    sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    sudo chmod a+r /etc/apt/keyrings/docker.asc
    docker_arch="$(dpkg --print-architecture)"
    sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<SOURCES
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${UBUNTU_CODENAME:-${VERSION_CODENAME:?}}
Components: stable
Architectures: $docker_arch
Signed-By: /etc/apt/keyrings/docker.asc
SOURCES
    sudo apt update
  fi
  sudo apt install -y openssh-server samba
  sudo systemctl enable --now ssh smbd
  sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin \
    docker-compose-plugin
  sudo systemctl enable --now containerd docker
  for service in ssh smbd containerd docker; do
    sudo systemctl is-enabled --quiet "$service"
    sudo systemctl is-active --quiet "$service"
  done
  sudo docker info >/dev/null
  sudo docker compose version

  installer_user="$(id -un)"
  if [[ "$EUID" == 0 && -n "${SUDO_USER:-}" ]]; then
    installer_user="$SUDO_USER"
  fi
  # Query the account rather than the current session's groups.
  user_groups="$(id -nG -- "$installer_user")"
  if [[ "$installer_user" != root && " $user_groups " != *" docker "* ]]; then
    log_warn "The docker group grants root-equivalent privileges."
    sudo usermod -aG docker -- "$installer_user"
    log_info "Added $installer_user to the docker group. Log out and log back in to activate this access."
  fi

  sudo systemctl set-default multi-user.target
  log_success "Ubuntu services installed and console boot configured"
}
