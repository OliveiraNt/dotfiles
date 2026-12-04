typeset _dotfiles_ca_bundle="${AWS_CA_BUNDLE:-$HOME/ca_bundle/ca_bundle.crt}"
if [[ -f "$_dotfiles_ca_bundle" ]]; then
  export AWS_CA_BUNDLE="$_dotfiles_ca_bundle"
  export NODE_EXTRA_CA_CERTS="${NODE_EXTRA_CA_CERTS:-$_dotfiles_ca_bundle}"
fi

proxy-on() {
  local proxy_host="${1:-proxynew.itau:8080}"
  local proxy_user="${ITAU_PROXY_USERNAME:-}"
  local proxy_password encoded_user encoded_password proxy_url

  if [[ -z "$proxy_user" ]]; then
    read -r "proxy_user?Usuário do proxy: "
  fi
  [[ -n "$proxy_user" ]] || { echo 'Usuário não informado; proxy não ativado.' >&2; return 1; }

  read -r -s "proxy_password?Senha do proxy: "
  echo
  [[ -n "$proxy_password" ]] || { echo 'Senha não informada; proxy não ativado.' >&2; return 1; }

  encoded_user="${proxy_user//\%/%25}"
  encoded_user="${encoded_user//\@/%40}"
  encoded_user="${encoded_user//\:/%3A}"
  encoded_user="${encoded_user//\//%2F}"
  encoded_user="${encoded_user//\?/%3F}"
  encoded_user="${encoded_user//\#/%23}"
  encoded_user="${encoded_user//\&/%26}"
  encoded_user="${encoded_user//\=/%3D}"
  encoded_user="${encoded_user//\+/%2B}"

  encoded_password="${proxy_password//\%/%25}"
  encoded_password="${encoded_password//\@/%40}"
  encoded_password="${encoded_password//\:/%3A}"
  encoded_password="${encoded_password//\//%2F}"
  encoded_password="${encoded_password//\?/%3F}"
  encoded_password="${encoded_password//\#/%23}"
  encoded_password="${encoded_password//\[/\%5B}"
  encoded_password="${encoded_password//\]/\%5D}"
  encoded_password="${encoded_password//\&/%26}"
  encoded_password="${encoded_password//\;/%3B}"
  encoded_password="${encoded_password//\=/%3D}"
  encoded_password="${encoded_password//\+/%2B}"
  unset proxy_password

  proxy_url="http://${encoded_user}:${encoded_password}@${proxy_host}"
  unset encoded_user encoded_password proxy_user
  export HTTP_PROXY="$proxy_url" HTTPS_PROXY="$proxy_url" FTP_PROXY="$proxy_url" ALL_PROXY="$proxy_url"
  export http_proxy="$proxy_url" https_proxy="$proxy_url" ftp_proxy="$proxy_url" all_proxy="$proxy_url"
  export NO_PROXY='localhost,127.0.0.1,::1'
  export no_proxy="$NO_PROXY"
  echo "Proxy ativado: $proxy_host"
}

proxy-off() {
  unset HTTP_PROXY HTTPS_PROXY FTP_PROXY ALL_PROXY
  unset http_proxy https_proxy ftp_proxy all_proxy NO_PROXY no_proxy
  echo 'Proxy desativado'
}

proxy-status() {
  if [[ -n "${HTTPS_PROXY:-}${https_proxy:-}" ]]; then
    echo 'Proxy ativo'
  else
    echo 'Proxy desativado'
  fi
}

[[ -f "$HOME/.local/share/itau-xp9-env.sh" ]] && source "$HOME/.local/share/itau-xp9-env.sh"