# eudaimonia-12 fragments

`eudaimonia-12` is the successor to `-11`. It keeps the `-11` hardware,
graphics, audio, storage, networking, container, CPU-isolation, and dead-code
decisions, and changes only what the follow-up review showed was worth
reversing or adding:

- restore BTF and module BTF, which brings back `sched_ext`, bpftrace, bpftool,
  and libbpf CO-RE tooling;
- add the measurement harness described below;
- declare the repository license;
- leave ThinLTO, which was already enabled, alone.

The local version is:

```
CONFIG_LOCALVERSION="-eudaimonia-12"
```

`-11` is the current running kernel. `-12` has been built, installed, verified,
and set as the ZFSBootMenu default, but it has not been booted yet; treat it as
provisional until the first boot test succeeds. `-11` and `-10` remain available
as fallback entries.

## What changed from `-11`

| Fragment | Symbols | Why |
| --- | --- | --- |
| `debug/debug.config` | `DEBUG_INFO_BTF=y`, `DEBUG_INFO_BTF_MODULES=y` | Restores sched_ext, BTF-aware tracing, bpftrace/bpftool, and module CO-RE types. Costs about 4.85 MB resident. |
| `core/20-scheduler.config` | `SCHED_CLASS_EXT=y`, `EXT_GROUP_SCHED=y`, `EXT_SUB_SCHED=y` | Keeps the BPF scheduling class and its cgroup helpers explicit now that BTF satisfies their dependency. |

Everything removed in `-11` stays removed: TPM, DAMON/page reporting, EDAC,
PSP, TCP-AO/MD5, SRv6 HMAC, DCB/MPLS/switchdev, MCTP/netkit, VMGENID, the PS/2
mouse stack, the non-x86 XZ filters, and device mapper.

## BTF and sched_ext

`-11` dropped BTF for a small runtime saving. That also removed every Kconfig
feature that depends on BTF: `sched_ext`, `IO_URING_BPF_OPS`, `NET_SCH_BPF`,
`FUNCTION_TRACE_ARGS`, `PROBE_EVENTS_BTF_ARGS`, and `MODULE_ALLOW_BTF_MISMATCH`.
On this machine the trade was poor: the saved memory is about 4.85 MB, while
the lost features are the ones needed to A/B BORE against `scx_lavd` or another
`scx_*` scheduler and to use current tracing tools.

`-12` restores BTF. `pahole` is required at build time again. The original BBR
driver stays disabled because it and BBR3 both define
`tcp_bbr_check_kfunc_ids`; with BTF enabled, building both would make
`resolve_btfids` fail. BBR3 remains the default congestion control.

Useful checks after boot:

```sh
test -r /sys/kernel/btf/vmlinux && echo 'kernel BTF present'
bpftool btf dump file /sys/kernel/btf/vmlinux format c | head
grep -E '^(CONFIG_(DEBUG_INFO_BTF|DEBUG_INFO_BTF_MODULES|SCHED_CLASS_EXT|EXT_GROUP_SCHED|EXT_SUB_SCHED))=' /boot/config-$(uname -r)
```

`scx_*` binaries and services are still not installed by this repository. This
profile makes them possible; it does not enable or configure one.

The build resolves to 1,709 `=y` / 160 `=m`. `vmlinuz` is 10,260,480 B
(1,302,528 B larger than `-11`), `vmlinux` contains a 4,723,004-byte `.BTF`
section, every module gets its own `.BTF` section, and `make kernelrelease`
reports `7.2.15-eudaimonia-12`. The post-install verifier reports 259 passed,
0 failed, 0 warnings.

## ThinLTO is already on

The linux-tkg reference file still says `_lto_mode="no"`, but that file is not
used by the build. Every fragment profile since `-06`, including `-11` and
`-12`, sets:

```
CONFIG_LTO_CLANG_THIN=y
```

So ThinLTO is not a `-12` change. Any future comparison should use the resolved
`/boot/config-<release>` instead of the stale `tkg/customization.cfg` value.
The build already passes `LLVM=1`; ZFS/SPL and `legion-laptop` are built through
the same clang/LLD toolchain.

## Measurement harness

The new `bench.sh` dispatcher and `scripts/bench.sh` record evidence instead of
asserting a result. The harness captures the running kernel and command line,
the isolated CPU mask, the workqueue mask, governor/EPP state, and tool
versions, then runs whichever of these are available:

