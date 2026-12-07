# Linux 7.2.15

Base: upstream stable `v7.2.15` (`03c639b`, "Linux 7.2.15").
Patch set: `patches/0001-linux-tkg-and-local.patch` plus
`patches/0002-amd-pstate-epp-boost.patch`.
Toolchain: clang/LLD 22.1.8, `LLVM=1`, `CONFIG_CC_IS_CLANG=y`.

## Configurations

The highest-numbered `eudaimonia-*` fragment profile under `configs/` is the
build default, so this README never names it explicitly. The table below records
build history in build order; run `uname -r` for the running kernel.

| Config | Local version | Size | `=y` / `=m` | Status |
| --- | --- | --- | --- | --- |
| `configs/config-7.2.15-eudaimonia-01` | `-eudaimonia-01` | 216,065 B | 2328 / 189 | Known-good fallback; kernel `#8`; rebuilt from the known-good config with `CONFIG_BRIDGE=y` and `CONFIG_BRIDGE_NETFILTER=y` for Docker/netavark. BTF, Bluetooth and HDMI audio enabled. Boot-tested. |
| `configs/config-7.2.15-eudaimonia-02` | stored `-eudaimonia-01` | 213,069 B | 2261 / 184 | Historical `#4`; booted but X failed because the module tree did not match. Do not build as-is. |
| `configs/config-7.2.15-eudaimonia-03` | `-eudaimonia-03` | 206,843 B | 2117 / 165 | Historical lean `#7`; panicked with `Attempted to kill init!`. Do not use. |
| `configs/config-7.2.15-eudaimonia-04` | `-eudaimonia-04` | 212,222 B | 2252 / 170 | Conservative lean `#9` based on the `-02` config. Bridge enabled; Bluetooth and HDMI audio disabled. Boot-tested fallback. |
| `configs/config-7.2.15-eudaimonia-05` | `-eudaimonia-05` | 187,572 B | 2038 / 163 | Leaner AMD-only profile based on `-04`. Installed and statically verified, not yet boot-tested. Adds the amd-pstate EPP boost patch and the Terminus 16x32 console font. |
| `configs/config-7.2.15-eudaimonia-06` | `-eudaimonia-06` | 180,462 B | 1887 / 160 | Lean follow-up to `-05`. BBR3 built in and default, `fq` default, TEO idle, exFAT/NLS UTF-8, `BINFMT_MISC=y`, USB serial generic, minimal initramfs. Installed, statically verified (119 checks), and boot-tested. The identical `-07` profile is also boot-tested. |
| `configs/eudaimonia-07/` | `-eudaimonia-07` | fragments | 1887 / 160 | Modular profile with the same settings as `-06` except the local version. Installed, statically verified (119 checks), and boot-tested. |
| `configs/eudaimonia-08/` | `-eudaimonia-08` | fragments | 1863 / 161 | `-07` with dead built-in code removed. Installed, statically verified (119 checks), and boot-tested. Its ELAN touchpad is broken because `I2C_DESIGNWARE_PLATFORM` is off. |
| `configs/eudaimonia-09/` | `-eudaimonia-09` | fragments | 1754 / 162 (resolved) | Successor to the fixed `-08`: restores the I2C DesignWare platform driver for the touchpad and removes another layer of dead code and runtime accounting. Built, installed, statically verified (213 checks), and boot-tested; previous ZFSBootMenu default. With `amd_pstate=active` its `schedutil` default is unused; see the profile README. |
| `configs/eudaimonia-10/` | `-eudaimonia-10` | fragments | 1759 / 162 (resolved) | `-09` plus full dynticks and offloaded RCU for the game CPUs: `CONFIG_NO_HZ_FULL=y`, `CONFIG_RCU_NOCB_CPU=y`, `CONFIG_VIRT_CPU_ACCOUNTING_GEN=y`, `CONFIG_CONTEXT_TRACKING_USER=y`. Built, installed, statically verified (217 checks), boot-tested, and running; now the fallback behind `-11`. The live command line adds `nohz_full=8-15`, `rcu_nocbs=8-15`, `isolcpus=managed_irq,8-15`, `irqaffinity=0-7`, `skew_tick=1`, and `workqueue.unbound_cpus=0-7`. |
| `configs/eudaimonia-11/` | `-eudaimonia-11` | fragments | 1699 / 160 (resolved) | `-10` plus the audited safe dead-code removals, BTF removal, and device-mapper removal. Built, installed, statically verified (251 checks), and boot-tested; it is the running kernel and previous ZFSBootMenu default. `vmlinuz` is 8,957,952 B (1.53 MB smaller than `-10`), the module tree is ~14 MiB, and there are no BTF sections. `-10` remains the conservative fallback. |
| `configs/eudaimonia-12/` | `-eudaimonia-12` | fragments | 1709 / 160 (resolved) | `-11` with BTF and module BTF restored, which brings back `sched_ext`, bpftrace/bpftool, and libbpf CO-RE tooling. Adds the `bench.sh` measurement harness and the repository license; all `-11` dead-code and device-mapper removals stay. ThinLTO was already enabled. Built, installed, statically verified (259 checks), and set as the ZFSBootMenu default; not yet boot-tested. `vmlinuz` is 10,260,480 B, `vmlinux` has a 4,723,004-byte `.BTF` section, module BTF is generated, and `kernelrelease` is `7.2.15-eudaimonia-12`. |

