#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Top-level dispatcher for the measurement harness.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
VERSION="${KERNEL_VERSION:-7.2.15}"
ARGS=()

while (($#)); do
    case "$1" in
        --version)
            [[ $# -ge 2 ]] || { echo "error: --version needs a value" >&2; exit 2; }
            VERSION=$2
            shift 2
            ;;
        --version=*)
            VERSION=${1#*=}
            shift
            ;;
        -h|--help)
            if [[ -x "$ROOT/$VERSION/scripts/bench.sh" ]]; then
                exec "$ROOT/$VERSION/scripts/bench.sh" --help
            fi
            echo "usage: $0 [--version X.Y.Z] [bench options]"
            echo "Available versions:"
            for d in "$ROOT"/*/; do
                [[ -x "$d/scripts/bench.sh" ]] || continue
                printf '  %s\n' "$(basename -- "$d")"
            done
            exit 0
            ;;
        *)
            ARGS+=("$1")
            shift
            ;;
    esac
done

SCRIPT="$ROOT/$VERSION/scripts/bench.sh"
[[ -x "$SCRIPT" ]] || { echo "error: no bench script for version '$VERSION'" >&2; exit 1; }
exec "$SCRIPT" "${ARGS[@]}"
