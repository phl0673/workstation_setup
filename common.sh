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

configure_git_identity() {
  local key value default
  for key in user.name user.email; do
    case "$key" in
      user.name) default=PL ;;
      user.email) default=pl@me.com ;;
    esac
    value="$(git config --global --get "$key")" || {
      [[ $? == 1 ]] || die "Failed to read Git config: $key"
      value=""
    }
    if [[ -z "$value" ]]; then
      git config --global --replace-all "$key" "$default" '^$' || die "Failed to set Git config: $key"
    fi
  done
}

require_file() {
  [[ -f "$1" ]] || die "File not found: $1"
}

remove_dangling_config_link() {
  local link="$1"
  local former_target

  [[ -L "$link" && ! -e "$link" ]] || return 0
  # Keep trailing newlines in the link target for the diagnostic.
  if ! former_target="$(readlink "$link" && printf '.')"; then
    log_err "Failed to read obsolete link: $link"
    return 1
  fi
  former_target="${former_target%$'\n.'}"
  if ! rm -- "$link"; then
    log_err "Failed to remove obsolete link: $link"
    return 1
  fi
  obsolete_config_links_removed=$((obsolete_config_links_removed + 1))
  printf 'Removed obsolete link: %q -> %q\n' "$link" "$former_target"
}

cleanup_config_backups() {
  local target="$1"
  local directory="${target%/*}"
  local backup failed=0

  if [[ ! -r "$directory" || ! -x "$directory" ]]; then
    log_err "Failed to read backups directory: $directory"
    return 1
  fi
  for backup in "$target".bak.*; do
    remove_dangling_config_link "$backup" || failed=1
  done
  return "$failed"
}

config_link_matches() {
  local source="$1" target="$2"
  local actual

  [[ -f "$source" && -L "$target" && -e "$target" ]] &&
    actual="$(readlink "$target" && printf '.')" &&
    [[ "$actual" == "$source"$'\n.' ]]
}

validate_config_link() {
  config_link_matches "$1" "$2" && return 0
  log_err "Invalid configuration link: $2 (expected: $1)"
  return 1
}

link_config() {
  local source="$1"
  local target="$2"
  local backup

  require_file "$source"
  mkdir -p "$(dirname "$target")"
  remove_dangling_config_link "$target" || die "Failed to deploy: $target"

  # Link already exists and points to the right target
  if config_link_matches "$source" "$target"; then
    log_ignored "$target"
    return
  fi

  # Also preserve any user-provided SSH config symlink.
  if [[ -L "$target" && "$target" != "$HOME/.ssh/config" ]]; then
    rm -- "$target"
  # Back up an existing file or directory
  elif [[ -e "$target" || -L "$target" ]]; then
    backup="${target}.bak.$(date +%Y%m%d-%H%M%S)"
    while [[ -e "$backup" || -L "$backup" ]]; do backup="$backup.bak"; done
    mv -- "$target" "$backup"
    log_info "Backup created: $target -> $backup"
  fi

  ln -s -- "$source" "$target"
  log_info "Link created: $source -> $target"
}

service_account_valid() {
  set +x
  [[ -n "${OP_SERVICE_ACCOUNT_TOKEN:-}" && "$OP_SERVICE_ACCOUNT_TOKEN" != *[[:space:]]* ]] &&
    op vault get cli-access-only </dev/null >/dev/null 2>&1
}

# Atomic write after validation, without passing the token as an external argument.
save_service_account() (
  set +x
  umask 077
  local tmp
  tmp="$(mktemp "$1.tmp.XXXXXX")" || exit 1
  trap 'rm -f "$tmp"' EXIT
  trap 'exit 1' HUP INT TERM
  builtin printf '%s\n' "$OP_SERVICE_ACCOUNT_TOKEN" > "$tmp" &&
    chmod 600 "$tmp" && mv -f "$tmp" "$1"
)