### The `-02` local-version bug

The `-02` config was built while its `CONFIG_LOCALVERSION` still said
`-eudaimonia-01`. The boot entry was named `-02`, but the modules were
installed under `/lib/modules/7.2.15-eudaimonia-01`, so the running `-02`
kernel could not load its modules and X failed.

`scripts/build.sh` now derives the intended local version from the config
filename (`config-7.2.15-eudaimonia-02` -> `-eudaimonia-02`) and overrides the
stored value. It also refuses to continue if `make kernelrelease` does not
match `<version><localversion>`. Only pass `--localversion -eudaimonia-01` if
you explicitly want to reproduce the broken historical build.

### The lean `-04` profile

`-04` is based on the bootable `-02` config and removes Bluetooth and HDMI/DP
audio, which are not used on this laptop:

- no `CONFIG_BT`, `CONFIG_BT_HCIBTUSB`, `CONFIG_BT_MTK`
- no `CONFIG_SND_HDA_CODEC_HDMI` or HDMI ELD/ATI/GENERIC codec options
- no `CONFIG_DRM_PANIC` (also removes the QR panic screen)
- no `CONFIG_XEN`, `CONFIG_CRASH_DUMP`, `CONFIG_KVM_INTEL`, or
  `CONFIG_NUMA_BALANCING`

Retained: `SCHED_BORE`, BBR3, O3/native tuning, `DRM_AMDGPU=m`,
`DRM_AMD_DC=y`, `SND_HDA_INTEL=m` with Realtek/ALC269, `MT7921E=m`,
`R8169=m`, `AMD_IOMMU=y`, `X86_AMD_PSTATE=y`, NVMe, XHCI, pstore,
`CONFIG_DEBUG_INFO_BTF=y`, and the legion-laptop module.

The historical `-03` profile removed BTF and HDCP as well, but it panicked
before init; do not reuse it. The cause was not isolated, so `-04` deliberately
stays closer to the bootable `-02` config.

### The lean `-05` profile

`-05` starts from the boot-tested `-04` config and removes hardware and
features this laptop does not use, while keeping the gaming and container
paths. The main removals are:

- Intel CPU support: `PROCESSOR_SELECT=y` makes `CPU_SUP_INTEL` visible, then
  `CPU_SUP_INTEL`, `CPU_SUP_HYGON`, `CPU_SUP_CENTAUR`, and `CPU_SUP_ZHAOXIN`
  are disabled. `CPU_SUP_AMD=y` remains.
- Intel platform pieces: `X86_INTEL_PSTATE`, `INTEL_IDLE`, Intel IOMMU,
  `INTEL_SCU*`, `INTEL_SOC_PMIC*`, `X86_INTEL_LPSS`, and `INTEL_TURBO_MAX_3`
  are absent. `INTEL_RAPL=m` is kept because the RAPL driver supports AMD.
