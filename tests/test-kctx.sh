#!/usr/bin/env bash
set -eu
unset AWS_SCENARIO
unset KUBECONFIG

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
script="$repo_dir/bin/kctx.sh"
root="$(mktemp -d "${TMPDIR:-/tmp}/test-kctx.XXXXXX")"
trap 'rm -rf -- "$root"' EXIT

stubs="$root/stubs"
mkdir -p "$stubs" "$root/tmp-default" "$root/tmp-regions" "$root/tmp-cancel" "$root/tmp-no-match" "$root/tmp-cache" "$root/tmp-refresh" "$root/tmp-errors" "$root/tmp-partial" "$root/tmp-fallback"

cat > "$stubs/aws" <<'EOF'
#!/usr/bin/env bash
printf 'aws' >> "$STUB_LOG"
printf ' %s' "$@" >> "$STUB_LOG"
printf '\n' >> "$STUB_LOG"

case "$1 $2" in
  "configure list-profiles")
    if [[ "${AWS_SCENARIO:-}" == errors ]]; then
      printf 'dev\nprod\nexpired\ndenied\n'
    elif [[ "${AWS_SCENARIO:-}" == partial-failure ]]; then
      printf 'partial\n'
    elif [[ "${AWS_SCENARIO:-}" == region-fallback ]]; then
      printf 'fallback\n'
    else
      printf 'dev\nprod\n'
    fi
    ;;
  "configure get")
    if [[ "${AWS_SCENARIO:-}" == region-fallback ]]; then
      printf 'eu-west-1\n'
    fi
    ;;
  "ec2 describe-regions")
    profile=''
    region=''
    previous=''
    for arg in "$@"; do
      case "$previous" in
        --profile) profile="$arg" ;;
        --region) region="$arg" ;;
      esac
      previous="$arg"
    done
    if [[ "${AWS_SCENARIO:-}" == region-fallback && "$profile" == fallback && "$region" == us-east-1 ]]; then
      printf '\nAccessDeniedException: region discovery denied\n' >&2
      exit 254
    fi
    printf 'us-east-1 sa-east-1\n'
    ;;
  "eks list-clusters")
    profile=''
    region=''
    previous=''
    for arg in "$@"; do
      case "$previous" in
        --profile) profile="$arg" ;;
        --region) region="$arg" ;;
      esac
      previous="$arg"
    done
    if [[ "${AWS_SCENARIO:-}" == errors ]]; then
      case "$profile" in
        expired)
          printf 'Token has expired\n' >&2
          exit 254
          ;;
        denied)
          printf '\nAccessDeniedException: not authorized to perform eks:ListClusters for arn:aws:sts::123456789012:assumed-role/AWSReservedSSO_Admin_abc/user\n' >&2
          exit 254
          ;;
      esac
    fi
    if [[ "${AWS_SCENARIO:-}" == partial-failure && "$profile" == partial ]]; then
      if [[ "$region" == us-east-1 ]]; then
        printf 'AccessDeniedException: not authorized to list clusters in this region\n' >&2
        exit 254
      fi
      if [[ "$region" == sa-east-1 ]]; then
        printf 'partial-new-cluster\n'
      fi
    fi
    if [[ "$profile/$region" == 'prod/sa-east-1' ]]; then
      printf 'prod-cluster\n'
    fi
    ;;
  "eks update-kubeconfig")
    ;;
esac
EOF

cat > "$stubs/kubectl" <<'EOF'
#!/usr/bin/env bash
printf 'kubectl' >> "$STUB_LOG"
printf ' %s' "$@" >> "$STUB_LOG"
printf '\n' >> "$STUB_LOG"
EOF

cat > "$stubs/fzf" <<'EOF'
#!/usr/bin/env bash
printf 'fzf' >> "$STUB_LOG"
printf ' %s' "$@" >> "$STUB_LOG"
printf '\n' >> "$STUB_LOG"

[[ "${FZF_MODE:-}" == cancel ]] && exit 130

