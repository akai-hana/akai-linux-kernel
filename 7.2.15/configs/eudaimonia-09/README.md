# eudaimonia-09 fragments

`eudaimonia-09` is the performance- and thermal-focused successor to the
fixed `-08` profile. It keeps the `-08` fragment layout, restores the ELAN
touchpad, changes the cpufreq governor defaults, and removes another layer of
dead built-in code and runtime accounting. `-08` is frozen; all behavioural
changes live here.

The local version is:

```
CONFIG_LOCALVERSION="-eudaimonia-09"
```

The profile targets absolute throughput and low latency while staying
thermally stable enough not to throttle. It does not add security hardening
options.

## Headline changes from `-08`

### 1. The touchpad works again

`-06`, `-07`, and `-08` disabled `CONFIG_I2C_DESIGNWARE_PLATFORM`. The ELAN
touchpad (`ELAN06FA:00`) sits behind the AMD DesignWare I2C controller
(`AMDI0010:00`), so `i2c_hid`/`i2c_hid_acpi` loaded but never bound to a
device. `-09` restores the platform driver:

```
CONFIG_I2C_DESIGNWARE_PLATFORM=y
```

The I2C-HID stack and HID multitouch support stay enabled. `-04` and `-05`
had this option, which confirms it was a regression introduced in `-06`.

### 2. `schedutil` default and the missing governor override

`-08` defaulted to the `performance` governor. Under `amd_pstate=active`
(the `amd-pstate-epp` setpolicy driver), `performance` forces EPP to
`performance`; `amd-pstate.c` returns `-EBUSY` for any other EPP while the
policy is `performance`. `epp_boost` is then redundant. `-09` changes the
Kconfig default to:

```
CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y
CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y
CONFIG_CPU_FREQ_GOV_PERFORMANCE=y
```