- NUMA, memory hotplug/hotremove, ACPI hotplug, and hibernation.
- HSA/ROCm device memory: `HSA_AMD*`, `DEVICE_PRIVATE`, `ZONE_DEVICE`,
  `PCI_P2PDMA`, and `HSA_AMD_SVM` are disabled. `HMM_MIRROR` and
  `DRM_AMDGPU_USERPTR` remain for the graphics stack.
- ATA/SATA, legacy USB EHCI/OHCI/UHCI, old PMIC/MFD/GPIO/PINCTRL/SPI drivers,
  DVB/media capture hardware, and inactive LSMs.
- `ZSWAP`/`ZSMALLOC`, `FUSE_DAX`/`FUSE_PASSTHROUGH`, `DRM_AMD_SECURE_DISPLAY`,
  and unused TCP congestion modules. The default congestion control remains
  `cubic`; BBR/BBR3 stay available.

Retained: `SCHED_BORE`, BBR3, O3/native tuning, `DRM_AMDGPU=m`,
`DRM_AMD_DC=y`, `SND_HDA_INTEL=m` with Realtek/ALC269, `MT7921E=m`,
`R8169=m`, `AMD_IOMMU=y`, `X86_AMD_PSTATE=y`, `INTEL_RAPL=m`, NVMe, XHCI,
USB4/Thunderbolt, bridge/veth/nftables, KVM/AMD-V, VFIO, vhost, pstore,
`CONFIG_DEBUG_INFO_BTF=y`, and the legion-laptop module. `KEXEC` and
`KEXEC_FILE` remain for ZFSBootMenu; only `KEXEC_JUMP` is gone because
hibernation is disabled.

AMD CPU mitigations (`RETPOLINE`, `RETHUNK`, `UNRET_ENTRY`, `IBPB_ENTRY`,
`SRSO`, `SLS`, `RETBLEED`, `SPECTRE_V1/V2`, `SSB`, `TSA`, `VMSCAPE`) remain.
Only Intel-specific mitigations disappear with `CPU_SUP_INTEL`.

The 2560x1600 panel makes the default 8x16 console font very small. `-05`
builds in the Terminus 16x32 font (`CONFIG_FONT_TER16x32=y`), which fbcon
selects automatically at that resolution. On a lower-resolution display,
force it with `fbcon=font:TER16x32` on the kernel command line.

### The lean `-06` profile

`-06` starts from `-05` and keeps the gaming, container, ZFS, and eBPF/BTF
paths. It makes BBR3 the built-in default and removes another layer of unused
infrastructure:

- BBR3 is built in and selected by default (`CONFIG_TCP_CONG_BBR3=y`,
  `CONFIG_DEFAULT_BBR3=y`, `CONFIG_DEFAULT_TCP_CONG="bbr3"`), with `fq` as the
  default qdisc. The original `CONFIG_TCP_CONG_BBR` is disabled: both drivers
  define the `tcp_bbr_check_kfunc_ids` BTF ID set, and building both into
  `vmlinux` makes `resolve_btfids` fail on the duplicate set.
- TEO is the only CPU idle governor; menu and ladder are gone. Only the
  performance and schedutil CPU frequency governors remain, and the
  power_allocator thermal governor is disabled.
- Audit, watchdog, lockup detector, hung-task detection, guest hypervisor
  support, 8250 serial, configfs, cuse, autofs, ISO9660/UDF, quota,
  cgroup RDMA/DMEM/HUGETLB/MISC/PERF, module force load/debugfs, randomized
  kstack offsets, page-allocator shuffling, the BIOS corruption check, boot
  printk delay, printk indexing, and the RCU double-check timer are disabled.
- Unused ACPI/input pieces (`ACPI_TAD`, `INPUT_PCSPKR`, `SERIO_RAW`), AMD ISP,
  VFIO debugfs, SCSI low-level/virtio, guest virtio block/PCI/fs/console, and
  USB4 configfs are removed.
