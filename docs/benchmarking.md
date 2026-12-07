# Measuring an eudaimonia kernel

The project makes three claims that need evidence: BORE plus the desktop
tuning improves interactivity, the isolated `nohz_full` CPUs reduce jitter, and
`workqueue.unbound_cpus=0-7` keeps housekeeping work off the game CPUs. The
`bench.sh` harness records the inputs and raw outputs for all three.

It does not decide whether a result is good. It records enough context that
another run, on another boot entry, can be compared fairly.

## Prerequisites

The harness skips a test when its tool is absent, so install only what you want
to measure:

| Test | Command | Typical Chimera/Alpine package |
| --- | --- | --- |
| timer jitter | `rtla osnoise` | `rtla` or the kernel tools package |
| timer jitter fallback | `cyclictest` | `rt-tests` |
| scheduler wakeup latency | `schbench` | build from the kernel tree or a package |
| ZFS throughput | `fio` | `fio` |
| frame times | MangoHud CSV | `mangohud` |
| summary extraction | `jq` | `jq` |
| frame-log analysis | `python3` | `python3` |

Noise tests need root or passwordless `sudo`. The other tests do not.

## Quick run

```sh
sudo ./bench.sh --out ~/bench/eudaimonia-12
```

The result directory contains:

```
info.txt                 kernel, cmdline, CPU, governor, EPP, tool versions
status.txt               pass/fail/skip per test
summary.txt              compact comparison sheet
noise-osnoise.log        rtla raw output, or noise-cyclictest.log
sched-schbench.log       schbench raw output
fio-seq-write.log        fio JSON for each workload
fio-seq-read.log
fio-rand-read.log
frames.txt               frame-time summary, when a log was supplied
```

Useful variants:

```sh
# Only the scheduler and timer tests, on the isolated cores.
sudo ./bench.sh --skip-io --skip-frames

# Analyse an existing MangoHud capture without rerunning a game.
./bench.sh --skip-noise --skip-sched --skip-io --frame-log ~/mangohud/game.csv

# Run a game under MangoHud, with a 3-minute cap, then analyse the newest CSV.
./bench.sh --skip-noise --skip-sched --skip-io \
    --game-cmd 'gamescope -f -- steam -applaunch 12345' --game-seconds 180

# Use a different ZFS dataset or a smaller file.
sudo ./bench.sh --zfs-dir /home/akai --fio-size 512M
```

The fio test creates one temporary file in `--zfs-dir`, writes it sequentially,
reads it sequentially, then runs a 4 KiB random-read pass. It removes the file
on exit. Keep the file size comfortably below the dataset's free space.

## Frame-time capture

MangoHud writes the CSV. For a Steam game, set the launch options to:

```sh
MANGOHUD=1 MANGOHUD_CONFIG="output_folder=$HOME/mangohud,autostart_log=1" %command%
```

Then pass the newest CSV to `--frame-log`, or use `--game-cmd` and let the
harness start MangoHud. The analysis reports mean FPS, mean/p50/p95/p99/max
frame time, and a 1% low derived from the slowest 1% of frames.

Use the same game scene, resolution, graphics settings, and VRR/refresh state
for every comparison. A frame-time result from a different scene is not a
comparison.

## A/B protocol

1. Boot one entry and confirm it is the intended kernel:

   ```sh
   uname -r
   zfs get -H -o value org.zfsbootmenu:kernel rpool/ROOT/chimera
   ```

2. Put the machine in the same power state: on AC, same
   `powerprofilesctl get` value, same governor, same EPP, fans not saturated,
   no background package build or indexer.

3. Run the harness three times and keep all three result directories. Compare
   the median, not the best run.

4. Reboot the other entry and repeat with the same command, duration, game
   scene, and ZFS directory.

5. Keep the raw `info.txt` with each result. A comparison without the command
   line and governor/EPP state is not reproducible.

The current boot line records the isolation policy:

```sh
cat /proc/cmdline
cat /sys/devices/system/cpu/nohz_full
cat /sys/devices/virtual/workqueue/cpumask
```

## Testing the workqueue mask

`workqueue.unbound_cpus=0-7` is a hypothesis: unbound workqueue workers should
not run on the isolated game CPUs. The throughput cost is the question.

Run the same fio and schbench tests twice, changing only that boot argument:

- with `workqueue.unbound_cpus=0-7`;
- without it (or with all CPUs, depending on what the profile documents).

Keep `nohz_full`, `rcu_nocbs`, `isolcpus`, and `irqaffinity` identical. Report
both the timer/jitter result and the throughput result; a mask that improves
jitter by moving work away from the game CPUs can still cost throughput.

## Comparing sched_ext with BORE

`-12` restores BTF so `scx_*` schedulers can load. A scheduler comparison needs
more discipline than a kernel comparison:

- install the `scx_*` tool and confirm it is from a compatible release;
- keep BORE as the baseline and load the SCX scheduler for the treatment;
- verify the scheduler actually attached (`scxctl`/the tool's status output)
  before collecting frames;
- use the same game scene and leave enough warm-up time;
- include both a frame-time run and a `schbench` run;
- record the scheduler name/version in the result directory.

Do not compare an SCX run that failed to attach with a BORE run.

## Reading the output

- `rtla osnoise` / `cyclictest`: look at the maximum and the tail, not only the
  average. The isolated-core test is about the worst wakeup, not the mean.
- `schbench`: compare wakeup-latency percentiles at the same thread count.
- `fio`: compare bandwidth and IOPS for the same file size, direct-I/O setting,
  and ZFS dataset. The ARC state changes between runs; discard cold-start
  outliers or warm up first, but be consistent.
- frame times: the 1% low and p99 matter more than mean FPS for stutter.

## What the harness cannot prove

A benchmark run is evidence for one machine, one boot, and one workload. It
does not prove a patch is universally better, and it cannot isolate every
source of noise. Treat a difference smaller than run-to-run variance as
inconclusive, and keep the raw logs so the claim can be rechecked later.