- `rtla osnoise top` (or `cyclictest`) on the isolated CPUs;
- `schbench` under the isolated CPU affinity;
- `fio` sequential write, sequential read, and random read on a temporary file
  on the ZFS pool;
- MangoHud CSV frame-time analysis, or a game launched under MangoHud.

Missing tools are reported as skips, not failures. The fio file is removed on
exit. See the repository README for examples and the recommended A/B protocol.

## Deliberately not added

These were considered and skipped because this machine does not use them or
because they are not appropriate for a ZFS-root laptop:

- PCIe ACS override: only useful when IOMMU groups block GPU passthrough; the
  existing KVM/VFIO path does not require overriding the topology.
- Binder: only needed for Waydroid; upstream binderfs already covers the normal
  container path if it is ever added.
- Full-cone NAT, `FLOWOFFLOAD`, Cloudflare TCP collapse, and Steam Deck
  drivers: router or other-hardware features.
- le9uo: protects the page cache, but this root filesystem caches in the ZFS
  ARC, so the benefit would be small and the extra out-of-tree code is not
  justified.
- An LTS fallback tree: valuable, but it belongs in a separate `6.18/` tree,
  not in a `7.2.15` profile. `-10` remains the current known-good fallback.

## Inherited `-10` runtime setup

`-12` inherits the complete `-10` isolation and power setup. The boot command
line, the `nohz_full=` / `rcu_nocbs=` split, the `rcuo*` kthread pinning, the
`workqueue.unbound_cpus=0-7` mask, the `powersave` + `balance_performance` EPP
policy, the `power-profiles-daemon` `balanced` requirement, and GameMode's
temporary `performance` switch are unchanged. See
[`../eudaimonia-10/README.md`](../eudaimonia-10/README.md) for the full
explanation and verification commands.

The short version:

```
CONFIG_NO_HZ_FULL=y
CONFIG_RCU_NOCB_CPU=y
CONFIG_VIRT_CPU_ACCOUNTING_GEN=y
CONFIG_CONTEXT_TRACKING_USER=y

nohz_full=8-15 rcu_nocbs=8-15 isolcpus=managed_irq,8-15 irqaffinity=0-7 \
    skew_tick=1 workqueue.unbound_cpus=0-7
```

## Verify after boot

```sh
uname -r
# 7.2.15-eudaimonia-12

grep -E '^(CONFIG_(DEBUG_INFO_BTF|DEBUG_INFO_BTF_MODULES|SCHED_CLASS_EXT|BLK_DEV_DM|TCG_TPM|DAMON|EDAC|MOUSE_PS2)[= ])' /boot/config-$(uname -r)
# BTF and sched_ext are y; the -11 removals are still "is not set"

test -r /sys/kernel/btf/vmlinux && echo 'kernel BTF present'
lsmod | grep -E 'dm_mod|psmouse' || echo 'dm_mod and psmouse not loaded'
ls /sys/kernel/security/lockdown && echo 'securityfs still present'

cat /sys/devices/system/cpu/nohz_full
# 8-15

cat /sys/devices/virtual/workqueue/cpumask
# 00ff

powerprofilesctl get
# balanced
```

Then run the tracked helpers:

```sh
~/.local/bin/check-isolation
7.2.15/scripts/verify.sh --krel 7.2.15-eudaimonia-12
./bench.sh --out ~/bench/eudaimonia-12
```

## Assembly and boot

`-12` is installed and `rpool/ROOT/chimera` now has:

```
org.zfsbootmenu:kernel=vmlinuz-7.2.15-eudaimonia-12$
```

To rebuild without changing the default:

```sh
doas 7.2.15/scripts/build.sh \
    --fragments 7.2.15/configs/eudaimonia-12 \
    --source /home/akai/eudaimonia/akai-linux-kernel/.build/linux-7.2.15 \
    --skip-patches
```

The build script now trusts the source checkout for its own Git operations, so
a root build can use a source tree owned by the invoking user.

If `-12` fails to boot, select the `-11` or `-10` entry in ZFSBootMenu and
restore that entry with the property shown in the parent README.

## Layout

The fragment layout and merge order are identical to `-11`; see `profile.conf`.
Every fragment starts with a `# Help:` line, each setting belongs to exactly one
fragment, and every symbol line carries a one-line reason.