- `CONFIG_BINFMT_MISC=y` is restored for dinit's `early-binfmt` service;
  `CONFIG_MD=y` and `CONFIG_BLK_DEV_DM=m` are retained.
- exFAT is available for USB partitions (`CONFIG_EXFAT_FS=m`) with UTF-8
  (`CONFIG_NLS_UTF8=m`); `VFAT_FS=m` and `FAT_FS=m` remain. `USB_SERIAL=m`
  keeps `USB_SERIAL_GENERIC=y` built into the module.
- The initramfs uses `MODULES=list` with only `spl` and `zfs` listed. The
  resulting image is still about 12 MiB because ZFS userland dominates it;
  initramfs hooks also pull in `dm-mod` and `psmouse`.

The `-06` ZFSBootMenu command line sets `amd_pstate.epp_boost=1` and
`cpufreq.energy_performance_preference=balance_performance` while keeping the
`performance` scaling governor.

### The modular `-07` profile

`-07` splits the `-06` config into savedefconfig fragments under
`configs/eudaimonia-07/`. The assembled result is identical to `-06` except
`CONFIG_LOCALVERSION`, which is `-eudaimonia-07`. The profile is split by
subsystem (`core`, `arch`, `platform`, `storage`, `net`, `gpu`, `sound`,
`input`, `usb`, `media`, `drivers`, `virt`, `fs`, `security`, `debug`) and each
setting belongs to exactly one fragment.

The fragments are deltas from the pinned `v7.2.15` Kconfig defaults, not an
`allnoconfig` composition. That keeps the profile small and makes a byte-exact
round trip possible. `profile.conf` lists the merge order and local version;
`assemble-config.sh` rejects duplicate symbols and can check the result against
`-06`. See `configs/eudaimonia-07/README.md`.

### The trimmed `-08` profile

`-08` is the `-07` profile with dead built-in code removed. It is a deliberate
behavioural change from `-07`/`-06` and is tuned for throughput, low latency,
and balanced thermals; it does not add security hardening options.

The removal is based on code that `-07` actually built for hardware this
laptop does not have:

- `VCAP` (Microchip Sparx5/LAN966x switch TCAM) and `PSE_CONTROLLER` (PoE).
- `NET_NCSI`, `NCSI_OEM_CMD_GET_MAC`, and `NCSI_OEM_CMD_KEEP_PHY` (server
  sideband networking).
- `REMOTEPROC` and `REMOTEPROC_CDEV` (remote processor framework), which also
  drops `VIRTIO`/`VIRTIO_ANCHOR` because `REMOTEPROC` selected them.
- `PCIE_DW_DEBUGFS` and `PCIE_DW_PLAT_HOST` (DesignWare PCIe host controller),
  which also drops `PCIE_DW`, `PCIE_DW_HOST`, `PCIE_DW_PLAT`, `PCI_HOST_COMMON`,
  and `PCI_ECAM`; x86 does not use `PCI_ECAM`.
- `PMIC_ADP5520`, `PMIC_DA903X`, `TWL4030_CORE`, and `TWL6040_CORE` (obsolete
  mobile PMIC/MFD support).
- `MACINTOSH_DRIVERS` and `MAC_EMUMOUSEBTN` (the `mac_hid` module).

`REGMAP_I2C` and `MFD_CORE` fall back from built-in to their module default
because the removed built-in drivers no longer select them. USB networking
remains disabled. Menu-only leftovers (`FUSION`, `NET_FC`, `NET_TULIP`) and
non-dead memory/debug features (`DAMON`, `KSM`, `PAGE_REPORTING`,
`MEMORY_FAILURE`) are unchanged. Every fragment line carries a one-line
reason, and the profile README lists the enabled options that remain
dead-code candidates. See `configs/eudaimonia-08/README.md`.

### The performance-tuned `-09` profile

`-09` keeps the `-08` fragment layout, restores the touchpad, and makes the
EPP boot argument effective. `-08` is frozen so it can still be booted as the
previous reference. The changes are driven by the `-08` audit:

