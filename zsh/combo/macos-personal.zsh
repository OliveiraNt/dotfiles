export KB_CODE_DIR="${KB_CODE_DIR:-$HOME/projects/mvp-plataforma-stackspot/kb-code}"
typeset _dotfiles_zscaler_cert="${NODE_EXTRA_CA_CERTS:-$HOME/.certs/zscaler-root.pem}"
[[ -f "$_dotfiles_zscaler_cert" ]] && export NODE_EXTRA_CA_CERTS="$_dotfiles_zscaler_cert"