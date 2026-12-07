# eudaimonia-11 fragments

`eudaimonia-11` is the lean successor to `-10`. It keeps every `-10` hardware,
graphics, audio, storage, networking, container, and CPU-isolation setting
unchanged, and removes code that this laptop does not use:

- the safe dead-code set audited against the live machine;
- BTF (the single largest optional runtime saving);
- device mapper.

The local version is:

```
CONFIG_LOCALVERSION="-eudaimonia-11"
```

`-11` is boot-tested and was the ZFSBootMenu default. It is superseded by
`-12`, which restores BTF; `-10` remains available as the conservative
fallback, and nothing in `-10` is edited.

## What changed from `-10`

| Fragment | Symbols | Why |
| --- | --- | --- |
| `drivers/char-misc.config` | `TCG_TPM=n` (drops TIS, CRB, TPM2_HMAC) | No ACPI TPM, no `/dev/tpm*`, no dmesg TPM messages. |
| `core/50-memory.config` | `DAMON=n` (drops PADDR/VADDR/RECLAIM/LRU_SORT/STAT/SYSFS) | DAMON was enabled but never configured. |
| `core/50-memory.config` | `PAGE_REPORTING=n` | Only used by guest memory ballooning (Hyper-V/virtio), not bare metal. |
| `platform/power-thermal.config` | `EDAC=n` (drops GHES, SCRUB, ECS, MEM_REPAIR, DECODE_MCE) | No EDAC memory controller, no ACPI GHES source, no EDAC dmesg output. |
| `net/core.config` | `INET_PSP=n` | PSP Security Protocol is not used. |
| `net/core.config` | `TCP_AO=n`, `TCP_MD5SIG=n`, `IPV6_SEG6_HMAC=n` | No BGP/FRR/SRv6 routing. |
| `net/core.config` | `DCB=n`, `MPLS=n`, `NET_SWITCHDEV=n` | No DCB/switchdev hardware and no MPLS forwarding. |
| `net/core.config` | `MCTP=n`, `NETKIT=n` | No MCTP/BMC management controller and no netkit devices. |
| `virt/kvm-vfio.config` | `VMGENID=n` | Bare metal; the driver only matters to cloned VMs. |
| `input/input-hid.config` | `MOUSE_PS2=n` (drops ALPS/BYD/Synaptics/Elantech protocols) | The touchpad is ELAN I2C-HID. `psmouse` was loaded with zero users. |
| `debug/debug.config` | `DEBUG_INFO_BTF=n`, `DEBUG_INFO_BTF_MODULES=n` | Drops ~4.85 MB of resident BTF; see the tradeoff below. |
| `debug/debug.config` | `XZ_DEC_POWERPC/ARM/ARMTHUMB/ARM64/SPARC/RISCV=n`, `XZ_DEC_MICROLZMA=n` | x86 is the only architecture decompressed here. |
| `storage/nvme-scsi-dm.config` | `BLK_DEV_DM=n`, `DM_UEVENT=n` | No LVM, LUKS, dm-crypt, or other device-mapper use. |
| `security/lsm-keys.config` | `SECURITYFS=y` | Pinned explicitly because TPM removal also removed the only `imply`; lockdown exposes `/sys/kernel/security/lockdown` through it. |

The resolved config drops from 1,759 `=y` / 162 `=m` to 1,699 `=y` / 160 `=m`.
The two modules that disappear are `dm_mod` (139 KiB loaded) and `psmouse`
(47.5 KiB loaded). BTF was 4.85 MB resident.

## BTF tradeoff

`-11` does not build BTF. This is intentional, not an oversight:

- `bpftrace`, `bpftool btf`, and libbpf CO-RE programs that need kernel types
  will not work. Raw eBPF (`BPF_SYSCALL`, `BPF_JIT`, `BPF_EVENTS`, kprobes,
  uprobes, tracepoints, and `HID_BPF`) is still enabled.
- Modules get no `.BTF` section.
- The kernel also loses the features whose Kconfig depends on
  `DEBUG_INFO_BTF`:
  - `SCHED_CLASS_EXT` (`sched_ext`) and its `EXT_GROUP_SCHED` /
    `EXT_SUB_SCHED` helpers;
  - `IO_URING_BPF_OPS`;
  - `NET_SCH_BPF`;
  - `FUNCTION_TRACE_ARGS`, `PROBE_EVENTS_BTF_ARGS`, and
    `MODULE_ALLOW_BTF_MISMATCH`.

  No `scx_*` scheduler tools or services are installed, so the practical loss
  is the CO-RE/BTF tooling above.
- `pahole` is no longer needed to build `-11`. `-10` and earlier still need it.

`CONFIG_DEBUG_INFO_DWARF5=y` stays. It only affects the on-disk `vmlinux`, not
the shipped compressed image or runtime memory; dropping it would save build
time and disk, not RAM.