- **Touchpad**: restore `CONFIG_I2C_DESIGNWARE_PLATFORM=y`. `-06` through
  `-08` disabled it, so the ELAN `ELAN06FA:00` device behind `AMDI0010:00`
  had no platform driver and `i2c_hid` never bound. `-04`/`-05` had the
  option.
- **Governor/EPP**: default to `CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y` and
  keep `CONFIG_CPU_FREQ_GOV_PERFORMANCE=y` for A/B. Under `amd-pstate-epp`,
  the `performance` governor forces EPP to `performance` and rejects
  `balance_performance`, so the old boot arguments were inert. Remove
  `cpufreq.default_governor=performance` from the ZFSBootMenu command line.
- **Dead code**: remove Intel platform drivers (ACPI DPTF, AMD HFI, Chrome,
  Mellanox, Dell/HP/Uniwill, FRED, AMD BRS, CPA statistics), unused firmware
  and PCI pieces, framework menus (`SOC_TI`, `EXTCON`, `MEMORY`, `PWM`, reset,
  PHY, mux, interconnect, HTE, hwspinlock, dmaengine), char/misc, the
  RC/LIRC/CEC driver menus, AGP and legacy DRM options, input
  touchscreen/tablet, block integrity/zoned/Opal/inline encryption/error
  injection, advanced partition tables, `FUSION`/`NET_FC`/`NET_TULIP`, and
  kexec handover/live update.
- **Runtime overhead**: drop `VIRT_CPU_ACCOUNTING_GEN`,
  `IRQ_TIME_ACCOUNTING`, BSD process accounting, `CHECKPOINT_RESTORE`,
  `RELAY`, `BOOT_CONFIG`, `CPU_FREQ_STAT`, `LOCK_EVENT_COUNTS`,
  `IDLE_INJECT`, and several debug-only options. Keep
  `TASKSTATS`/`TASK_*_ACCT`, `PSI`, `SCHED_INFO`, `HID_BPF`,
  `X86_CPU_RESCTRL`, `INTEL_RAPL`, `AMD_PMC`, `IDEAPAD_LAPTOP`, `AMD_WBRF`,
  and `DRM_AMD_ACP`.
- **Select dependencies**: the removed `KEXEC_HANDOVER` used to select
  `CMA`, `KEXEC_FILE`, and `DEBUG_FS`; the removed `BOOT_CONFIG` selected
  `BLK_DEV_INITRD`; the removed `BLK_ERROR_INJECTION` selected `JUMP_LABEL`;
  and `CHECKPOINT_RESTORE` selected `PROC_CHILDREN`. `-09` pins all of them so
  a full `olddefconfig` round trip cannot silently drop CMA, kexec signature
  verification, debugfs, initramfs support, static-key branches, or the proc
  children file. `INTEL_RAPL_CORE` forces `IOSF_MBI=m`.

See `configs/eudaimonia-09/README.md` for the full list, the boot command line
procedure, and the runtime-only tuning (ZFS ARC, ASPM, schedutil rate limits).

### The lean `-11` profile

`-11` keeps the `-10` fragment layout, boot command line, isolation setup, and
power policy unchanged. It removes code that the live machine audit showed was
unused:

- TPM (`TCG_TPM`, TIS, CRB, TPM2_HMAC), because there is no ACPI TPM and no
  `/dev/tpm*`.
- DAMON and page reporting.
- EDAC and its GHES/scrub/repair helpers; `X86_MCE` and `RAS_CEC` stay for
  machine-check and correctable-error collection.
- PSP, TCP-AO, TCP-MD5, SRv6 HMAC, DCB, MPLS, switchdev, MCTP, and netkit.
- VMGENID and the PS/2 mouse stack (`psmouse` was loaded with zero users; the
  ELAN touchpad is I2C-HID and the i8042 keyboard stays built in).
- The non-x86 XZ BCJ filters and MicroLZMA.
- BTF and module BTF.
- Device mapper (`BLK_DEV_DM`, `dm_mod`); the `CONFIG_MD` menu stays but no MD
  RAID or DM code is built.

