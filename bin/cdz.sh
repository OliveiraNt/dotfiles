#!/usr/bin/env bash

for tool in fd fzf zellij; do
  command -v "$tool" >/dev/null 2>&1 || exit 127
done

dir="$(fd . "$HOME" --type d --hidden --exclude '.*' | fzf --height=40% --reverse --preview 'ls -la {}' --query "${1:-}")" || exit $?
[[ -n "$dir" ]] || exit 0

session="$(basename "$dir")"
session="${session:0:20}"
if zellij list-sessions 2>/dev/null | grep -Fxq -- "$session"; then
  exec zellij attach "$session"
fi

cd -- "$dir" && exec zellij --session "$session"