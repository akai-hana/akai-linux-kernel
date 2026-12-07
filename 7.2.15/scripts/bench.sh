#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Measurement harness for the eudaimonia kernel profiles.
#
# This script only measures. It does not tune, build, install, or change the
# boot configuration. Every test is optional and skips cleanly when its tool or
# prerequisite is missing, so the same command works before and after a boot.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
VDIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
REPO=$(cd -- "$VDIR/.." && pwd)
CONF="$VDIR/build.conf"

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
log() { printf '==> %s\n' "$*"; }
note() { printf '  -- %s\n' "$*"; }

[[ -f "$CONF" ]] || die "missing $CONF"
# shellcheck disable=SC1090
. "$CONF"

OUT=""
DURATION=60
CPUS=""
ZFS_DIR=""
FIO_SIZE="1G"
FRAME_LOG=""
GAME_CMD=""
GAME_SECONDS=120
SKIP_NOISE=0
SKIP_SCHED=0
SKIP_IO=0
SKIP_FRAMES=0

usage() {
    cat <<EOF
usage: $0 [options]

Run repeatable latency, scheduler, ZFS I/O, and frame-time measurements for
Linux $KERNEL_VERSION. The script records the running kernel, command line,
isolation masks, governor/EPP state, and tool versions next to the results.

options:
  --out DIR              result directory
                         default: ~/kernel-bench/<timestamp>-<kernel-release>
  --duration SEC         per-test duration for noise, schbench, and each fio
                         job (default: $DURATION)
  --cpus LIST            isolated CPU list (default: nohz_full, else all CPUs)
  --zfs-dir DIR          directory on a ZFS dataset for the fio file
                         default: \$HOME when it is on ZFS; otherwise skip
  --fio-size SIZE        fio test file size (default: $FIO_SIZE)
  --frame-log FILE       analyse an existing MangoHud/Gamescope CSV log
  --game-cmd COMMAND     run COMMAND under MangoHud and analyse its CSV log
  --game-seconds SEC     timeout for --game-cmd (default: $GAME_SECONDS)
  --skip-noise           skip rtla osnoise / cyclictest
  --skip-sched           skip schbench
  --skip-io              skip fio on the ZFS pool
  --skip-frames          skip frame-time capture/analysis
  -h, --help             show this help

Noise tests need root, or passwordless sudo. Missing tools are reported as
"skip", not as failures. A test that runs and exits non-zero is a failure.

The fio test writes one temporary file under --zfs-dir (default size 1G) and
removes it on exit. The frame-time analysis accepts MangoHud CSV files with a
"frametime" column; if only "fps" exists it reports the reciprocal.

Examples:
  sudo ./bench.sh --out ~/bench/eudaimonia-12
  ./bench.sh --skip-noise --skip-io --frame-log ~/mangohud/game.csv
  sudo ./bench.sh --cpus 8-15 --duration 120 --zfs-dir /home/akai
EOF
}

need_value() {
    [[ $# -ge 2 ]] || die "$1 requires a value"
}

while (($#)); do
    case "$1" in
        --out)
            need_value "$@"; OUT=$2; shift 2 ;;
        --out=*) OUT=${1#*=}; shift ;;
        --duration)
            need_value "$@"; DURATION=$2; shift 2 ;;
        --duration=*) DURATION=${1#*=}; shift ;;
        --cpus)
            need_value "$@"; CPUS=$2; shift 2 ;;
        --cpus=*) CPUS=${1#*=}; shift ;;
        --zfs-dir)
            need_value "$@"; ZFS_DIR=$2; shift 2 ;;
        --zfs-dir=*) ZFS_DIR=${1#*=}; shift ;;
        --fio-size)
            need_value "$@"; FIO_SIZE=$2; shift 2 ;;
        --fio-size=*) FIO_SIZE=${1#*=}; shift ;;
        --frame-log)
            need_value "$@"; FRAME_LOG=$2; shift 2 ;;
        --frame-log=*) FRAME_LOG=${1#*=}; shift ;;
        --game-cmd)
            need_value "$@"; GAME_CMD=$2; shift 2 ;;
        --game-cmd=*) GAME_CMD=${1#*=}; shift ;;
        --game-seconds)
            need_value "$@"; GAME_SECONDS=$2; shift 2 ;;
        --game-seconds=*) GAME_SECONDS=${1#*=}; shift ;;
        --skip-noise) SKIP_NOISE=1; shift ;;
        --skip-sched) SKIP_SCHED=1; shift ;;
        --skip-io) SKIP_IO=1; shift ;;
        --skip-frames) SKIP_FRAMES=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

