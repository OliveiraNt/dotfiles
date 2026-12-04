#!/usr/bin/env bash

command -v fzf >/dev/null 2>&1 || exit 127
ns="$(kubectl get ns -o jsonpath='{.items[*].metadata.name}' | tr ' ' '\n' | fzf --height=40% --reverse --border --prompt='Select namespace: ')" || exit $?
[[ -n "$ns" ]] || exit 0
kubectl config set-context --current --namespace="$ns"