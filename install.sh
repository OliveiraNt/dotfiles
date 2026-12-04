#!/usr/bin/env bash
set -eu

usage() {
  printf 'Uso: %s [--profile personal|work]\n' "${0##*/}"
}

profile=personal
while (($#)); do
  case "$1" in
    --profile)
      (($# >= 2)) || { usage >&2; exit 2; }
      profile=$2
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
done

case "$profile" in
  personal|work) ;;
  *) printf 'Perfil inválido: %s (use personal ou work).\n' "$profile" >&2; exit 2 ;;
esac

dotfiles_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
install_home="${DOTFILES_INSTALL_HOME:-$HOME}"

backup_if_present() {
  local target=$1 timestamp backup suffix=0
  [[ -e "$target" || -L "$target" ]] || return 0
  timestamp="$(date +%Y%m%d-%H%M%S)"
  backup="$target.backup.$timestamp"
  while [[ -e "$backup" || -L "$backup" ]]; do
    ((suffix += 1))
    backup="$target.backup.$timestamp.$suffix"
  done
  mv -- "$target" "$backup"
  printf 'Backup criado: %s\n' "$backup"
}

install_link() {
  local source=$1 target=$2
  backup_if_present "$target"
  ln -s "$source" "$target"
  printf 'Link criado: %s -> %s\n' "$target" "$source"
}

mkdir -p "$install_home/.config/dotfiles"
install_link "$dotfiles_dir/zsh/.zshrc" "$install_home/.zshrc"
install_link "$dotfiles_dir/starship/starship.toml" "$install_home/.config/starship.toml"
backup_if_present "$install_home/.config/dotfiles/profile"
printf '%s\n' "$profile" > "$install_home/.config/dotfiles/profile"
printf 'Perfil ativo: %s\n' "$profile"
DOTFILES_INSTALL_HOME="$install_home" bash "$dotfiles_dir/install-bin.sh"