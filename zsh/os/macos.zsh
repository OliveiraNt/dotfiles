path_prepend "$HOME/Library/Python/3.12/bin"
path_prepend "$HOME/.fzf/bin"
path_prepend "/Applications/Visual Studio Code.app/Contents/Resources/app/bin"
path_prepend "$HOME/Applications/Visual Studio Code.app/Contents/Resources/app/bin"

typeset _dotfiles_brew_prefix
for _dotfiles_brew_prefix in "$HOME/.homebrew" "$HOME/Aplicativos/brew" /opt/homebrew /usr/local; do
  if [[ -x "$_dotfiles_brew_prefix/bin/brew" ]]; then
    eval "$("$_dotfiles_brew_prefix/bin/brew" shellenv)"
    break
  fi
done
export HOMEBREW_CASK_OPTS="--appdir=$HOME/Applications"

typeset _dotfiles_docker_completions="$HOME/.docker/completions"
[[ -d "$_dotfiles_docker_completions" ]] && fpath=("$_dotfiles_docker_completions" $fpath)

typeset _dotfiles_goland_app
for _dotfiles_goland_app in "$HOME/Applications/GoLand.app/Contents/MacOS" "$HOME/Aplicativos/GoLand.app/Contents/MacOS"; do
  path_prepend "$_dotfiles_goland_app"
done

typeset _dotfiles_java_home="$HOME/Library/Java/JavaVirtualMachines/corretto-21.0.11/Contents/Home"
[[ -d "$_dotfiles_java_home" ]] && export JAVA_HOME="$_dotfiles_java_home/"

export M2_HOME="${M2_HOME:-$HOME/maven}"
export MAVEN_OPTS="${MAVEN_OPTS:--Dmaven.wagon.http.ssl.insecure=true -Djavax.net.ssl.trustStoreType=PKCS12 -Daether.connector.https.securityMode=insecure}"
path_prepend "$M2_HOME/bin"

alias ls='ls -FG'
alias unq='xattr -d com.apple.quarantine'