[[ "$DURATION" =~ ^[0-9]+$ ]] && [[ "$DURATION" -ge 1 ]] \
    || die "invalid --duration: $DURATION"
[[ "$GAME_SECONDS" =~ ^[0-9]+$ ]] && [[ "$GAME_SECONDS" -ge 1 ]] \
    || die "invalid --game-seconds: $GAME_SECONDS"

if [[ -z "$CPUS" ]]; then
    if [[ -s /sys/devices/system/cpu/nohz_full ]]; then
        CPUS=$(tr -d '[:space:]' < /sys/devices/system/cpu/nohz_full)
    fi
    if [[ -z "$CPUS" || "$CPUS" == "(null)" ]]; then
        ncpu=$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc)
        CPUS="0-$((ncpu - 1))"
    fi
fi

USER_HOME=${HOME:-/root}
if [[ -n "${SUDO_USER:-}" ]] && command -v getent >/dev/null 2>&1; then
    SUDO_HOME=$(getent passwd "$SUDO_USER" | cut -d: -f6)
    [[ -n "$SUDO_HOME" ]] && USER_HOME=$SUDO_HOME
fi

if [[ -z "$OUT" ]]; then
    OUT="$USER_HOME/kernel-bench/$(date +%Y%m%d-%H%M%S)-$(uname -r)"
fi
mkdir -p "$OUT"
OUT=$(cd -- "$OUT" && pwd)
STATUS="$OUT/status.txt"
SUMMARY="$OUT/summary.txt"
: > "$STATUS"
: > "$SUMMARY"

FAILED=0
FIO_TMP=""

cleanup() {
    if [[ -n "$FIO_TMP" && -f "$FIO_TMP" ]]; then
        rm -f -- "$FIO_TMP"
    fi
    return 0
}
trap cleanup EXIT

record_status() {
    local name=$1 rc=$2
    printf '%s_status=%s\n' "$name" "$rc" >> "$STATUS"
    case "$rc" in
        0) note "$name: pass" ;;
        skip) note "$name: skip" ;;
        *) note "$name: FAIL (exit $rc)"; FAILED=1 ;;
    esac
}

# Run a command, save its output, and keep going when it fails.
run_logged() {
    local name=$1
    shift
    local logfile="$OUT/$name.log"
    {
        printf '$'
        printf ' %q' "$@"
        printf '\n'
    } >> "$logfile"
    local rc=0
    set +e
    "$@" >> "$logfile" 2>&1
    rc=$?
    set -e
    record_status "$name" "$rc"
}

have() { command -v "$1" >/dev/null 2>&1; }

root_cmd() {
    if [[ $EUID -eq 0 ]]; then
        printf ''
    elif have sudo && sudo -n true >/dev/null 2>&1; then
        printf 'sudo -n'
    else
        printf ''
    fi
}

# Write the environment that makes a result reproducible.
{
    printf 'date=%s\n' "$(date -Iseconds)"
    printf 'kernel=%s\n' "$(uname -r)"
    printf 'machine=%s\n' "$(uname -m)"
    printf 'duration=%s\n' "$DURATION"
    printf 'cpus=%s\n' "$CPUS"
    printf 'cmdline=%s\n' "$(cat /proc/cmdline)"
    printf 'nohz_full=%s\n' "$(cat /sys/devices/system/cpu/nohz_full 2>/dev/null || true)"
    printf 'workqueue_cpumask=%s\n' "$(cat /sys/devices/virtual/workqueue/cpumask 2>/dev/null || true)"
    printf 'scaling_governor=%s\n' "$(cat /sys/devices/system/cpu/cpufreq/policy0/scaling_governor 2>/dev/null || true)"
    printf 'epp=%s\n' "$(cat /sys/devices/system/cpu/cpufreq/policy0/energy_performance_preference 2>/dev/null || true)"
    printf 'cpu_model=%s\n' "$(awk -F: '/model name/ {gsub(/^ +/, "", $2); print $2; exit}' /proc/cpuinfo)"
    printf 'zfs_version=%s\n' "$(zfs version 2>/dev/null | head -n 1 || true)"
    printf 'rtla=%s\n' "$(command -v rtla 2>/dev/null || echo missing)"
    printf 'cyclictest=%s\n' "$(command -v cyclictest 2>/dev/null || echo missing)"
    printf 'schbench=%s\n' "$(command -v schbench 2>/dev/null || echo missing)"
    printf 'fio=%s\n' "$(command -v fio 2>/dev/null || echo missing)"
    printf 'mangohud=%s\n' "$(command -v mangohud 2>/dev/null || echo missing)"
} > "$OUT/info.txt"

