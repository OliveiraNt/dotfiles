#!/usr/bin/env bash
set -eu

usage() {
  printf 'Uso: %s [--uninstall]\n' "${0##*/}"
}

uninstall=0
while (($#)); do
  case "$1" in
    --uninstall)
      uninstall=1
      shift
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

dotfiles_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
bin_dir="${DOTFILES_BIN_DIR:-${DOTFILES_INSTALL_HOME:-$HOME}/.local/bin}"
shopt -s nullglob
scripts=("$dotfiles_dir"/bin/*.sh)

if (( ${#scripts[@]} == 0 )); then
  echo "Nenhum script encontrado em $dotfiles_dir/bin." >&2
  exit 1
fi

remove_stale_links() {
  [[ -d "$bin_dir" ]] || return 0
  local link link_target
  for link in "$bin_dir"/*; do
    [[ -L "$link" ]] || continue
    link_target="$(readlink "$link")"
    case "$link_target" in
      "$dotfiles_dir"/bin/*.sh)
        if [[ ! -e "$link_target" ]]; then
          rm -- "$link"
          printf 'Comando obsoleto removido: %s\n' "$link"
        fi
        ;;
    esac
  done
}

remove_stale_links

if (( uninstall )); then
  for script in "${scripts[@]}"; do
    name="$(basename "$script" .sh)"
    target="$bin_dir/$name"
    if [[ -L "$target" && "$(readlink "$target")" == "$script" ]]; then
      rm -- "$target"
      printf 'Comando removido: %s\n' "$target"
    elif [[ -e "$target" || -L "$target" ]]; then
      printf 'Mantido (não pertence a este repositório): %s\n' "$target"
    fi
  done
  exit 0
fi

mkdir -p "$bin_dir"
for script in "${scripts[@]}"; do
  name="$(basename "$script" .sh)"
  target="$bin_dir/$name"
  chmod +x "$script"

  if [[ -L "$target" && "$(readlink "$target")" == "$script" ]]; then
    printf 'Comando já instalado: %s\n' "$target"
    continue
  fi

  if [[ -e "$target" || -L "$target" ]]; then
    timestamp="$(date +%Y%m%d-%H%M%S)"
    backup="$target.backup.$timestamp"
    suffix=0
    while [[ -e "$backup" || -L "$backup" ]]; do
      ((suffix += 1))
      backup="$target.backup.$timestamp.$suffix"
    done
    mv -- "$target" "$backup"
    printf 'Backup criado: %s\n' "$backup"
  fi

  ln -s "$script" "$target"
  printf 'Comando instalado: %s -> %s\n' "$target" "$script"
done

case ":${PATH:-}:" in
  *":$bin_dir:"*) ;;
  *) printf 'Aviso: adicione %s ao PATH para usar os comandos no terminal.\n' "$bin_dir" >&2 ;;
esac