query=''
while (($#)); do
  if [[ "$1" == --query ]]; then
    query="${2:-}"
    shift 2
  else
    shift
  fi
done

input=$(cat)
while IFS= read -r line; do
  case "$line" in
    *"$query"*)
      printf '%s\n' "$line"
      exit 0
      ;;
  esac
done <<< "$input"
exit 0
EOF
chmod +x "$stubs/aws" "$stubs/kubectl" "$stubs/fzf"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

log="$root/aws-kubectl-fzf.log"
help_output=$(PATH="$stubs:$PATH" STUB_LOG="$log" KCTX_DIR="$root/help-kctx" bash "$script" --help)
[[ "$help_output" == *'Usage: kctx'* ]] || fail '--help did not print usage'
[[ ! -s "$log" ]] || fail '--help called an external dependency'

if PATH="$stubs:$PATH" STUB_LOG="$log" KCTX_DIR="$root/invalid-kctx" bash "$script" --unknown >"$root/invalid.out" 2>"$root/invalid.err"; then
  fail 'unknown option unexpectedly succeeded'
else
  status=$?
  [[ "$status" -eq 2 ]] || fail 'unknown option did not exit with status 2'
fi

: > "$log"
if PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-default" KCTX_DIR="$root/default-kctx" \
  bash "$script" --refresh prod-cluster >"$root/default.out" 2>"$root/default.err"; then
  :
else
  cat "$root/default.err" >&2
  cat "$log" >&2
  fail 'filtered kctx invocation failed'
fi
[[ ! -s "$root/default.out" ]] || fail 'status messages were written to stdout'
grep -Fq 'Connecting...' "$root/default.err" || fail 'connection status was not written to stderr'
grep -Fq 'aws ec2 describe-regions' "$log" || fail 'default region discovery did not run'
grep -Fq 'fzf --height=50% --reverse --border --prompt=EKS:  --header=' "$log" || fail 'fzf was not called'
grep -Fq -- '--query prod-cluster' "$log" || fail 'filter was not passed to fzf'
grep -Fq -- '--select-1' "$log" || fail 'fzf select-one option was not passed'
grep -Fq -- '--exit-0' "$log" || fail 'fzf exit-zero option was not passed'
grep -Fq 'aws eks update-kubeconfig --profile prod --region sa-east-1 --name prod-cluster' "$log" || fail 'matching cluster was not connected'
grep -Fq "kubectl --kubeconfig $root/default-kctx/config config use-context prod/sa-east-1/prod-cluster" "$log" || fail 'isolated kubeconfig fallback was not used'
grep -Fq 'Tip: export KUBECONFIG=' "$root/default.err" || fail 'isolated kubeconfig tip was not shown'

: > "$log"
combined_dir="$root/combined-kctx"
combined_kubeconfig="$root/base-kubeconfig:$combined_dir/config"
PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-default" KCTX_DIR="$combined_dir" KCTX_REGIONS='sa-east-1' KUBECONFIG="$combined_kubeconfig" \
  bash "$script" prod-cluster >"$root/combined.out" 2>"$root/combined.err"
grep -Fq 'kubectl config use-context prod/sa-east-1/prod-cluster' "$log" || fail 'combined KUBECONFIG was not used'
if grep -Fq 'kubectl --kubeconfig' "$log"; then
  fail 'combined KUBECONFIG path was overridden'
fi
if grep -Fq 'Tip: export KUBECONFIG=' "$root/combined.err"; then
  fail 'manual KUBECONFIG tip was shown for combined configuration'
fi

: > "$log"
PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-regions" KCTX_DIR="$root/regions-kctx" KCTX_REGIONS='sa-east-1' \
  bash "$script" prod >"$root/regions.out" 2>"$root/regions.err"
if grep -Fq 'aws ec2 describe-regions' "$log"; then
  fail 'KCTX_REGIONS still called describe-regions'
fi
grep -Fq 'aws eks list-clusters --profile dev --region sa-east-1' "$log" || { cat "$log" >&2; fail 'configured region was not used for dev'; }
grep -Fq 'aws eks list-clusters --profile prod --region sa-east-1' "$log" || { cat "$log" >&2; fail 'configured region was not used for prod'; }

: > "$log"
if PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-no-match" KCTX_DIR="$root/no-match-kctx" \
  bash "$script" does-not-exist >"$root/no-match.out" 2>"$root/no-match.err"; then
  fail 'non-matching filter unexpectedly succeeded'
else
  status=$?
  [[ "$status" -eq 1 ]] || fail 'non-matching filter did not exit with status 1'
fi
grep -Fq 'No cluster matches' "$root/no-match.err" || fail 'non-matching filter message was missing'

: > "$log"
if PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-cancel" KCTX_DIR="$root/cancel-kctx" FZF_MODE=cancel \
  bash "$script" >"$root/cancel.out" 2>"$root/cancel.err"; then
  status=0
else
  status=$?
fi
[[ "$status" -eq 0 ]] || fail 'fzf cancellation did not exit with status 0'
if grep -Fq 'aws eks update-kubeconfig' "$log"; then
  fail 'fzf cancellation updated kubeconfig'
fi
[[ -z "$(find "$root/tmp-cancel" -mindepth 1 -maxdepth 1 -print -quit)" ]] || fail 'temporary kctx directory was left behind'

cache_dir="$root/cache-kctx"
mkdir -p "$cache_dir"
: > "$log"
PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-cache" KCTX_DIR="$cache_dir" KCTX_REGIONS='sa-east-1' \
  bash "$script" prod-cluster >"$root/cache.out" 2>"$root/cache.err"
[[ -s "$cache_dir/clusters.tsv" ]] || fail 'first run did not create the cluster cache'
grep -Fq 'aws eks list-clusters' "$log" || fail 'first run did not query EKS clusters'

: > "$log"
PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-cache" KCTX_DIR="$cache_dir" KCTX_REGIONS='sa-east-1' \
  bash "$script" prod-cluster >"$root/cache-hit.out" 2>"$root/cache-hit.err"
if grep -Fq 'aws eks list-clusters' "$log" || grep -Fq 'aws ec2 describe-regions' "$log"; then
  fail 'valid cache still called AWS to list clusters or regions'
fi
grep -Fq 'Using cached cluster list' "$log" || fail 'fzf header did not identify cached data'

: > "$log"
PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-refresh" KCTX_DIR="$cache_dir" KCTX_REGIONS='sa-east-1' KCTX_CACHE_TTL=0 \
  bash "$script" prod-cluster >"$root/expired-cache.out" 2>"$root/expired-cache.err"
grep -Fq 'aws eks list-clusters' "$log" || fail 'zero-hour cache TTL did not expire the cache'

: > "$log"
PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-refresh" KCTX_DIR="$cache_dir" KCTX_REGIONS='sa-east-1' \
  bash "$script" --refresh prod-cluster >"$root/refresh.out" 2>"$root/refresh.err"
grep -Fq 'aws eks list-clusters' "$log" || fail '--refresh did not refresh the cluster cache'

errors_cache="$root/errors-kctx"
mkdir -p "$errors_cache"
printf 'expired\tsa-east-1\told-cluster\n' > "$errors_cache/clusters.tsv"
: > "$log"
PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-errors" KCTX_DIR="$errors_cache" KCTX_REGIONS='sa-east-1' AWS_SCENARIO=errors \
  bash "$script" --refresh old-cluster >"$root/errors.out" 2>"$root/errors.err"
grep -Fq 'expired' "$root/errors.err" || fail 'expired SSO profile was not summarized'
grep -Fq 'aws-login' "$root/errors.err" || fail 'SSO summary did not recommend aws-login'
grep -Fq '  expired: Token has expired' "$root/errors.err" || fail 'SSO summary did not include the expired profile reason'
grep -Fq 'denied [sa-east-1]: AccessDeniedException: not authorized to perform eks:ListClusters' "$root/errors.err" || fail 'AccessDenied error was not summarized'
if awk '
  /^Expired AWS SSO session:/ { in_sso = 1; next }
  /^Run / { in_sso = 0 }
  in_sso && $1 == "denied:" { found = 1 }
  END { exit !found }
' "$root/errors.err"; then
  fail 'AccessDenied for an AWSReservedSSO role was misclassified as an expired session'
fi
awk -F '\t' '$1 == "expired" && $2 == "sa-east-1" && $3 == "old-cluster" { found = 1 } END { exit !found }' "$errors_cache/clusters.tsv" || fail 'old clusters for failed profile were not retained'
grep -Fq 'AccessDeniedException: not authorized to perform eks:ListClusters' "$root/errors.err" || fail 'leading blank stderr line hid the AWS error'

partial_cache="$root/partial-kctx"
mkdir -p "$partial_cache"
printf 'partial\tus-east-1\tpartial-old-cluster\n' > "$partial_cache/clusters.tsv"
: > "$log"
PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-partial" KCTX_DIR="$partial_cache" AWS_SCENARIO=partial-failure \
  bash "$script" --refresh >"$root/partial.out" 2>"$root/partial.err"
awk -F '\t' '$1 == "partial" && $2 == "us-east-1" && $3 == "partial-old-cluster" { old = 1 } $1 == "partial" && $2 == "sa-east-1" && $3 == "partial-new-cluster" { fresh = 1 } END { exit !(old && fresh) }' "$partial_cache/clusters.tsv" || fail 'successful region result was lost when another region failed'

: > "$log"
PATH="$stubs:$PATH" STUB_LOG="$log" TMPDIR="$root/tmp-fallback" KCTX_DIR="$root/fallback-kctx" AWS_SCENARIO=region-fallback \
  bash "$script" --refresh >"$root/fallback.out" 2>"$root/fallback.err"
grep -Fq 'aws configure get region --profile fallback' "$log" || fail 'configured region was not queried after region discovery failed'
grep -Fq 'aws eks list-clusters --profile fallback --region eu-west-1' "$log" || fail 'configured region was not used as region-discovery fallback'

if command -v zsh >/dev/null 2>&1; then
  kctx_config="$HOME/.kube/kctx/config"
  zsh_kubeconfig="$kctx_config:$root/base-kubeconfig"
  zsh_output=$(KUBECONFIG="$zsh_kubeconfig" ZDOTDIR="$root" DOTFILES_LOCAL_CONFIG="$root/no-local" \
    DOTFILES_PROFILE=personal NVM_DIR="$root/no-nvm" PATH=/usr/bin:/bin \
    zsh -f -c 'source "$1"; print -r -- "$KUBECONFIG"' _ "$repo_dir/zsh/.zshrc")
  zsh_kctx_entries=$(printf '%s\n' "$zsh_output" | awk -F ':' -v config="$kctx_config" '{ for (i = 1; i <= NF; i++) if ($i == config) count++ } END { print count + 0 }')
  [[ "$zsh_kctx_entries" -eq 1 ]] || fail 'zsh did not deduplicate the kctx KUBECONFIG entry'
fi

printf 'All kctx checks passed.\n'