## Device-mapper and MD

`CONFIG_BLK_DEV_DM` is off, so `dm_mod` is neither installed nor loadable.
Anything that expects `/dev/mapper` or device-mapper ioctls will fail: LVM2,
LUKS/dm-crypt, `dm-verity`, `dm-integrity`, and container storage drivers that
fall back to device mapper. This system uses ZFS for the root, Btrfs for
`/home/akai/mount`, and plain partitions elsewhere, so none of those are in
use.

The `CONFIG_MD` menu symbol stays `=y` but `BLK_DEV_MD` and every `MD_RAID*`
driver were already off in `-10`; `-11` removes the last code under that menu
by disabling device mapper.

## EDAC, TPM, and error reporting

- `EDAC` and its GHES/scrub/repair helpers are gone, including the built-in
  `EDAC_DECODE_MCE` decoder. `X86_MCE` and `X86_MCE_AMD` stay enabled, so
  machine-check exceptions are still detected and logged by the x86 core; they
  are just no longer decoded by EDAC.
- `RAS_CEC` stays enabled. It is a separate correctable-error collector under
  `arch/x86/ras/`, not part of EDAC, and costs about 1 KiB.
- TPM support is gone. `SECURITYFS` is pinned on so the lockdown LSM keeps its
  sysfs interface.

## What is deliberately not removed

These were considered and left alone because they are either functional on
this machine or not clean fragment-level trims:

- UVC/media (`=m`, 797 KiB of modules): kept in case a webcam is attached.
- KVM/VFIO/vhost/vsock (`=m`): kept for VMs and GPU passthrough.
- `AMD_MEM_ENCRYPT` and `KVM_AMD_SEV`: kept for encrypted guests.
- `CPU_MITIGATIONS`: kept; the boot line already uses `mitigations=off`.
- `ideapad-laptop` and `legion-laptop`: kept for Fn keys, battery care, and
  fan control.
- `X86_CPU_RESCTRL`: real; dmesg detects L3 allocation, MB allocation, and L3
  monitoring.
- `intel_rapl_msr`: real on this AMD CPU and reports package/core RAPL.
- `DRM_PANEL` / `DRM_PANEL_BRIDGE`: pulled in by DRM/amdgpu.
- `snd_intel_dspcfg`: selected by the HDA controller and loaded.
- `ACPI_MDIO` and `NET_SELFTESTS`: hidden `def_tristate` symbols tied to
  `ACPI` and `PHYLIB`; a fragment cannot turn them off.
- `CONFIG_MD`: only the menu symbol; no MD code remains.

## Inherited `-10` runtime setup

`-11` inherits the complete `-10` isolation and power setup. The boot command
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
# 7.2.15-eudaimonia-11

grep -E '^(# )?CONFIG_(DEBUG_INFO_BTF|BLK_DEV_DM|TCG_TPM|DAMON|EDAC|MOUSE_PS2)[= ]' /boot/config-$(uname -r)
# every line says "is not set"

test ! -e /sys/kernel/btf/vmlinux && echo 'no kernel BTF'
lsmod | grep -E 'dm_mod|psmouse' || echo 'dm_mod and psmouse not loaded'
ls /sys/kernel/security/lockdown && echo 'securityfs still present'

cat /sys/devices/system/cpu/nohz_full
# 8-15

cat /sys/devices/virtual/workqueue/cpumask
# 00ff

cat /sys/devices/system/cpu/cpufreq/policy0/scaling_governor
# powersave

cat /sys/devices/system/cpu/cpufreq/policy0/energy_performance_preference
# balance_performance

powerprofilesctl get
# balanced
```

Then run the tracked helpers:

```sh
~/.local/bin/check-isolation
7.2.15/scripts/verify.sh --krel 7.2.15-eudaimonia-11
```

## Assembly and boot

Build and install without changing the default:

```sh
doas 7.2.15/scripts/build.sh \
    --fragments 7.2.15/configs/eudaimonia-11 \
    --source /home/akai/git/akai-linux-kernel/.build/linux-7.2.15 \
    --skip-patches
```

`-11` was set as the ZFSBootMenu default manually and then boot-tested:

```sh
doas zfs set 'org.zfsbootmenu:kernel=vmlinuz-7.2.15-eudaimonia-11$' rpool/ROOT/chimera
```

`-10` remains available as the fallback entry. If `-11` fails to boot, set the
property back to `vmlinuz-7.2.15-eudaimonia-10$` from the fallback boot.

## Layout

The fragment layout and merge order are identical to `-10`; see
`profile.conf`. Every fragment starts with a `# Help:` line, each setting
belongs to exactly one fragment, and every symbol line carries a one-line
reason.