log "results: $OUT"
log "environment:"
sed 's/^/  /' "$OUT/info.txt"

if [[ $SKIP_NOISE -eq 0 ]]; then
    SUDO=$(root_cmd)
    if [[ -n "$SUDO" ]] && have rtla; then
        # shellcheck disable=SC2086
        run_logged noise-osnoise $SUDO rtla osnoise top \
            --cpus "$CPUS" --duration "${DURATION}s" --quiet
    elif [[ -n "$SUDO" ]] && have cyclictest; then
        # shellcheck disable=SC2086
        run_logged noise-cyclictest $SUDO cyclictest \
            --mlockall --priority=80 --interval=1000 \
            --duration="${DURATION}s" --affinity="$CPUS"
    elif ! have rtla && ! have cyclictest; then
        record_status noise skip
        note "install rtla (rtla) or cyclictest (rt-tests) to measure jitter"
    else
        record_status noise skip
        note "noise tests need root or passwordless sudo"
    fi
else
    record_status noise skip
fi

if [[ $SKIP_SCHED -eq 0 ]]; then
    if have schbench; then
        THREADS=$(taskset -c "$CPUS" nproc 2>/dev/null || nproc)
        run_logged sched-schbench taskset -c "$CPUS" schbench \
            -m 1 -t "$THREADS" -r "$DURATION"
    else
        record_status sched skip
        note "install schbench to measure scheduler wakeup latency"
    fi
else
    record_status sched skip
fi

if [[ $SKIP_IO -eq 0 ]]; then
    if have fio; then
        if [[ -z "$ZFS_DIR" ]]; then
            for cand in "$USER_HOME" /; do
                if [[ "$(findmnt -n -o FSTYPE --target "$cand" 2>/dev/null || true)" == "zfs" ]]; then
                    ZFS_DIR=$cand
                    break
                fi
            done
        fi
        if [[ -n "$ZFS_DIR" && -d "$ZFS_DIR" && -w "$ZFS_DIR" ]]; then
            FIO_TMP=$(mktemp "$ZFS_DIR/.akai-kernel-bench.XXXXXX")
            log "fio file: $FIO_TMP ($FIO_SIZE) on $ZFS_DIR"
            run_logged fio-seq-write fio --name=zfs-seq-write \
                --filename="$FIO_TMP" --size="$FIO_SIZE" --rw=write \
                --bs=1M --iodepth=16 --ioengine=libaio --direct=1 \
                --runtime="$DURATION" --time_based --group_reporting \
                --output-format=json
            run_logged fio-seq-read fio --name=zfs-seq-read \
                --filename="$FIO_TMP" --size="$FIO_SIZE" --rw=read \
                --bs=1M --iodepth=16 --ioengine=libaio --direct=1 \
                --runtime="$DURATION" --time_based --group_reporting \
                --output-format=json
            run_logged fio-rand-read fio --name=zfs-rand-read \
                --filename="$FIO_TMP" --size="$FIO_SIZE" --rw=randread \
                --bs=4k --iodepth=32 --ioengine=libaio --direct=1 \
                --runtime="$DURATION" --time_based --group_reporting \
                --output-format=json
        else
            record_status io skip
            note "no writable ZFS directory found; pass --zfs-dir or --skip-io"
        fi
    else
        record_status io skip
        note "install fio to measure ZFS throughput"
    fi
else
    record_status io skip
fi

