#!/usr/bin/env bash
# Assemble an eudaimonia fragment profile into a kernel config.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
VDIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
DEFAULT_PROFILE=$(find "$VDIR/configs" -maxdepth 1 -type d -name 'eudaimonia-*' | sort -V | tail -n1)

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
log() { printf '==> %s\n' "$*"; }

usage() {
    cat <<EOF
usage: $0 [options]

Assemble the eudaimonia fragment profile into one kernel config.

options:
  --profile DIR       fragment profile (default: $DEFAULT_PROFILE)
  --out FILE          write the merged config to FILE (default: stdout)
  --tree DIR          kernel source tree; use its merge_config.sh
  --check-ref FILE    compare the assembled config with FILE. With --tree,
                      resolve it through olddefconfig in a temporary build
                      tree for a full round-trip check; without --tree, only
                      the fragment symbols are compared. Requires --out.
  -h, --help          show this help

The profile is a directory with a profile.conf and the fragment files it lists.
Every symbol may be set by one fragment only. The merged result is a
savedefconfig-style delta: the build still runs make olddefconfig afterwards.
EOF
}

PROFILE=""
OUT=""
TREE=""
CHECK_REF=""

need_value() {
    [[ $# -ge 2 ]] || die "$1 requires a value"
}

while (($#)); do
    case "$1" in
        --profile)
            need_value "$@"; PROFILE=$2; shift 2 ;;
        --profile=*) PROFILE=${1#*=}; shift ;;
        --out)
            need_value "$@"; OUT=$2; shift 2 ;;
        --out=*) OUT=${1#*=}; shift ;;
        --tree)
            need_value "$@"; TREE=$2; shift 2 ;;
        --tree=*) TREE=${1#*=}; shift ;;
        --check-ref)
            need_value "$@"; CHECK_REF=$2; shift 2 ;;
        --check-ref=*) CHECK_REF=${1#*=}; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

if [[ -n "$CHECK_REF" && ( -z "$OUT" || "$OUT" == "-" ) ]]; then
    die "--check-ref requires --out FILE"
fi

[[ -n "$PROFILE" ]] || PROFILE=$DEFAULT_PROFILE
PROFILE=$(cd -- "$PROFILE" 2>/dev/null && pwd) || die "profile not found: $PROFILE"
CONF="$PROFILE/profile.conf"
[[ -f "$CONF" ]] || die "missing $CONF"
# shellcheck disable=SC1090
. "$CONF"

[[ -n "${FRAGMENTS:-}" ]] || die "$CONF defines no FRAGMENTS"
[[ -n "${PROFILE_NAME:-}" ]] || die "$CONF defines no PROFILE_NAME"

FRAG_ARRAY=()
for frag in $FRAGMENTS; do
    [[ "$frag" = /* ]] || frag="$PROFILE/$frag"
    [[ -f "$frag" ]] || die "fragment not found: $frag"
    FRAG_ARRAY+=("$frag")
done
[[ ${#FRAG_ARRAY[@]} -gt 0 ]] || die "profile contains no fragments"

# Catch fragments that exist on disk but were never added to profile.conf.
if [[ -d "$PROFILE/fragments" ]]; then
    declare -A LISTED_FRAGMENT=()
    for frag in "${FRAG_ARRAY[@]}"; do
        LISTED_FRAGMENT[$frag]=1
    done
    while IFS= read -r frag; do
        [[ -n "${LISTED_FRAGMENT[$frag]:-}" ]] \
            || die "fragment not listed in $CONF: $frag"
    done < <(find "$PROFILE/fragments" -type f -name '*.config' | sort)
fi

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

for cmd in awk cat find head install mktemp sed sort; do
    require_cmd "$cmd"
done
if [[ -n "$CHECK_REF" ]]; then
    for cmd in diff grep make; do
        require_cmd "$cmd"
    done
fi

TMPDIR_ROOT=$(mktemp -d)
cleanup() { rm -rf -- "$TMPDIR_ROOT"; }
trap cleanup EXIT

# Reject duplicate symbols. Last-wins is useful for composing arbitrary
# fragments, but a named profile must describe each setting once.
declare -A SYMBOL_SOURCE=()
symbol_count=0
for frag in "${FRAG_ARRAY[@]}"; do
    while IFS= read -r line; do
        case "$line" in
            CONFIG_*=*)
                sym=${line%%=*}
                ;;
            '# CONFIG_'*' is not set')
                sym=$(printf '%s\n' "$line" | awk '{print $2}')
                ;;
            *) continue ;;
        esac
        [[ "$sym" =~ ^CONFIG_[A-Za-z0-9_]+$ ]] || continue
        if [[ -n "${SYMBOL_SOURCE[$sym]:-}" ]]; then
            die "$sym is set by both ${SYMBOL_SOURCE[$sym]} and $frag"
        fi
        SYMBOL_SOURCE[$sym]=$frag
        symbol_count=$((symbol_count + 1))
    done < "$frag"
done

assembled="$TMPDIR_ROOT/assembled.config"
if [[ -n "$TREE" ]]; then
    TREE=$(cd -- "$TREE" 2>/dev/null && pwd) || die "kernel tree not found: $TREE"
    MERGE_SH="$TREE/scripts/kconfig/merge_config.sh"
    [[ -x "$MERGE_SH" ]] || die "missing $MERGE_SH"
    merge_dir="$TMPDIR_ROOT/merge"
    mkdir -p "$merge_dir"
    : > "$TMPDIR_ROOT/base.config"
    (cd "$TREE" && ./scripts/kconfig/merge_config.sh -m -O "$merge_dir" \
        "$TMPDIR_ROOT/base.config" "${FRAG_ARRAY[@]}")
    assembled="$merge_dir/.config"
else
    : > "$assembled"
    for frag in "${FRAG_ARRAY[@]}"; do
        {
            printf '\n'
            cat -- "$frag"
        } >> "$assembled"
    done
fi

fragment_lv=$(sed -n 's/^CONFIG_LOCALVERSION="\(.*\)"$/\1/p' "$assembled" | head -n 1)
if [[ -n "${PROFILE_LOCALVERSION:-}" && "$fragment_lv" != "$PROFILE_LOCALVERSION" ]]; then
    die "profile says LOCALVERSION=$PROFILE_LOCALVERSION but fragments say ${fragment_lv:-<empty>}"
fi

log "profile: $PROFILE_NAME"
log "fragments: ${#FRAG_ARRAY[@]}"
log "symbols: $symbol_count"
log "localversion: ${PROFILE_LOCALVERSION:-$fragment_lv}"

if [[ -z "$OUT" || "$OUT" == "-" ]]; then
    cat -- "$assembled"
else
    if [[ "$OUT" != /* ]]; then
        OUT="$PWD/$OUT"
    fi
    install -D -m 644 "$assembled" "$OUT"
    log "wrote $OUT"
fi

if [[ -n "$CHECK_REF" ]]; then
    [[ -f "$CHECK_REF" ]] || die "reference config not found: $CHECK_REF"
    CHECK_REF=$(cd -- "$(dirname -- "$CHECK_REF")" && pwd)/$(basename -- "$CHECK_REF")

    normalize() {
        sed -n \
            -e 's/^\(CONFIG_[A-Za-z0-9_]*=.*\)$/\1/p' \
            -e 's/^# \(CONFIG_[A-Za-z0-9_]*\) is not set$/\1=n/p' \
            "$1" | grep -Ev '^CONFIG_(LOCALVERSION|BUILD_SALT|CC_VERSION_TEXT|AS_VERSION|LD_VERSION|CLANG_VERSION|GCC_VERSION|PAHOLE_VERSION)=' | sort
    }

    if [[ -z "$TREE" ]]; then
        log "comparing fragment symbols with $CHECK_REF"
        declare -A REF=()
        while IFS= read -r line; do
            case "$line" in
                CONFIG_*=*) REF[${line%%=*}]=${line#*=} ;;
                '# CONFIG_'*' is not set')
                    sym=${line#\# }
                    REF[${sym%% is not set}]=n
                    ;;
            esac
        done < "$CHECK_REF"

        checked=0
        while IFS= read -r line; do
            sym=${line%%=*}
            [[ "$sym" == CONFIG_LOCALVERSION ]] && continue
            want=${line#*=}
            [[ -n "${REF[$sym]+x}" ]] \
                || die "fragment symbol $sym is absent from $CHECK_REF"
            [[ "${REF[$sym]}" == "$want" ]] \
                || die "fragment says $sym=$want but $CHECK_REF has ${REF[$sym]}"
            checked=$((checked + 1))
        done < <(normalize "$assembled")
        log "all $checked fragment symbols match $CHECK_REF (localversion and toolchain ignored)"
    else
        if [[ -e "$TREE/.config" ]]; then
            die "kernel tree is already configured in-tree: $TREE; use a clean tree for --check-ref or omit --tree for a symbol-only check"
        fi

        CONF_FILE="$VDIR/build.conf"
        MAKE_ARGS=()
        if [[ -f "$CONF_FILE" ]]; then
            # shellcheck disable=SC1090
            . "$CONF_FILE"
            case "${COMPILER:-llvm}" in
                llvm) MAKE_ARGS=(LLVM=1) ;;
                gcc) MAKE_ARGS=(CC=gcc) ;;
                *) die "unknown compiler '$COMPILER' in $CONF_FILE" ;;
            esac
        else
            MAKE_ARGS=(LLVM=1)
        fi

        check_dir="$TMPDIR_ROOT/check"
        mkdir -p "$check_dir"
        install -m 644 "$assembled" "$check_dir/.config"
        log "resolving config with olddefconfig"
        make -C "$TREE" O="$check_dir" "${MAKE_ARGS[@]}" olddefconfig >"$TMPDIR_ROOT/olddefconfig.log" 2>&1 \
            || { cat "$TMPDIR_ROOT/olddefconfig.log" >&2; die "olddefconfig failed"; }

        normalize "$CHECK_REF" > "$TMPDIR_ROOT/ref.norm"
        normalize "$check_dir/.config" > "$TMPDIR_ROOT/out.norm"
        if ! diff -u "$TMPDIR_ROOT/ref.norm" "$TMPDIR_ROOT/out.norm" > "$TMPDIR_ROOT/check.diff"; then
            cat "$TMPDIR_ROOT/check.diff" >&2
            die "assembled config differs from $CHECK_REF"
        fi
        log "matches $CHECK_REF (localversion and toolchain ignored)"
    fi
fi
