# eudaimonia-10 fragments

`eudaimonia-10` is the full-dynticks successor to `-09`. It keeps the `-09`
fragment layout and every hardware, graphics, audio, storage, and container
setting unchanged. The only behavioural delta is CPU isolation support in the
kernel:

```
CONFIG_NO_HZ_FULL=y
CONFIG_RCU_NOCB_CPU=y
CONFIG_VIRT_CPU_ACCOUNTING_GEN=y
CONFIG_CONTEXT_TRACKING_USER=y
```

`CONFIG_NO_HZ_IDLE` is the alternative choice and is explicitly disabled.

The local version is:

```
CONFIG_LOCALVERSION="-eudaimonia-10"
```

`-10` is a latency/jitter profile, not a throughput profile. Full dynticks
stops the scheduler tick on a CPU that is running exactly one task, and
offloaded RCU callbacks keep RCU from waking those CPUs. Neither changes the
average cost of useful work; they reduce the chance that a timer tick or an
RCU callback interrupts a game thread. The gain only exists on CPUs that are
isolated and actually run the game, so the boot command line is part of the
configuration.

## What changed from `-09`

| Fragment | Symbol | Why |
| --- | --- | --- |
| `core/20-scheduler.config` | `CONFIG_NO_HZ_FULL=y` | Stop the tick on isolated CPUs running one task. |
| `core/20-scheduler.config` | `CONFIG_NO_HZ_IDLE` not set | `NO_HZ_IDLE` and `NO_HZ_FULL` are one Kconfig choice. |
| `core/20-scheduler.config` | `CONFIG_CONTEXT_TRACKING_USER=y` | Pin the context-tracking code that `NO_HZ_FULL` needs. |
| `core/20-scheduler.config` | `CONFIG_RCU_NOCB_CPU=y` | Allow `rcu_nocbs=` to offload callbacks. |
| `core/10-general.config` | `CONFIG_VIRT_CPU_ACCOUNTING_GEN=y` | Accurate per-task CPU time on full-dynticks CPUs. |

`CONFIG_IRQ_TIME_ACCOUNTING` stays off. It adds per-interrupt accounting work
and is not needed for the isolation itself. `CONFIG_RCU_EXPERT=y` was already
present in `-09` and remains a dependency of `RCU_NOCB_CPU`.

Everything else is inherited from `-09`, including the `-09` dead-code
removals, the touchpad fix, `schedutil` as the built-in default, BBR3, BORE,
ZFS, KVM/VFIO, and the AMD-only platform support.

## Boot command line

The kernel options are inert without the matching boot arguments. The live
ZFSBootMenu command line adds:

```
nohz_full=8-15 rcu_nocbs=8-15 isolcpus=managed_irq,8-15 irqaffinity=0-7 skew_tick=1 workqueue.unbound_cpus=0-7
```

- `nohz_full=8-15` selects the full-dynticks CPUs. It is the only way to turn
  the compiled `NO_HZ_FULL` support on, and it implies the RCU callback
  offload that `rcu_nocbs=` would request.
- `rcu_nocbs=8-15` is kept explicit. It is redundant with `nohz_full=` on this
  kernel, but it documents the intent and is harmless.
- `isolcpus=managed_irq,8-15` keeps managed interrupts whose affinity mask
  covers both sets on the housekeeping CPUs. It does **not** remove the CPUs
  from scheduler load balancing: `isolcpus=` applies only the flags that are
  named, and the scheduler-domain flag is `domain`.
- `irqaffinity=0-7` makes the housekeeping CPUs the default IRQ destination.
- `skew_tick=1` staggers the remaining ticks across CPUs so they do not fire
  together.
- `workqueue.unbound_cpus=0-7` constrains unbound workqueues to the
  housekeeping CPUs. Without it, their workers may run on `8-15` even though
  those CPUs are isolated, injecting kernel work into the game set. The
  trade-off is that unbound workqueues have eight CPUs instead of sixteen, so
  some asynchronous kernel work has less parallelism.

The split is four physical cores (eight threads) for the game set and four
physical cores for housekeeping and I/O:

