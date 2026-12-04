#!/usr/bin/env bash
set -eu

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$repo_dir/bin/aws-login.sh"
root="$(mktemp -d "${TMPDIR:-/tmp}/test-aws-login.XXXXXX")"
trap 'rm -rf -- "$root"' EXIT

stubs="$root/stubs"
mkdir -p "$stubs"
config="$root/aws-config"
log="$root/aws.log"
bash_bin="$(command -v bash)"

cat > "$config" <<'EOF'
[profile personal]
sso_start_url = https://example.invalid/start

[profile work]
sso_session = work-session
EOF

cat > "$stubs/aws" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_LOG"
EOF

ln -s "$(command -v awk)" "$stubs/awk"
ln -s "$bash_bin" "$stubs/bash"
chmod +x "$stubs/aws"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

: > "$log"
PATH="$stubs" STUB_LOG="$log" AWS_CONFIG_FILE="$config" \
  "$bash_bin" "$script" --all >"$root/all.out" 2>"$root/all.err"
grep -Fq 'sso login --profile personal' "$log" || fail '--all did not log in to the personal profile'
grep -Fq 'sso login --profile work' "$log" || fail '--all did not log in to the work profile'
grep -Fq 'AWS SSO login finished. Sucesso: 2 | Falha: 0' "$root/all.out" || fail 'final summary did not match the work macOS version'

: > "$log"
printf '1 99\n' | PATH="$stubs" STUB_LOG="$log" AWS_CONFIG_FILE="$config" \
  "$bash_bin" "$script" >"$root/numeric.out" 2>"$root/numeric.err"
grep -Fq 'sso login --profile personal' "$log" || fail 'numeric selection did not choose the requested profile'
grep -Fq 'Ignorando opção inválida: 99' "$root/numeric.err" || fail 'invalid numeric selection was not reported'

mkdir -p "$root/fzf-stubs"
cat > "$root/fzf-stubs/fzf" <<'EOF'
#!/usr/bin/env bash
exit 130
EOF
chmod +x "$root/fzf-stubs/fzf"
: > "$log"
PATH="$root/fzf-stubs:$stubs" STUB_LOG="$log" AWS_CONFIG_FILE="$config" \
  "$bash_bin" "$script" >"$root/cancel.out" 2>"$root/cancel.err"
grep -Fq 'Nenhum profile selecionado.' "$root/cancel.out" || fail 'fzf cancellation did not report an empty selection'
[[ ! -s "$log" ]] || fail 'fzf cancellation unexpectedly attempted an AWS login'

printf 'All aws-login checks passed.\n'