Removing BTF necessarily also drops the features whose Kconfig depends on it:
`sched_ext` (`SCHED_CLASS_EXT` and its helpers), `IO_URING_BPF_OPS`,
`NET_SCH_BPF`, `FUNCTION_TRACE_ARGS`, and `PROBE_EVENTS_BTF_ARGS`. Raw eBPF,
kprobes, uprobes, tracepoints, and `HID_BPF` remain. `pahole` is not needed to
build `-11`. Removing EDAC also removes the built-in `EDAC_DECODE_MCE` decoder;
raw MCEs are still logged by `X86_MCE`, just not decoded by EDAC.

The resolved config is 1699 `=y` / 160 `=m`; the module tree is about 14 MiB.
`vmlinuz` shrank from 10,489,856 B to 8,957,952 B (1.53 MB, about 14.6%), and
the kernel has no `.BTF` section. The profile is built, installed, statically
verified (251 checks), and boot-tested; it was the ZFSBootMenu default and is
the running kernel at the time of writing, with `-10` kept as the conservative
fallback. See `configs/eudaimonia-11/README.md` for the full delta and the
BTF/device-mapper tradeoffs.

### The BTF-restored `-12` profile

`-12` keeps the `-11` fragment layout and every `-11` removal, and reverses only
the BTF trade. It restores `CONFIG_DEBUG_INFO_BTF=y` and
`CONFIG_DEBUG_INFO_BTF_MODULES=y`; `sched_ext`
(`CONFIG_SCHED_CLASS_EXT=y`), its `EXT_GROUP_SCHED` / `EXT_SUB_SCHED` helpers,
`IO_URING_BPF_OPS`, `NET_SCH_BPF`, and the BTF-aware probe options come back
with it. `pahole` is required at build time again.

The reason is practical: BTF costs about 4.85 MB resident, while losing it also
removes the scheduler class that lets this machine A/B BORE against
`scx_lavd` and other `scx_*` schedulers. It also removes bpftrace, bpftool
BTF, and libbpf CO-RE support. The original BBR driver remains off because it
and BBR3 would collide in the `tcp_bbr_check_kfunc_ids` BTF ID set.

The review also suggested ThinLTO. It is already enabled in every fragment
profile since `-07` (`CONFIG_LTO_CLANG_THIN=y`); only the unused
`tkg/customization.cfg` reference still says `_lto_mode="no"`. There is no
`-12` LTO change. The suggested router, Waydroid, passthrough-override, and
le9uo extras are deliberately omitted because this laptop does not use them;
see the `-12` profile README.

The new `bench.sh` dispatcher and `7.2.15/scripts/bench.sh` run
`rtla osnoise`/`cyclictest`, `schbench`, `fio` on the ZFS pool, and MangoHud
frame-time analysis when the tools are present. They write the kernel, command
line, isolation masks, governor/EPP state, and results to a timestamped
directory. Missing tools are skips, not failures. Use the same game, power
profile, ZFS workload, and CPU affinity when comparing `-10`, `-11`, and `-12`.
The full protocol, including the `workqueue.unbound_cpus` A/B and sched_ext
comparison, is in [`../docs/benchmarking.md`](../docs/benchmarking.md).

A 6.18 LTS fallback remains a separate tree, not a `7.2.15` profile. Creating
and boot-testing it is a larger change than this profile; `-10` is the current
known-good fallback.

### Docker bridge and audio

The maintained profiles set `CONFIG_BRIDGE=y`,
`CONFIG_BRIDGE_NETFILTER=y`, `CONFIG_STP=y`, and `CONFIG_LLC=y`;
`CONFIG_VETH=m` remains. This fixes the netavark `Not supported (os error 95)`
error.

The Realtek ALC257 is handled by `snd-hda-codec-alc269` plus
`snd-hda-codec-realtek-lib`. There is no module literally named
`snd-hda-codec-realtek` in this kernel, so `modinfo snd_hda_codec_realtek`
reporting "MISSING" is expected and does not mean analog audio is broken.