prepare_service_account() {
  set +x
  local dir="$HOME/.config/1password" file
  file="$dir/service-account-token"
  command -v op >/dev/null || die "1Password CLI unavailable"
  # Connect variables take precedence over the service account.
  unset OP_CONNECT_HOST OP_CONNECT_TOKEN
  [[ ! -L "$dir" ]] || die "Unexpected symlink: $dir"
  (umask 077; mkdir -p "$dir") && [[ -O "$dir" ]] && chmod 700 "$dir" ||
    die "Insecure 1Password directory: $dir"
  [[ ! -L "$file" ]] || die "Unexpected symlink: $file"
  if [[ -e "$file" ]]; then
    [[ -f "$file" && -O "$file" ]] && chmod 600 "$file" ||
      die "Insecure token file: $file"
  fi

  export OP_SERVICE_ACCOUNT_TOKEN
  local supplied="${OP_SERVICE_ACCOUNT_TOKEN:-}"
  if ! service_account_valid; then
    OP_SERVICE_ACCOUNT_TOKEN=""
    if [[ -s "$file" ]]; then
      OP_SERVICE_ACCOUNT_TOKEN="$(< "$file")"
    fi
    # op does not guarantee distinct exit codes for network vs permission errors.
    if [[ "$OP_SERVICE_ACCOUNT_TOKEN" == "$supplied" ]] || ! service_account_valid; then
      if [[ -n "$supplied" || -s "$file" ]]; then
        die "Unable to access cli-access-only. Check network, 1Password service, and permissions. Token preserved. Retry or provide OP_SERVICE_ACCOUNT_TOKEN."
      fi
      [[ -t 0 ]] || die "Unable to access cli-access-only. Provide OP_SERVICE_ACCOUNT_TOKEN or rerun in a terminal."
      printf '1Password service account token (hidden input): ' >&2
      if ! IFS= read -rs OP_SERVICE_ACCOUNT_TOKEN; then
        printf '\n' >&2
        die "1Password token input interrupted."
      fi
      printf '\n' >&2
      service_account_valid || die "Unable to access cli-access-only. Check network, 1Password service, permissions, and token."
    fi
  fi
  if [[ ! -s "$file" || "$(< "$file")" != "$OP_SERVICE_ACCOUNT_TOKEN" ]]; then
    save_service_account "$file" || die "Failed to save 1Password token."
  fi
  log_success "1Password access to cli-access-only confirmed"
}

# Subshell scopes umask, sensitive variables, and cleanup.
provision_key() (
  set +x
  umask 077
  local target="$1" reference="$2" type="$3" candidate work algorithm
  if [[ -L "$target" || ( -e "$target" && ! -f "$target" ) ]]; then
    die "Unexpected key path: $target"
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
      die "Failed to read from 1Password: $target. Check permissions and reference $reference."
    fi
    chmod 600 "$candidate"
  fi

  if [[ "$type" == pem ]]; then
    "${OPENSSL_BIN:-openssl}" pkey -in "$candidate" -passin pass: -noout -check >/dev/null 2>&1 ||
      die "Invalid or passphrase-protected Synology key: $target"
  else
    ssh-keygen -y -P '' -f "$candidate" >"$work/public" 2>/dev/null ||
      die "Invalid or passphrase-protected SSH key: $target. Check manually."
    read -r algorithm _ <"$work/public"
    [[ "$algorithm" == "$type" ]] || die "Unexpected key type: $target"
    if [[ -L "$target.pub" || ( -e "$target.pub" && ! -f "$target.pub" ) ]]; then
      die "Unexpected public key path: $target.pub"
    fi
    if [[ -f "$target.pub" ]]; then
      [[ "$(awk 'NR==1 {print $1,$2}' "$work/public")" == "$(awk 'NR==1 {print $1,$2}' "$target.pub")" ]] ||
        die "Public key mismatch: $target.pub. Check manually."
    fi
  fi

  # A hard link fails if a file appeared during validation.
  if [[ "$candidate" != "$target" ]]; then
    ln "$candidate" "$target"
    log_info "Key validated and installed: $target"
  else
    log_ignored "Existing key validated: $target"
  fi
  if [[ "$type" != pem ]]; then
    if [[ ! -f "$target.pub" ]]; then
      ln "$work/public" "$target.pub"
    fi
    chmod 644 "$target.pub"
  fi
)

check_npm_cache() {
  local cache foreign
  cache="$(npm config get cache)" || die "Failed to determine npm cache"
  [[ "$cache" == /* ]] || die "Invalid npm cache path: $cache"
  [[ -e "$cache" ]] || return 0
  [[ -d "$cache" ]] || die "Invalid npm cache: $cache"
  foreign="$(find -H "$cache" ! -user "$(id -u)" -print)" ||
    die "Failed to check npm cache ownership: $cache"
  [[ -z "$foreign" ]] ||
    die "npm cache: owner differs from $(id -un) for ${foreign%%$'\n'*}. Check permissions manually."
}
