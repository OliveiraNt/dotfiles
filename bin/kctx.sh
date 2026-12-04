#!/usr/bin/env bash
#
# kctx - interactive Amazon EKS cluster selector
#
# Discovers EKS clusters across all AWS CLI profiles/regions, lets you pick
# one via fzf, and activates the kubectl context in an isolated kubeconfig
# (~/.kube/kctx/config).

kctx() (
    local filter="" has_filter=0 force_refresh=0
    while (($#)); do
        case "$1" in
            -h|--help)
                printf 'Usage: kctx [-r|--refresh] [-h|--help] [filter]\n'
                return 0
                ;;
            -r|--refresh)
                force_refresh=1
                shift
                ;;
            --)
                shift
                if (($# > 1)); then
                    printf 'Usage: kctx [-r|--refresh] [-h|--help] [filter]\n' >&2
                    return 2
                fi
                if (($# == 1)); then
                    filter="$1"
                    has_filter=1
                fi
                break
                ;;
            -*)
                printf 'Usage: kctx [-r|--refresh] [-h|--help] [filter]\n' >&2
                return 2
                ;;
            *)
                if ((has_filter)); then
                    printf 'Usage: kctx [-r|--refresh] [-h|--help] [filter]\n' >&2
                    return 2
                fi
                filter="$1"
                has_filter=1
                shift
                ;;
        esac
    done

    local KCTX_DIR="${KCTX_DIR:-${HOME}/.kube/kctx}"
    local KCTX_CONFIG="${KCTX_DIR}/config"
    local KCTX_CACHE_TTL="${KCTX_CACHE_TTL:-24}"
    local KCTX_REGIONS="${KCTX_REGIONS:-}"
    local cache_file="${KCTX_DIR}/clusters.tsv"
    local PARALLELISM=8

    case "$KCTX_CACHE_TTL" in
        ''|*[!0-9]*)
            echo "KCTX_CACHE_TTL must be a non-negative number of hours." >&2
            return 2
            ;;
    esac
    KCTX_CACHE_TTL=$((10#$KCTX_CACHE_TTL))

    mkdir -p "$KCTX_DIR"

    # Dependencies
    command -v aws >/dev/null 2>&1 || {
        echo "aws CLI not found" >&2
        return 1
    }

    command -v kubectl >/dev/null 2>&1 || {
        echo "kubectl not found" >&2
        return 1
    }

    command -v fzf >/dev/null 2>&1 || {
        echo "fzf not found" >&2
        return 1
    }

    local workdir
    workdir=$(mktemp -d "${TMPDIR:-/tmp}/kctx.XXXXXX") || {
        echo "Could not create temporary directory." >&2
        return 1
    }
    trap 'rm -rf -- "$workdir"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    cache_file_age() (
        local modified now age_seconds age_minutes age_hours remainder
        if modified=$(stat -c %Y "$1" 2>/dev/null); then
            :
        elif modified=$(stat -f %m "$1" 2>/dev/null); then
            :
        else
            printf 'unknown'
            return 0
        fi
        now=$(date +%s 2>/dev/null) || {
            printf 'unknown'
            return 0
        }
        age_seconds=$((now - modified))
        ((age_seconds < 0)) && age_seconds=0
        age_minutes=$((age_seconds / 60))
        if ((age_minutes < 60)); then
            printf '%sm' "$age_minutes"
        else
            age_hours=$((age_minutes / 60))
            remainder=$((age_minutes % 60))
            printf '%sh %sm' "$age_hours" "$remainder"
        fi
    )

    local cache_minutes=$((KCTX_CACHE_TTL * 60))
    local cache_valid=0
    if ((force_refresh == 0)) && [[ -f "$cache_file" ]] && \
        find "$cache_file" -mmin "-$cache_minutes" -print | awk 'NR > 0 { found = 1 } END { exit !found }'; then
        cache_valid=1
    fi

    local clusters cache_status cache_age old_cache_age="unknown" old_cache_exists=0
    local no_accessible_regions=0
    if ((cache_valid)); then
        clusters=$(cat "$cache_file")
        cache_age=$(cache_file_age "$cache_file")
        cache_status="Using cached cluster list (age: ${cache_age})."
    else
        if [[ -f "$cache_file" ]]; then
            old_cache_exists=1
            old_cache_age=$(cache_file_age "$cache_file")
        fi

        # Get AWS profiles
        local profiles
        profiles=$(aws configure list-profiles 2>/dev/null) || {
            echo "Could not get AWS profiles" >&2
            return 1
        }

        [[ -z "$profiles" ]] && {
            echo "No AWS profile found." >&2
            return 1
        }

        local pairs_file="${workdir}/pairs"
        : > "$pairs_file"
        if [[ -n "$KCTX_REGIONS" ]]; then
            local -a regions
            local profile region
            IFS=$' \t\n' read -r -a regions <<< "$KCTX_REGIONS"
            while IFS= read -r profile; do
                [[ -n "$profile" ]] || continue
                for region in "${regions[@]}"; do
                    printf '%s\t%s\n' "$profile" "$region" >> "$pairs_file"
                done
            done <<< "$profiles"
        else
            # Worker: discovers the enabled regions for a profile.
            # Uses a fixed --region because some profile configs have no default
            # region, which would make the command fail without this flag.
            cat > "${workdir}/fetch_regions.sh" <<'EOF'
#!/usr/bin/env bash
profile="$1"
workdir="$2"
error_file="${workdir}/err.${profile}"
if regions=$(aws ec2 describe-regions \
        --profile "$profile" \
        --region us-east-1 \
        --query 'Regions[].RegionName' \
        --output text \
        2>"$error_file"); then
    if [[ -n "$regions" ]]; then
        : > "${workdir}/regions.${profile}"
        for region in $regions; do
            printf '%s\t%s\n' "$profile" "$region" >> "${workdir}/regions.${profile}"
        done
    fi
else
    configured_region=$(aws configure get region --profile "$profile" 2>/dev/null)
    if [[ -n "$configured_region" ]]; then
        printf '%s\t%s\n' "$profile" "$configured_region" > "${workdir}/regions.${profile}"
        rm -f -- "$error_file"
    else
        : > "${workdir}/failed-regions.${profile}"
        : > "${workdir}/failed-profiles.${profile}"
    fi
fi
EOF
            chmod +x "${workdir}/fetch_regions.sh"

            echo "Fetching enabled regions (${PARALLELISM} profiles at a time)..." >&2
            printf '%s\n' "$profiles" |
                xargs -P "$PARALLELISM" -I{} "${workdir}/fetch_regions.sh" {} "$workdir"

            cat "$workdir"/regions.* > "$pairs_file" 2>/dev/null
        fi

        if [[ ! -s "$pairs_file" ]]; then
            echo "No accessible region found in any profile." >&2
            no_accessible_regions=1
        else
            echo "Fetching EKS clusters..." >&2
        fi

        # Worker: lists EKS clusters for a profile/region pair.
        cat > "${workdir}/fetch_clusters.sh" <<'EOF'
#!/usr/bin/env bash
workdir="$1"
profile="$2"
region="$3"
out="${workdir}/clusters.${profile}.${region}"
error_file="${workdir}/err.${profile}.${region}"

: > "$out"
if cluster_names=$(aws eks list-clusters \
        --profile "$profile" \
        --region "$region" \
        --query 'clusters' \
        --output text \
        2>"$error_file"); then
    for cluster in $cluster_names; do
        [[ -z "$cluster" ]] && continue
        printf '%s\t%s\t%s\n' "$profile" "$region" "$cluster"
    done >> "$out"
else
    : > "${workdir}/failed-clusters.${profile}.${region}"
    : > "${workdir}/failed-profiles.${profile}"
fi
EOF
        chmod +x "${workdir}/fetch_clusters.sh"
        if [[ -s "$pairs_file" ]]; then
            xargs -P "$PARALLELISM" -n 2 "${workdir}/fetch_clusters.sh" "$workdir" < "$pairs_file"
        fi

        local fresh_file="${workdir}/fresh.tsv"
        local merged_file="${workdir}/merged.tsv"
        local failed_profiles_file="${workdir}/failed_profiles.tsv"
        local failed_regions_file="${workdir}/failed_regions.tsv"
        local failed_file
        : > "$fresh_file"
        : > "$failed_profiles_file"
        : > "$failed_regions_file"
        for failed_file in "$workdir"/clusters.*; do
            [[ -f "$failed_file" ]] || continue
            cat "$failed_file" >> "$fresh_file"
        done
        for failed_file in "$workdir"/failed-profiles.*; do
            [[ -f "$failed_file" ]] || continue
            printf '%s\n' "${failed_file#"$workdir"/failed-profiles.}" >> "$failed_profiles_file"
        done

        for failed_file in "$workdir"/failed-clusters.*; do
            [[ -f "$failed_file" ]] || continue
            local failed_name="${failed_file##*/failed-clusters.}"
            printf '%s\t%s\n' "${failed_name%.*}" "${failed_name##*.}" >> "$failed_regions_file"
        done

        local error_file error_name profile region first_line
        local sso_errors_file="${workdir}/sso-errors.tsv"
        local other_errors_file="${workdir}/other-errors.tsv"
        : > "$sso_errors_file"
        : > "$other_errors_file"
        for error_file in "$workdir"/err.*; do
            [[ -s "$error_file" ]] || continue
            error_name="${error_file##*/err.}"
            if [[ -f "$workdir/failed-regions.$error_name" ]]; then
                profile="$error_name"
                region="region discovery"
            elif [[ "$error_name" == *.* ]]; then
                profile="${error_name%.*}"
                region="${error_name##*.}"
                [[ -f "$workdir/failed-clusters.$profile.$region" ]] || continue
            else
                continue
            fi

            first_line=$(awk 'NF { print; exit }' "$error_file")
            [[ -n "$first_line" ]] || first_line="No error message captured."
            if awk '
                {
                    message = tolower($0)
                    if (message ~ /token has expired/ ||
                        message ~ /refresh failed/ ||
                        message ~ /sso session.*(expired|invalid)/ ||
                        message ~ /error loading sso token/ ||
                        message ~ /session token (not found|.*invalid)/ ||
                        message ~ /unauthorizedssotoken/ ||
                        message ~ /expiredtoken/ ||
                        message ~ /security token.*expired/ ||
                        message ~ /aws sso login/) {
                        found = 1
                        exit
                    }
                }
                END { exit !found }
            ' "$error_file"; then
                printf '%s\t%s\t%s\n' "$profile" "$region" "$first_line" >> "$sso_errors_file"
            else
                printf '%s\t%s\t%s\n' "$profile" "$region" "$first_line" >> "$other_errors_file"
            fi
        done

        if [[ -s "$sso_errors_file" ]]; then
            echo "Expired AWS SSO session:" >&2
            awk -F '\t' '
                {
                    key = $1 SUBSEP $3
                    if (!seen[key]++) {
                        order[++count] = key
                        profile[key] = $1
                        message[key] = $3
                    }
                }
                END {
                    for (i = 1; i <= count; i++) {
                        key = order[i]
                        printf "  %s: %s\n", profile[key], message[key]
                    }
                }
            ' "$sso_errors_file" >&2
            echo 'Run `aws-login` or `aws sso login --profile <profile>`.' >&2
        fi
        if [[ -s "$other_errors_file" ]]; then
            echo "AWS errors:" >&2
            awk -F '\t' '
                {
                    key = $1 SUBSEP $3
                    region_key = key SUBSEP $2
                    if (!seen[key]++) {
                        order[++count] = key
                        profile[key] = $1
                        message[key] = $3
                    }
                    if (!seen_region[region_key]++) {
                        regions[key] = regions[key] (regions[key] ? ", " : "") $2
                    }
                }
                END {
                    for (i = 1; i <= count; i++) {
                        key = order[i]
                        printf "  %s [%s]: %s\n", profile[key], regions[key], message[key]
                    }
                }
            ' "$other_errors_file" >&2
        fi

        awk -F '\t' '!seen[$0]++ { print }' "$fresh_file" > "$merged_file"
        if [[ -f "$cache_file" ]]; then
            awk -F '\t' '
                FILENAME == ARGV[1] { failed_profile[$1] = 1; next }
                FILENAME == ARGV[2] { failed_region[$1 SUBSEP $2] = 1; next }
                FILENAME == ARGV[3] { seen[$0] = 1; next }
                (($1 in failed_profile) || (($1 SUBSEP $2) in failed_region)) && !seen[$0]++ { print }
            ' "$failed_profiles_file" "$failed_regions_file" "$merged_file" "$cache_file" >> "$merged_file"
        fi

        local cache_tmp
        cache_tmp=$(mktemp "${cache_file}.XXXXXX") || {
            echo "Could not create temporary cache file." >&2
            return 1
        }
        if ! cat "$merged_file" > "$cache_tmp" || ! mv -f "$cache_tmp" "$cache_file"; then
            rm -f -- "$cache_tmp"
            echo "Could not update cluster cache." >&2
            return 1
        fi
        clusters=$(cat "$merged_file")
        cache_status="Fresh AWS scan."
        if [[ "$old_cache_exists" -eq 1 ]] && [[ -s "$failed_profiles_file" || -s "$failed_regions_file" ]]; then
            cache_status="Fresh AWS scan; retained prior cache entries for failed profiles or regions (previous cache age: ${old_cache_age})."
        fi
    fi

    if [[ -z "$clusters" ]]; then
        echo "No EKS cluster found." >&2
        if ((no_accessible_regions)); then
            return 1
        fi
        return 0
    fi

    # Build an aligned table (profile/region columns padded to their widest
    # value) so columns line up regardless of name length. Plain tabs jump to
    # fixed 8-column stops and don't align when field lengths vary.
    local table
    table=$(
        printf '%s' "$clusters" |
        awk -F'\t' '
            {
                profile[NR] = $1
                region[NR]  = $2
                cluster[NR] = $3
                if (length($1) > pw) pw = length($1)
                if (length($2) > rw) rw = length($2)
            }
            END {
                if (pw < length("PROFILE")) pw = length("PROFILE")
                if (rw < length("REGION"))  rw = length("REGION")
                printf "%-*s  %-*s  %s\n", pw, "PROFILE", rw, "REGION", "CLUSTER" > "/dev/stderr"
                for (i = 1; i <= NR; i++) {
                    printf "%-*s  %-*s  %s\n", pw, profile[i], rw, region[i], cluster[i]
                }
            }
        ' 2>"${workdir}/header"
    )
    local header
    header=$(<"${workdir}/header")
    header="${cache_status}
${header}"

    # Select cluster
    local selected

    local fzf_status=0
    selected=$(
        printf '%s' "$table" |
        fzf \
            --height=50% \
            --reverse \
            --border \
            --prompt="EKS: " \
            --header="$header" \
            --query "$filter" \
            --select-1 \
            --exit-0
    ) || fzf_status=$?

    if ((fzf_status == 130)); then
        return 0
    fi
    if ((fzf_status != 0)); then
        if ((has_filter)); then
            echo "No cluster matches '$filter'." >&2
            return 1
        fi
        return "$fzf_status"
    fi
    if [[ -z "$selected" ]]; then
        if ((has_filter)); then
            echo "No cluster matches '$filter'." >&2
            return 1
        fi
        return 0
    fi

    # Parse selection (default awk whitespace splitting handles the padding
    # since profile/region/cluster names never contain internal spaces)
    local selected_profile
    local selected_region
    local selected_cluster

    selected_profile=$(printf '%s' "$selected" | awk '{print $1}')
    selected_region=$(printf '%s' "$selected" | awk '{print $2}')
    selected_cluster=$(printf '%s' "$selected" | awk '{print $3}')

    # Stable context name
    local context="${selected_profile}/${selected_region}/${selected_cluster}"

    echo "Connecting..." >&2
    echo "  Profile: $selected_profile" >&2
    echo "  Region:  $selected_region" >&2
    echo "  Cluster: $selected_cluster" >&2

    # Update dedicated kubeconfig
    aws eks update-kubeconfig \
        --profile "$selected_profile" \
        --region "$selected_region" \
        --name "$selected_cluster" \
        --alias "$context" \
        --kubeconfig "$KCTX_CONFIG" \
        >/dev/null || {
            echo "Failed to update kubeconfig." >&2
            return 1
        }

    # Select context
    case ":${KUBECONFIG:-}:" in
        *":$KCTX_CONFIG:"*)
            kubectl config use-context "$context" >/dev/null || {
                echo "Failed to select context." >&2
                return 1
            }
            ;;
        *)
            kubectl --kubeconfig "$KCTX_CONFIG" config use-context "$context" >/dev/null || {
                echo "Failed to select context." >&2
                return 1
            }
            echo "Tip: export KUBECONFIG=\"$KCTX_CONFIG\" to use this context." >&2
            ;;
    esac

    echo "Connected to: $context" >&2
)

# Allows running the file directly (./kctx.sh or kctx) and also loading it
# via `source` to expose the kctx function in the current shell.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    kctx "$@"
fi
