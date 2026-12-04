#!/usr/bin/env bash

all=0
for arg in "$@"; do
  case "$arg" in
    -a|--all) all=1 ;;
    -h|--help)
      echo 'Uso: aws-login [-a|--all]'
      exit 0
      ;;
  esac
done

config_file="${AWS_CONFIG_FILE:-$HOME/.aws/config}"
if [[ ! -f "$config_file" ]]; then
  echo "Arquivo de config não encontrado: $config_file" >&2
  exit 1
fi

list="$(awk '
  /^[ \t]*\[/ {
    name = $0
    gsub(/^[ \t]*\[[ \t]*|[ \t]*\][ \t]*$/, "", name)
    if (name ~ /^profile[ \t]+/) sub(/^profile[ \t]+/, "", name)
    else if (name != "default") name = ""
    next
  }
  name != "" && /^[ \t]*(sso_start_url|sso_session)[ \t]*=/ {
    if (!(name in seen)) { seen[name] = 1; print name }
  }
' "$config_file")"
sso_profiles=()
while IFS= read -r profile; do
  [[ -n "$profile" ]] && sso_profiles+=("$profile")
done <<< "$list"

if (( ${#sso_profiles[@]} == 0 )); then
  echo "Nenhum profile SSO encontrado em $config_file."
  exit 1
fi

selected=()
if (( all )); then
  selected=("${sso_profiles[@]}")
elif command -v fzf >/dev/null 2>&1; then
  picked="$(printf '%s\n' "${sso_profiles[@]}" | fzf --multi \
    --prompt='AWS profiles> ' \
    --header='TAB: marcar/desmarcar | CTRL-A: marcar todos | ENTER: confirmar' \
    --bind 'ctrl-a:select-all')" || picked=''
  while IFS= read -r profile; do
    [[ -n "$profile" ]] && selected+=("$profile")
  done <<< "$picked"
else
  i=1
  echo 'Profiles SSO disponíveis:'
  for profile in "${sso_profiles[@]}"; do
    printf '  %2d) %s\n' "$i" "$profile"
    ((i++))
  done
  printf 'Selecione os números (ex: 1 3 4), "a" para todos ou ENTER para cancelar: '
  read -r choice
  if [[ "$choice" == a || "$choice" == all ]]; then
    selected=("${sso_profiles[@]}")
  else
    choice="${choice//,/ }"
    IFS=' ' read -r -a indexes <<< "$choice"
    for idx in "${indexes[@]}"; do
      if [[ ! "$idx" =~ ^[0-9]+$ ]]; then
        printf 'Ignorando opção inválida: %s\n' "$idx" >&2
        continue
      fi
      index=$((10#$idx))
      if (( index < 1 || index > ${#sso_profiles[@]} )); then
        printf 'Ignorando opção inválida: %s\n' "$idx" >&2
        continue
      fi
      selected+=("${sso_profiles[$((index - 1))]}")
    done
  fi
fi

if (( ${#selected[@]} == 0 )); then
  echo 'Nenhum profile selecionado.'
  exit 0
fi

ok=()
failed=()
for profile in "${selected[@]}"; do
  echo
  echo '======================================='
  echo "AWS SSO LOGIN: $profile"
  echo '======================================='
  if aws sso login --profile "$profile"; then
    echo "✓ Login successful: $profile"
    ok+=("$profile")
  else
    echo "✗ Login failed: $profile"
    failed+=("$profile")
  fi
done
echo
echo "AWS SSO login finished. Sucesso: ${#ok[@]} | Falha: ${#failed[@]}"
if (( ${#failed[@]} > 0 )); then
  echo "Falharam: ${failed[*]}"
fi