`-04` still carries `X86_INTEL_PSTATE=y` because it keeps `CPU_SUP_INTEL`.
`-05` disables Intel CPU support, so `X86_INTEL_PSTATE` and `INTEL_IDLE` are
absent; AMD uses `X86_AMD_PSTATE=y`. `MODULE_SIG=y` and `MODULE_SIG_ALL=y` are
enabled, while `MODULE_SIG_FORCE` is off.

## Build

From the repository root:

```sh
sudo ./build.sh
```

This assembles the newest `configs/eudaimonia-*` profile by default. Select a
specific profile or config with `--fragments`/`--config`; other examples:

```sh
newest=$(ls -d 7.2.15/configs/eudaimonia-* | sort -V | tail -n1)
sudo ./build.sh --fragments "$newest"
sudo ./build.sh --config 7.2.15/configs/config-7.2.15-eudaimonia-01
sudo ./build.sh --source /usr/src/ltkg-7.2.15/linux-src-git-07 --skip-patches
sudo ./build.sh --skip-install
sudo ./build.sh --skip-zfs --skip-legion
sudo ./build.sh --set-default
```

Useful options: `--fragments`, `--localversion`, `--build-dir`,
`--legion-source`, `--compiler`, `--jobs`, `--clean`, `--skip-verify`,
`--set-default`, `--zbm-dataset`. Run with `--help`.

`--set-default` updates `org.zfsbootmenu:kernel` on the boot dataset only after
the build, install, and verifier all succeed. The dataset is detected from
`/boot` (falling back to `/`) and can be overridden with `--zbm-dataset`. The
previous default entry is left in place as a fallback.

The script clones the kernel into `.build/linux-7.2.15` unless `--source` is
given. It applies the combined patch, assembles a fragment profile or copies a
monolithic config, sets `CONFIG_LOCALVERSION`, runs `olddefconfig` and
`syncconfig`, builds with `LLVM=1`, installs the modules and image, builds ZFS/SPL, builds
`legion-laptop`, regenerates the initramfs, and runs the verifier.

### Existing source tree

The laptop's current tree is `/usr/src/ltkg-7.2.15/linux-src-git-07`. It is
already patched and contains the build signing key, so:

```sh
sudo ./build.sh --source /usr/src/ltkg-7.2.15/linux-src-git-07 --skip-patches
```

The script overwrites that tree's `.config`. It does not reset the tree.

## ZFS, SPL and legion-laptop

ZFS/SPL 2.4.4 are built through `ckms` against the new kernel. The package
configuration is stored in `zfs/ckms.ini`; the source must already be available
as `/var/lib/ckms/zfs/2.4.4/source` (on this machine it points to
`/usr/src/zfs-2.4.4`). The build script installs `ckms.ini` if it is missing,
but it cannot supply the OpenZFS source.

`ckms` builds as the unprivileged `_ckms` user. Two host prerequisites follow:
`/tmp` must be writable by it (normally `1777`), and the per-build
`certs/signing_key.pem` must be readable. The kernel generates that key as
`0600 root:root`; the build script changes it to `0640 root:_ckms` (falling back
to `0644` if the group does not exist) before invoking `ckms`.

`ckms` can report `already installed` even after the module tree was cleaned.
The script then looks for the signed build output under
`/var/lib/ckms/zfs/2.4.4/<release>/` and installs it as
`/lib/modules/<release>/extra/zfs.ko.zst` and `spl.ko.zst`.

The `-06` module tree contains 166 module files (including ZFS, SPL, and
legion-laptop) and is 16 MiB on disk. ZFS/SPL and legion-laptop all report:

```
vermagic: 7.2.15-eudaimonia-06 SMP preempt mod_unload
```

ZFS/SPL and legion-laptop are signed by the local build key. The current key
ID reported by `modinfo -F sig_key zfs` is
`07:2A:1A:97:E6:F2:3C:72:B2:AA:AC:FC:E3:90:21:44:90:20:BB:39`. The key is not
part of this repository, and a fresh build can generate a different key. The
build script signs `legion-laptop.ko` after installation; the verifier now
reports no unsigned-module warning.