if [[ $SKIP_FRAMES -eq 0 ]]; then
    if [[ -n "$GAME_CMD" ]]; then
        if have mangohud; then
            mkdir -p "$OUT/frames"
            log "running game command under MangoHud for up to ${GAME_SECONDS}s"
            set +e
            MANGOHUD=1 \
            MANGOHUD_CONFIG="output_folder=$OUT/frames,autostart_log=1" \
                timeout --signal=INT "$GAME_SECONDS" bash -lc "$GAME_CMD" \
                >> "$OUT/game.log" 2>&1
            rc=$?
            set -e
            # 124 is the expected timeout when the user does not exit the game.
            [[ $rc -eq 124 ]] && rc=0
            record_status frames-game "$rc"
            FRAME_LOG=$(find "$OUT/frames" -type f -name '*.csv' -print 2>/dev/null |
                sort | tail -n 1 || true)
        else
            record_status frames-game skip
            note "install mangohud to capture a game with --game-cmd"
        fi
    fi

    if [[ -n "$FRAME_LOG" ]]; then
        if [[ -r "$FRAME_LOG" ]] && have python3; then
            log "analysing frame log: $FRAME_LOG"
            set +e
            python3 - "$FRAME_LOG" > "$OUT/frames.txt" 2> "$OUT/frames.err" <<'PY'
import csv
import math
import sys

path = sys.argv[1]
rows = []
header = None
with open(path, newline="", errors="replace") as fh:
    for row in csv.reader(fh):
        if not row:
            continue
        lowered = [c.strip().lower() for c in row]
        if header is None and ("frametime" in lowered or "fps" in lowered):
            header = lowered
            continue
        rows.append(row)

def pick(name):
    if header is None or name not in header:
        return None
    idx = header.index(name)
    out = []
    for row in rows:
        if idx >= len(row):
            continue
        try:
            value = float(row[idx])
        except ValueError:
            continue
        if math.isfinite(value) and value > 0:
            out.append(value)
    return out

frametimes = pick("frametime")
if frametimes:
    unit = "ms"
elif (fps := pick("fps")):
    frametimes = [1000.0 / value for value in fps]
    unit = "ms (from fps)"
else:
    sys.stderr.write("no numeric frametime or fps column found\n")
    sys.exit(2)

frametimes.sort()
count = len(frametimes)
mean_ms = sum(frametimes) / count
def pct(p):
    # Nearest-rank percentile; adequate for frame-time tail reporting.
    index = max(0, min(count - 1, math.ceil((p / 100.0) * count) - 1))
    return frametimes[index]
slowest = frametimes[max(0, count - math.ceil(count * 0.01)):]
low_1 = sum(slowest) / len(slowest)

print(f"frames={count}")
print(f"unit={unit}")
print(f"mean_fps={1000.0 / mean_ms:.2f}")
print(f"mean_ms={mean_ms:.3f}")
print(f"p50_ms={pct(50):.3f}")
print(f"p95_ms={pct(95):.3f}")
print(f"p99_ms={pct(99):.3f}")
print(f"max_ms={frametimes[-1]:.3f}")
print(f"one_percent_low_fps={1000.0 / low_1:.2f}")
PY
            rc=$?
            set -e
            record_status frames "$rc"
        else
            record_status frames skip
            note "need a readable MangoHud CSV and python3; pass --frame-log"
        fi
    elif [[ -z "$GAME_CMD" ]]; then
        record_status frames skip
        note "pass --frame-log FILE or --game-cmd COMMAND to measure frames"
    fi
else
    record_status frames skip
fi

{
    printf 'kernel=%s\n' "$(uname -r)"
    printf 'results=%s\n' "$OUT"
    printf 'cpus=%s\n' "$CPUS"
    printf 'duration=%s\n' "$DURATION"
    cat "$STATUS"
    if [[ -s "$OUT/frames.txt" ]]; then
        cat "$OUT/frames.txt"
    fi
    if have jq; then
        for f in "$OUT"/fio-*.log; do
            [[ -s "$f" ]] || continue
            name=$(basename "$f" .log)
            # fio writes JSON to the log; skip non-JSON command headers.
            awk 'BEGIN{seen=0} /^\{/ {seen=1} seen {print}' "$f" |
                jq -r --arg n "$name" '
                    .jobs[0] as $j |
                    "\($n)_read_mib_s=\(((($j.read.bw_bytes // 0) / 1048576) * 100 | round) / 100)\n" +
                    "\($n)_write_mib_s=\(((($j.write.bw_bytes // 0) / 1048576) * 100 | round) / 100)"
                ' 2>/dev/null || true
        done
    fi
} > "$SUMMARY"

printf '\n'
log "summary"
sed 's/^/  /' "$SUMMARY"
printf '\n'
if [[ $FAILED -eq 1 ]]; then
    die "one or more measurements failed; see $OUT"
fi
log "done; raw logs are in $OUT"