`schedutil` is the default for `has_target` drivers (passive mode), and
`performance` remains built so it can be selected at runtime for A/B
measurements. With `amd_pstate=active` the driver does not use `schedutil`:
the setpolicy interface exposes only `performance` and `powersave`, and
`powersave` is the autonomous EPP policy. The effective fix is therefore to
stop forcing `performance` at runtime; see [Boot command
line](#boot-command-line). The
`cpufreq.energy_performance_preference=balance_performance` argument used
earlier was not a real kernel parameter; the driver's default EPP on this
laptop is already `balance_performance`.

`CONFIG_CPU_FREQ_STAT` is disabled: per-policy transition statistics are only
read by `cpufreq-info`-style tools, and the governor itself does not need them.

### 3. Dead built-in code removed

`-09` removes code for hardware and subsystems this laptop does not have. The
largest groups are:

| Area | Removed |
| --- | --- |
| Intel platform | `ACPI_DPTF`, `AMD_HFI`, `CHROME_PLATFORMS`, `MELLANOX_PLATFORM`, `X86_PLATFORM_DRIVERS_{DELL,HP,UNIWILL}`, `X86_FRED`, `PERF_EVENTS_AMD_BRS`, `X86_CPA_STATISTICS` |
| Firmware / PCI | `GOOGLE_FIRMWARE`, `OVMF_DEBUG_LOG`, `IOMMU_PT_VTDSS`, `PCI_NPEM`, `HOTPLUG_PCI_{CPCI,SHPC}` |
| Frameworks | `SOC_TI`, `EXTCON`, `MEMORY`, `PWM`, `PWM_PROVIDE_GPIO`, `RESET_CONTROLLER`, `GENERIC_PHY`, `MUX_CORE`, `INTERCONNECT`, `HTE`, `HWSPINLOCK`, `DMADEVICES`, `DW_DMAC_PCI`, `ASYNC_TX_DMA` |
| Char/misc | `PVPANIC`, `SERIAL_NONSTANDARD`, `NVRAM`, `ANDROID_BINDER_{IPC,FS}`, `DAX` |
| Media / IR | `RC_CORE`, `BPF_LIRC_MODE2`, `LIRC`, `RC_MAP`, `RC_DECODERS`, `RC_DEVICES`, `MEDIA_CEC_{RC,SUPPORT}`, `STAGING`, `STAGING_MEDIA` |
| Graphics | `AGP`, `DRM_LOAD_EDID_FIRMWARE`, `DRM_DISPLAY_DP_AUX_{CEC,CHARDEV}`, `FB_VESA`, `FRAMEBUFFER_CONSOLE_ROTATION`, `TRACE_GPU_MEM`, `DRM_ACCEL`, `DMABUF_HEAPS_SYSTEM_CC_SHARED` |
| Input | `INPUT_TABLET`, `INPUT_TOUCHSCREEN`, `USB_HIDDEV` |
| Storage | `BLK_DEV_INTEGRITY`, `BLK_DEV_ZONED`, `BLK_SED_OPAL`, `BLK_INLINE_ENCRYPTION(_FALLBACK)`, `BLK_ERROR_INJECTION`, `PARTITION_ADVANCED`, `FUSION`, `NET_FC` |
| Networking | `NET_TULIP` |
| kexec | `KEXEC_HANDOVER`, `LIVEUPDATE` |

`PARTITION_ADVANCED` only hides the foreign partition parsers; `EFI_PARTITION`
and `MSDOS_PARTITION` stay enabled (GPT and MBR keep working).
`DM_INTEGRITY` is already off, so `BLK_DEV_INTEGRITY` has no user here; its
`CRC64` and `CRC_T10DIF` helpers disappear with it. `DRM_AMD_DC` still selects
`CEC_CORE`; only the CEC driver menu and the RC/LIRC stack are gone. UVC and
the AMD display core remain. Disabling `DMADEVICES` also hides
`CRYPTO_DEV_SP_CCP`; the CCP crypto offload was already off, and the `ccp`
module still provides the PSP interface through `CRYPTO_DEV_SP_PSP`.

### 4. Runtime overhead trimmed

These options add work on every context switch, syscall, or block request
without a consumer on this system:

- `VIRT_CPU_ACCOUNTING_GEN`: full-dynticks CPU time accounting; the profile
  runs `NO_HZ_IDLE`, not `NO_HZ_FULL`.
- `IRQ_TIME_ACCOUNTING`: fine-grained IRQ time accounting.
- `BSD_PROCESS_ACCT` and `BSD_PROCESS_ACCT_V3`: BSD process accounting.
- `CHECKPOINT_RESTORE`: CRIU support. This also hides `MEM_SOFT_DIRTY`, which
  depends on it; the explicit `not set` line documents that consequence.
- `RELAY`: relayfs, only used by the removed tracing paths.
- `BOOT_CONFIG`: extra boot-config blob support.
- `LOCK_EVENT_COUNTS`: lock-debug event counters.
- `BPF_KPROBE_OVERRIDE`: only useful with `FUNCTION_ERROR_INJECTION`.
- `IDLE_INJECT`: only for `intel_powerclamp` and tests.
- `DEBUG_BUGVERBOSE_DETAILED`, `EARLY_PRINTK_DBGP`,
  `EARLY_PRINTK_USB_XDBC`, `DEBUG_BOOT_PARAMS`, `FUNCTION_ERROR_INJECTION`,
  `MEMTEST`: diagnostic paths that add text or boot work.

Retained on purpose because they are used at runtime:

- `TASKSTATS`, `TASK_XACCT`, `TASK_IO_ACCOUNTING`, `TASK_DELAY_ACCT`:
  `/proc/PID/io` and `iotop`/`btop`.
- `PSI`: `/proc/pressure` and `btop`.
- `SCHED_INFO`: selected by KVM and required by `TASK_DELAY_ACCT`.
- `HID_BPF`: HID-BPF fixups and tools.
- `X86_CPU_RESCTRL`: functional on this AMD CPU (resctrl).
- `INTEL_RAPL`, `AMD_PMC`, `IDEAPAD_LAPTOP`, `AMD_WBRF`, `DRM_AMD_ACP`:
  power, platform, and audio paths kept from the tested baseline.

## Select-induced dependencies found by the round trip

The `-08` profile got several options indirectly from menus that `-09` removes
(`KEXEC_HANDOVER`, `BOOT_CONFIG`, `BLK_ERROR_INJECTION`, and
`CHECKPOINT_RESTORE`). A plain `savedefconfig` delta does not show those
selects, so they are pinned explicitly in `-09`:

| Symbol | Why it needs a pin |
| --- | --- |
| `CMA` | `KEXEC_HANDOVER` selected `CMA`. Without the pin, `CMA`, `DMA_CMA`, `CMA_AREAS`, `CMA_SYSFS`, and `DMABUF_HEAPS_CMA` silently disappear. |
| `KEXEC_FILE` | `KEXEC_HANDOVER` selected `KEXEC_FILE`. Without the pin, `KEXEC_SIG` and `KEXEC_BZIMAGE_VERIFY_SIG` become invisible. |
| `DEBUG_FS` | `KEXEC_HANDOVER_DEBUGFS` selected `DEBUG_FS` by default. Without the pin, `RAS_CEC` and every driver debug interface disappear. |
| `BLK_DEV_INITRD` | `BOOT_CONFIG` selected it. Without the pin, the kernel cannot unpack the ZFSBootMenu initramfs. |
| `JUMP_LABEL` | `BLK_ERROR_INJECTION` selected it. Without the pin, tracepoints, the scheduler, networking, and KVM lose static-key branches. |
| `PROC_CHILDREN` | `CHECKPOINT_RESTORE` selected it; kept explicitly for ps-style tools that read `/proc/PID/task/TID/children`. |
| `IOSF_MBI` | `INTEL_RAPL_CORE` selects it, so it cannot be `n` while `INTEL_RAPL=m`. It is pinned to `=m` and stays unloaded on AMD. |

A full `olddefconfig` round trip over the patched tree resolves every explicit
`-09` symbol to the requested value. Symbols whose parent menu is disabled
(for example `DELL_WMI_*` under `X86_PLATFORM_DRIVERS_DELL`) remain as
explicit `not set` pins in the fragments but are absent from the resolved
`.config`; that is expected and keeps a future parent default from bringing
the code back.

## Boot command line

The live ZFSBootMenu command line once contained
`cpufreq.default_governor=performance`. With `amd_pstate=active` that pins
the policy to `performance`, which forces EPP to `performance` as well.
Remove it:

```sh
current=$(zfs get -H -o value org.zfsbootmenu:commandline rpool/ROOT/chimera)
new=${current//cpufreq.default_governor=performance/}
sudo zfs set org.zfsbootmenu:commandline="$new" rpool/ROOT/chimera
```

`cpufreq.energy_performance_preference` is not a kernel parameter and can be
dropped as well. The driver already defaults to `balance_performance` EPP on
this laptop. Keep the real `amd_pstate.epp_boost=1` parameter. Also make sure
no init script forces the governor: the tracked `rc.local` used to write
`performance` to every policy, which forced EPP to `performance` again. That
override has been removed.

After rebooting `-09`, confirm:

```sh
cat /sys/devices/system/cpu/cpufreq/policy0/scaling_governor
cat /sys/devices/system/cpu/cpufreq/policy0/energy_performance_preference
```

Expected: `powersave` and `balance_performance`. Under `amd_pstate=active`
the `amd-pstate-epp` driver is a setpolicy driver, so `powersave` is the
autonomous EPP policy, not a low-performance mode; `schedutil` is only used
when booting with `amd_pstate=passive` (where EPP is not exposed). For an A/B
run, switch all policies to `performance` and back:

```sh
for p in /sys/devices/system/cpu/cpufreq/policy*; do
    echo performance | sudo tee "$p/scaling_governor"
done
# ... measure ...
for p in /sys/devices/system/cpu/cpufreq/policy*; do
    echo powersave | sudo tee "$p/scaling_governor"
done
```

Under the `performance` policy, `amd-pstate` reports EPP `performance` only;
that is the point of the A/B, not a bug.

## Runtime tuning that is not in the profile

These are host settings, not kernel config, and are intentionally left out of
the fragments:

- **ZFS ARC**: already capped at 2 GiB in `/etc/modprobe.d/zfs.conf`. Raise it
  only after checking free memory and the workload.
- **ASPM**: leave the firmware default. Test `pcie_aspm=force` only if the
  NVMe or Wi-Fi link shows a real power or latency problem.
- **`schedutil` rate limits**: tune `rate_limit_us` and
  `energy_performance_preference` per policy at runtime; they are policy
  attributes, not Kconfig symbols.
- **Platform profile**: keep `power-profiles-daemon` on `balanced`. Its
  `performance` profile forces the `performance` policy and EPP, which defeats
  the EPP setup above. Use GameMode for the gaming case, or switch the profile
  deliberately for a benchmark.

Measure with `turbostat`, `sensors`, `btop`, and `iotop` rather than guessing.
The profile keeps the accounting and pressure interfaces those tools need.

## Layout

```
eudaimonia-09/
├── profile.conf          profile name, localversion and merge order
├── fragments/
│   ├── core/             general setup, scheduler, cgroups, BPF, memory, modules, kexec
│   ├── arch/             x86_64 and AMD CPU support
│   ├── platform/         ACPI, firmware, PCI, power/thermal, Lenovo, IOMMU, board
│   ├── storage/          block layer, NVMe/SCSI/DM/MD, legacy storage
│   ├── net/              core, congestion control, netfilter, bridge, wired, wireless
│   ├── gpu/              amdgpu, DRM, framebuffer console, dma-buf
│   ├── sound/            HDA and USB audio
│   ├── input/            input core, PS/2, HID and i2c-hid
│   ├── usb/              USB, Type-C and Thunderbolt
│   ├── media/            UVC, CEC and remote control
│   ├── drivers/          TPM, RTC, LEDs, dmaengine
│   ├── virt/             KVM, VFIO and vhost
│   ├── fs/               VFS, ext4/Btrfs, FAT/exFAT/SquashFS and NLS
│   ├── security/         LSMs, keyrings, integrity and crypto
│   └── debug/            tracing, BTF, pstore and early diagnostics
└── README.md
```

Every fragment starts with a `# Help:` line, following the kernel's
`kernel/configs/` style. Each setting belongs to exactly one fragment; the
assembler rejects duplicates. The profile currently sets 731 symbols.

Every symbol line carries a one-line reason. `# Off: ...` marks a disabled
option; `# kept from baseline` means the option was inherited from the tested
baseline and was not independently re-audited. The comments are not part of
the config: stripping them produces byte-identical fragment symbols and the
same resolved `.config`. Symbols not listed in the fragments are the pinned
`v7.2.15` Kconfig defaults, not profile decisions.

## Assembly

From the repository root:

```sh
./7.2.15/scripts/assemble-config.sh --profile 7.2.15/configs/eudaimonia-09 \
    --out /tmp/config-eudaimonia-09
```

Add a clean, already-patched kernel tree to use its `merge_config.sh`:

```sh
./7.2.15/scripts/assemble-config.sh \
    --profile 7.2.15/configs/eudaimonia-09 \
    --tree /path/to/linux-7.2.15 \
    --out /tmp/config-eudaimonia-09
```

`--check-ref` is for profiles that must reproduce a reference config exactly.
`-09` intentionally differs from `-08`, so do not check it against `-08`. A
tree that already has an in-tree `.config` cannot be used with `--tree`
because the round-trip check builds into a separate `O=` directory.

`build.sh` assembles the profile into the source tree and then runs
`make olddefconfig` and `make syncconfig`.

## Changing the profile

1. Edit the fragment that owns the setting. Do not add the same symbol to two
   fragments.
2. If the change is a new concern, add a new `.config` file and list it in
   `profile.conf`.
3. If the intent is to move away from `-09`, record it as a new profile
   (`eudaimonia-10`) instead of silently changing what `-09` means.

The `-09` name is tied to one exact config. Reusing it after a behavioural
change would break comparisons against this profile. `-08` remains unchanged
so it can still be booted as the previous reference.
