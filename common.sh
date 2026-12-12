#!/usr/bin/env bash

init_colors() {
  if [[ -t 1 ]] && tput setaf 1 >/dev/null 2>&1 && tput sgr0 >/dev/null 2>&1; then
      RED=$(tput setaf 1)
      GREEN=$(tput setaf 2)
      ORANGE=$(tput setaf 208)
      BLUE=$(tput setaf 67)
      GRAY=$(tput setaf 244)
      RESET=$(tput sgr0)
  else
      RED="" GREEN="" ORANGE="" BLUE="" GRAY="" RESET=""
  fi
}

log_box() {
    local title="  $1"
    local color="${2:-$BLUE}"
    local fd="${3:-1}"
    local inner_width=78
    local pad_len=$(( inner_width - ${#title} ))
    local border pad
    printf -v border '%*s' "$inner_width" ''
    border=${border// /─}
    printf -v pad '%*s' "$pad_len" ''

    printf "\n%s┌%s┐\n│%s%s│\n└%s┘%s\n\n" "$color" "$border" "$title" "$pad" "$border" "$RESET" >&"$fd"
}

log_banner() {
    local title=" $1 "
    local color="${2:-$BLUE}"
    local width=80
    local line
    printf -v line '%*s' "$width" ''
    line=${line// /═}

    printf "\n%s%s\n  %s\n%s%s\n\n" "$color" "$line" "$title" "$line" "$RESET"
}

log_green() {
  printf "%s%b%s\n" "$GREEN" "$*" "$RESET" ;
}

log_orange() {
  printf "%s%b%s\n" "$ORANGE" "$*" "$RESET" >&2;
}

# Public logging helper retained for platform scripts.
# shellcheck disable=SC2329
log_red() {
  printf "%s%b%s\n" "$RED" "$*" "$RESET" >&2;
}

log_blue() {
  printf "%s%b%s\n" "$BLUE" "$*" "$RESET" ;
}

log_gray() {
  printf "%s%b%s\n" "$GRAY" "$*" "$RESET" ;
}

log_ignored()   {
  log_gray "[IGNORED]\t${*}"
}

log_info() {
  log_blue "[INFO]\t${*}"
}

log_warn() {
  log_orange "[WARNING]\t${*}"
}

log_err()  {
  log_box "[ERROR]  ${*}" "$RED" 2
}

log_success()   {
  log_green "[SUCCESS]\t${*}"
}

log() {
  log_banner "${*}" "${BLUE}"
}

die() {
  log_err "$*"
  exit 1
}

require_file() {
  [[ -f "$1" ]] || die "Fichier introuvable : $1"
}

link_config() {
  local source="$1"
  local target="$2"
  local backup

  require_file "$source"
  mkdir -p "$(dirname "$target")"

  # Le lien existe déjà et pointe au bon endroit
  if [[ -L "$target" && "$(readlink "$target")" == "$source" ]]; then
    log_ignored "$target"
    return
  fi

  # Conserver aussi un éventuel lien SSH fourni par l’utilisateur.
  if [[ -L "$target" && "$target" != "$HOME/.ssh/config" ]]; then
    rm -- "$target"
  # Un fichier ou dossier existant est sauvegardé
  elif [[ -e "$target" || -L "$target" ]]; then
    backup="${target}.bak.$(date +%Y%m%d-%H%M%S)"
    while [[ -e "$backup" || -L "$backup" ]]; do backup="$backup.bak"; done
    mv -- "$target" "$backup"
    log_info "backup done: $target -> $backup"
  fi

  ln -s -- "$source" "$target"
  log_info "Link done: $source -> $target"
}

# Le sous-shell limite le umask, les variables sensibles et le nettoyage.
provision_key() (
  set +x
  umask 077
  local target="$1" reference="$2" type="$3" candidate work algorithm
  if [[ -L "$target" || ( -e "$target" && ! -f "$target" ) ]]; then
    die "Chemin de clé inattendu : $target"
  fi
  work="$(mktemp -d "$target.tmp.XXXXXX")"
  trap 'rm -rf "$work"' EXIT
  trap 'exit 1' HUP INT TERM
  if [[ -f "$target" ]]; then
    candidate="$target"
    chmod 600 "$candidate"
  else
    candidate="$work/private"
    if [[ -z "${OP_SERVICE_ACCOUNT_TOKEN:-}" ]] || ! op read "$reference" </dev/null >"$candidate" 2>/dev/null; then
      log_warn "Clé absente : $target. Vérifier le coffre, les droits et la référence $reference puis relancer."
      exit 0
    fi
    chmod 600 "$candidate"
  fi

  if [[ "$type" == pem ]]; then
    openssl pkey -in "$candidate" -passin pass: -noout -check >/dev/null 2>&1 ||
      die "Clé Synology invalide ou protégée : $target"
  else
    ssh-keygen -y -P '' -f "$candidate" >"$work/public" 2>/dev/null ||
      die "Clé SSH invalide ou protégée : $target. Vérifier manuellement."
    read -r algorithm _ <"$work/public"
    [[ "$algorithm" == "$type" ]] || die "Type de clé inattendu : $target"
    if [[ -L "$target.pub" || ( -e "$target.pub" && ! -f "$target.pub" ) ]]; then
      die "Chemin de clé publique inattendu : $target.pub"
    fi
    if [[ -f "$target.pub" ]]; then
      [[ "$(awk 'NR==1 {print $1,$2}' "$work/public")" == "$(awk 'NR==1 {print $1,$2}' "$target.pub")" ]] ||
        die "Clé publique différente : $target.pub. Vérifier manuellement."
    fi
  fi

  # Un lien physique échoue si un fichier est apparu pendant la validation.
  if [[ "$candidate" != "$target" ]]; then
    ln "$candidate" "$target"
    log_info "Clé validée et installée : $target"
  else
    log_ignored "Clé existante validée : $target"
  fi
  if [[ "$type" != pem ]]; then
    if [[ ! -f "$target.pub" ]]; then
      ln "$work/public" "$target.pub"
    fi
    chmod 644 "$target.pub"
  fi
)
