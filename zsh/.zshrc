export DOTFILES="${${(%):-%x}:A:h:h}"

path_prepend() {
  [[ -d "$1" ]] || return 0
  case ":$PATH:" in
    *":$1:"*) ;;
    *) PATH="$1:$PATH" ;;
  esac
}

path_prepend "$HOME/bin"
path_prepend "$HOME/.local/bin"

case "${OSTYPE:-}" in
  darwin*) DOTFILES_OS=macos ;;
  linux*) DOTFILES_OS=linux ;;
  *) DOTFILES_OS=unknown ;;
esac

if [[ -z "${DOTFILES_PROFILE:-}" && -f "$HOME/.config/dotfiles/profile" ]]; then
  DOTFILES_PROFILE="$(<"$HOME/.config/dotfiles/profile")"
fi
case "${DOTFILES_PROFILE:-personal}" in
  personal|work) ;;
  *) DOTFILES_PROFILE=personal ;;
esac
export DOTFILES_PROFILE

setopt auto_list auto_menu case_glob list_types glob_complete menu_complete
setopt complete_in_word complete_aliases

zstyle ':completion:*' verbose 'yes'
zstyle ':completion:*' show-completer
zstyle ':completion:*:default' list-colors ${(s.:.)ZLS_COLORS}
zstyle ':completion:*' menu select=3 _complete _ignored _approximate
zstyle ':completion:*' select-prompt '%S zsh: Seleção atual = %p %s'
zstyle ':completion:*:options' description 'yes'
zstyle ':completion:*:options' auto-description '%d'
zstyle ':completion:*:corrections' format '%Bzsh: %d (erros: %e)%b'
zstyle ':completion:*:descriptions' format '%U%B%d%b%u'
zstyle ':completion:*:warnings' format '%Bzsh: Inválido como: %d%b'
zstyle ':completion:*:matches' groups 'yes'
zstyle ':completion:*' list-grouped
zstyle ':completion:*' group-name ''
zstyle ':completion:*:*:-command-:*' group-order commands builtins
zstyle ':completion:incremental:*' completer _complete _correct
zstyle ':completion:*' completer _complete _prefix _match _approximate
zstyle ':completion:*:expand:*' tag-order all-expansions
zstyle ':completion:*:approximate:*' max-errors 2 numeric
zstyle ':completion:*' expand 'yes'
zstyle ':completion:*' squeeze-slashes 'yes'
zstyle ':completion:*' expand prefix suffix
zstyle ':completion:*' preserve-prefix '//[^ /]##/'
zstyle ':completion:*:match:*' original only
zstyle ':completion:*:cd:*' ignore-parents parent pwd
zstyle ':completion:*:rm:*' ignore-line 'yes'
zstyle ':completion:*:cp:*' ignore-line 'yes'
zstyle ':completion:*:mv:*' ignore-line 'yes'
zstyle ':completion:*:complete:*' matcher-list '' 'm:{a-zA-Z}={A-Za-z}'
zstyle ':completion:*:complete-extended:*' matcher 'r:|[.,_-]=* r:|=*'
zstyle ':completion:*:functions' ignored-patterns '_*'
zstyle ':completion:*:*:kill:*' menu yes select
zstyle ':completion:*:kill:*' force-list always

zmodload -i zsh/complete
zmodload -i zsh/mapfile
zmodload -i zsh/mathfunc
zmodload -i zsh/complist

alias zshconfig='code ~/.zshrc'
alias ls='ls -F'
alias rm='rm -iv'
alias cp='cp -v'
alias mv='mv -v'
alias mkdir='mkdir -pv'
alias spf='spf --fix-config-file -c ~/.config/superfile.toml'
alias dcsl='echo "ESSE COMANDO NÂO DEVE SER UTILIZADO"'
alias k='kubectl'

if [[ -f "$DOTFILES/zsh/os/$DOTFILES_OS.zsh" ]]; then
  source "$DOTFILES/zsh/os/$DOTFILES_OS.zsh"
fi
if [[ -f "$DOTFILES/zsh/profile/$DOTFILES_PROFILE.zsh" ]]; then
  source "$DOTFILES/zsh/profile/$DOTFILES_PROFILE.zsh"
fi
if [[ -f "$DOTFILES/zsh/combo/$DOTFILES_OS-$DOTFILES_PROFILE.zsh" ]]; then
  source "$DOTFILES/zsh/combo/$DOTFILES_OS-$DOTFILES_PROFILE.zsh"
fi

_kctx_config="$HOME/.kube/kctx/config"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"
case ":$KUBECONFIG:" in
  *":$_kctx_config:"*) ;;
  *) KUBECONFIG="$KUBECONFIG:$_kctx_config" ;;
esac
unset _kctx_config

autoload -Uz compinit promptinit
compinit
promptinit

export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
if [[ -s "$NVM_DIR/nvm.sh" ]]; then
  source "$NVM_DIR/nvm.sh"
elif [[ -n "${HOMEBREW_PREFIX:-}" && -s "$HOMEBREW_PREFIX/opt/nvm/nvm.sh" ]]; then
  source "$HOMEBREW_PREFIX/opt/nvm/nvm.sh"
fi
if [[ -n "${HOMEBREW_PREFIX:-}" && -s "$HOMEBREW_PREFIX/opt/nvm/etc/bash_completion.d/nvm" ]]; then
  source "$HOMEBREW_PREFIX/opt/nvm/etc/bash_completion.d/nvm"
fi

if command -v fzf >/dev/null 2>&1 && fzf --zsh >/dev/null 2>&1; then
  source <(fzf --zsh)
elif [[ -f "$HOME/.fzf.zsh" ]]; then
  source "$HOME/.fzf.zsh"
fi

if command -v rex >/dev/null 2>&1; then
  eval "$(rex completion zsh 2>/dev/null)"
fi

if command -v starship >/dev/null 2>&1; then
  eval "$(starship init zsh)"
fi

export EDITOR="${EDITOR:-code --wait}"
export VISUAL="${VISUAL:-$EDITOR}"

typeset _dotfiles_local_config="${DOTFILES_LOCAL_CONFIG:-$HOME/.zshrc.local}"
[[ -f "$_dotfiles_local_config" ]] && source "$_dotfiles_local_config"