```
housekeeping:  0-7    (cores 0-3)  IRQs, kernel threads, desktop
game set:      8-15   (cores 4-7)  full dynticks, game threads
```

The game is placed on `8-15` by affinity, not by the boot parameter:
`gamemode`'s `pin_cores=8-15` does this for every GameMode client, and `renice`
gives the client a negative nice value so background work loses CPU
contention. `taskset -c 8-15` does the same for launches that do not use
GameMode. This keeps the CPUs available to ordinary work when no game is
running, which is why the `domain` flag is deliberately not set.

If you want boot-time scheduler-domain isolation as well, use
`isolcpus=domain,managed_irq,8-15`. That is irreversible and confines every
unpinned task to `0-7`; full-throughput builds then need `taskset -c 0-15`.
`nohz_full=` and the `domain` flag must select the same CPUs. The
kernel's own `Documentation/admin-guide/cpu-isolation.rst` example uses
`managed_irq` plus a runtime cpuset for the same reason.

`-09` does not have `CONFIG_NO_HZ_FULL` or `CONFIG_RCU_NOCB_CPU`, so it prints
unknown-parameter messages for `nohz_full=` and `rcu_nocbs=` if it is booted
as a fallback. It still honours `isolcpus=managed_irq`, `irqaffinity=`, and
`skew_tick=`, so the fallback keeps IRQ isolation. Remove those arguments to
restore the old behaviour.

## Verify after boot

```sh
uname -r
# 7.2.15-eudaimonia-10

grep -E 'NO_HZ_FULL|RCU_NOCB_CPU|VIRT_CPU_ACCOUNTING_GEN' /boot/config-$(uname -r)
# CONFIG_NO_HZ_FULL=y
# CONFIG_RCU_NOCB_CPU=y
# CONFIG_VIRT_CPU_ACCOUNTING_GEN=y

cat /sys/devices/system/cpu/nohz_full
# 8-15

cat /sys/devices/system/cpu/isolated
# empty: no boot-time scheduler-domain isolation is configured

cat /sys/devices/virtual/workqueue/cpumask
# 00ff: unbound workqueues are confined to 0-7
```

Housekeeping and IRQ state:

```sh
for f in /proc/irq/*/effective_affinity_list /proc/irq/*/smp_affinity_list; do
    [ -r "$f" ] && printf '%s %s\n' "$f" "$(cat "$f")"
done | grep -E '(^|/)(amdgpu|nvme|xhci|snd)' || true
```

Expect the multi-CPU device IRQs (`amdgpu`, `xhci`, HDA, network) to be
narrowed to `0-7`. NVMe is different: the driver builds one I/O queue per CPU
and each queue's mask is a single CPU, so queues on `8-15` remain there. That
is intended: such a queue only fires for I/O submitted from its own CPU, so
background I/O on the housekeeping CPUs cannot interrupt the game. Some
per-CPU interrupts (timer, IPI, thermal) also cannot be moved; that is normal.
Read `effective_affinity_list` rather than `smp_affinity_list` for managed
IRQs, because the former shows where the interrupt is actually delivered.

Confirm the game set:

```sh
gamemodelist      # while a game is running: PSR should be 8-15
taskset -pc "$(pgrep -n <game>)"   # 8-15
```

The tracked `check-isolation` helper in the dotfiles runs the config, command
line, `nohz_full`, and IRQ checks above with pass/fail output:

```sh
~/.local/bin/check-isolation
```

## Assembly and boot

```sh
sudo ./build.sh --fragments 7.2.15/configs/eudaimonia-10 \
    --source /home/akai/git/akai-linux-kernel/.build/linux-7.2.15 \
    --skip-patches --set-default
```

The `-09` entry remains available from ZFSBootMenu. Use it if `-10` fails to
boot or a workload regresses; set `org.zfsbootmenu:kernel` back to
`vmlinuz-7.2.15-eudaimonia-09$` and remove the isolation arguments from
`org.zfsbootmenu:commandline` to restore the old behaviour.

## Layout

The fragment layout and merge order are identical to `-09`; see
`eudaimonia-09/profile.conf`. Every fragment starts with a `# Help:` line,
each setting belongs to exactly one fragment, and every symbol line carries a
one-line reason.