`legion-laptop` comes from
`https://github.com/johnfanv2/LenovoLegionLinux.git` at
`7c19579d13ce686cf1e237699b9a78e80d03c977`. The small patch changes
`kernel_module/Makefile` from `uname --kernel-release` to `uname -r`, because
Chimera's BSD-derived `uname` does not support the GNU long option. The script
clones the repo by default or accepts `--legion-source`.

## Verify

```sh
./verify.sh --krel "$(uname -r)"
./verify.sh --krel 7.2.15-<localversion>   # another installed kernel
```

It checks the four `/boot` artifacts, the config's local version and key
options, the module tree and `modules.dep`, ZFS/SPL/legion-laptop vermagic and
signatures, and the initramfs contents (`zfs.ko`, `spl.ko`,
`scripts/local-top/zfs`, `conf/conf.d/zfs`, `zfs`, `zpool`, `mount.zfs`).

The `-06` initramfs is 11,999,350 bytes; `vmlinuz` is 11,063,296 bytes. The
`-07` initramfs is 12,435,025 bytes; its `vmlinuz` is byte-identical in size
(11,063,296 bytes) because only the local version differs. The verifier
reports `119 passed` for both `-06` and `-07`, with no failures.

The `-08` initramfs is 12,435,961 bytes and `vmlinuz` is 10,911,744 bytes
(smaller than `-07` because the dead built-in code is gone). The verifier also
reports `119 passed` for `-08`. Each profile's verifier block adds checks for
that profile's specific changes; the newest one checks the touchpad driver, the
`schedutil` default, and the pinned select dependencies.

## Boot testing

Check the running kernel and the configured ZFSBootMenu entry instead of
assuming a version:

```sh
uname -r
zfs get -H -o value org.zfsbootmenu:kernel rpool/ROOT/chimera
```

`--set-default` updates the ZFSBootMenu entry only after the build, install,
and verifier succeed, so treat a newly built profile as provisional until it
has been boot-tested. If it panics or X fails, boot a known-good entry from the
ZFSBootMenu menu and point the property back to that entry:

```sh
sudo zfs set org.zfsbootmenu:kernel='vmlinuz-7.2.15-<localversion>$' rpool/ROOT/chimera
```

The historical `-03` (`#7`) panicked with `Attempted to kill init!`; the cause
is unknown. `CONFIG_PSTORE` is built into the current profiles, but the EFI
backend is disabled by default and no RAM/BLK backend is enabled. For crash
capture, mount it with `mount -t pstore pstore /sys/fs/pstore` and add
`efi_pstore.pstore_disable=0` to the command line.

Do not copy the machine's ZFS host ID or `root=zfs:...` command line into other
machines. On dinit systems, use `dinitctl`; `systemctl` is not available.

## amd-pstate EPP boost

`-05` and later profiles include `patches/0002-amd-pstate-epp-boost.patch`. The
feature is opt-in and defaults off:

```sh
echo 1 > /sys/module/amd_pstate/parameters/epp_boost
```

It only acts in active mode on MSR/CPPC systems. `-06` through `-08` enable it
with `amd_pstate.epp_boost=1` and lower EPP to `balance_performance`, but they
also keep the performance governor. Under `amd-pstate-epp`, that governor
forces EPP to `performance` and rejects other values, so the EPP argument and
the boost are inert there.

The newest profile defaults to `schedutil` and keeps `performance` buildable.
Remove `cpufreq.default_governor=performance` from the ZFSBootMenu command line
and keep `cpufreq.energy_performance_preference=balance_performance` and
`amd_pstate.epp_boost=1`; then the EPP setting and the boost take effect.
`-05` still forces EPP `performance` for the same reason.

## linux-tkg reference files

`tkg/customization.cfg` is the linux-tkg configuration used to produce the
source tree, and `tkg/kernelconfig.new` is its saved base config. They are
reference material only; the build script does not run linux-tkg. The
`customization.cfg` still records `_kernel_localversion="eudaimonia-06"` and
`_compiler="llvm"`; the selected config and `--localversion` are authoritative.
