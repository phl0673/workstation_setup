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
    die "Conflit Docker : vérifier le paquet $package avant de relancer"
  fi
done

configure_ubuntu_region() {
  local keyboard=/etc/default/keyboard settings
  log "Configuration régionale Ubuntu"
  sudo env DEBIAN_FRONTEND=noninteractive apt install -y locales keyboard-configuration console-setup
  sudo locale-gen en_US.UTF-8
  sudo update-locale --reset LANG=en_US.UTF-8 LANGUAGE=en_US:en

  # X et la console partagent ce fichier. KMAP peut remplacer les réglages XKB.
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
  log "Installation des services Ubuntu"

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
  # Interroger le compte plutôt que les groupes de la session en cours.
  user_groups="$(id -nG -- "$installer_user")"
  if [[ "$installer_user" != root && " $user_groups " != *" docker "* ]]; then
    log_warn "Le groupe docker accorde des privilèges équivalents à root."
    sudo usermod -aG docker -- "$installer_user"
    log_info "Ajout de $installer_user au groupe docker. Déconnectez-vous puis reconnectez-vous pour activer cet accès."
  fi

  sudo systemctl set-default multi-user.target
  log_success "Services Ubuntu et démarrage en mode console"
}
