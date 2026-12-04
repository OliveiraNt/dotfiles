path_prepend /snap/bin
export GOPATH="${GOPATH:-$HOME/go}"
path_prepend /usr/local/go/bin
path_prepend "$GOPATH/bin"

alias ls='ls -F --color=auto'