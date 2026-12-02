# eudaimonia-08 fragments

`eudaimonia-08` is the modular `-07` profile with dead built-in code removed.
Unlike `-07`, it is a deliberate behavioural change and is not expected to
round-trip `-06`; the assembled config differs by the settings listed below.
The local version is:

```
CONFIG_LOCALVERSION="-eudaimonia-08"
```

The profile is tuned for throughput and low latency on this laptop, with
balanced thermals. It does not add security hardening options.

## What changed from `-07`

These options built code for hardware this laptop does not have, so they are
disabled in `-08`:

- `VCAP`: Microchip Sparx5/LAN966x switch TCAM library.
- `NET_NCSI`, `NCSI_OEM_CMD_GET_MAC`, `NCSI_OEM_CMD_KEEP_PHY`: NCSI server
  sideband stack.
- `REMOTEPROC`, `REMOTEPROC_CDEV`: remote processor framework. This also drops
  `VIRTIO` and `VIRTIO_ANCHOR`, which `REMOTEPROC` selected, so the virtio
  front-end options disappear from the config.
- `PCIE_DW_DEBUGFS`, `PCIE_DW_PLAT_HOST`: DesignWare PCIe host controller.
  This also drops `PCIE_DW`, `PCIE_DW_HOST`, `PCIE_DW_PLAT`, `PCI_HOST_COMMON`,
  and `PCI_ECAM`; x86 uses its own PCI host code, not `PCI_ECAM`.
- `PSE_CONTROLLER`: Power Sourcing Equipment (PoE) framework.
- `PMIC_ADP5520`, `PMIC_DA903X`, `TWL4030_CORE`, `TWL6040_CORE`: obsolete
  mobile PMIC/MFD support.
- `MACINTOSH_DRIVERS`, `MAC_EMUMOUSEBTN`: the `mac_hid` module.
- USB networking stays off: `# CONFIG_USB_NET_DRIVERS is not set`.

Two helpers fall back to their module default because the removed built-in
drivers no longer select them: `REGMAP_I2C` and `MFD_CORE` become `=m` instead
of `=y`. `REGMAP_IRQ` disappears with its last user.

Menu-only leftovers such as `FUSION`, `NET_FC`, and `NET_TULIP` are kept: they
currently enable no sub-drivers, so they add no objects. Optional memory and
debug features (`DAMON`, `KSM`, `PAGE_REPORTING`, `MEMORY_FAILURE`) are also
kept because they are not dead code for this configuration.

## Layout

```
eudaimonia-08/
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
assembler rejects duplicates. A fragment does not need to repeat symbols that
the pinned Kconfig defaults already provide, but important defaulted values
(such as `SCHED_BORE`, module signing, or `AMD_IOMMU`) are pinned explicitly so
a future default change cannot silently move them. The `-08` removals are also
written as explicit `# CONFIG_... is not set` pins so a default change cannot
silently bring the dead code back.

Every symbol line carries a one-line reason. `# Off: ...` marks a disabled
option; `# kept from baseline` means the option was inherited from the tested
`-06` configuration and was not independently re-audited; `# likely unused`
marks an enabled option that looks like remaining dead code for this laptop.
The comments are not part of the config: stripping them produces byte-identical
fragment symbols and the same resolved `.config`. The annotations cover the 726
symbols the profile sets. Symbols not listed here are the pinned `v7.2.15`
Kconfig defaults, not profile decisions.

## Enabled dead-code candidates

These options are enabled in `-08` but look unnecessary for this laptop. They
are kept on purpose so `-08` stays a pure dead-code trim of the tested
baseline; remove them in a later profile only after confirming the effect.

| Symbol | Why it is suspicious |
| --- | --- |
| `X86_CPU_RESCTRL` | Intel RDT resource control; this CPU is AMD. |
| `IOSF_MBI` | Intel SoC sideband access; not used on AMD. |
| `PVPANIC` | QEMU pvpanic device; the laptop is bare metal. |
| `SERIAL_NONSTANDARD` | Legacy non-standard serial ports; none present. |
| `NVRAM` | `/dev/nvram`; not useful under UEFI. |
| `AGP` | AGP graphics; the laptop is PCIe-only. |
| `DMABUF_HEAPS_SYSTEM_CC_SHARED` | Heap for decrypted confidential VMs; not used. |
| `ACPI_DPTF` | Intel DPTF; not used on AMD. |
| `SOC_TI` | TI SoC drivers; not used on this AMD platform. |
| `GOOGLE_FIRMWARE` | Google firmware drivers; no Chrome device. |
| `OVMF_DEBUG_LOG` | OVMF debug log; not used on bare metal. |
| `IOMMU_PT_VTDSS` | Intel VT-d second-stage page table; not used on AMD. |
| `CHROME_PLATFORMS` | Chrome platform menu; no Chrome device. |
| `MELLANOX_PLATFORM` | Mellanox platform drivers; no such hardware. |
| `X86_PLATFORM_DRIVERS_UNIWILL` | Uniwill platform menu; this is a Legion. |
| `X86_PLATFORM_DRIVERS_DELL` | Dell platform menu; no Dell hardware. |
| `X86_PLATFORM_DRIVERS_HP` | HP platform menu; no HP hardware. |
| `PCI_NPEM` | Native PCIe enclosure management; no enclosure. |
| `HOTPLUG_PCI_CPCI` | CompactPCI hotplug; no CompactPCI. |
| `HOTPLUG_PCI_SHPC` | SHPC hotplug; not used on this laptop. |
| `RC_CORE`, `LIRC` | IR remote-control core; no IR receiver is known on this laptop. |
| `ANDROID_BINDER_IPC`, `ANDROID_BINDERFS` | Android containers; only needed for Waydroid/Anbox. |
| `AIX_PARTITION`, `MAC_PARTITION`, `BSD_DISKLABEL`, `MINIX_SUBPARTITION`, `SOLARIS_X86_PARTITION`, `LDM_PARTITION`, `KARMA_PARTITION` | Foreign partition-table formats; the disk uses GPT. |
| `FUSION`, `NET_FC`, `NET_TULIP`, `STAGING`, `STAGING_MEDIA` | Menu-only leftovers; they build no objects without a sub-driver. |

## Assembly

From the repository root:

```sh
./7.2.15/scripts/assemble-config.sh --profile 7.2.15/configs/eudaimonia-08 \
    --out /tmp/config-eudaimonia-08
```

Add a clean, already-patched kernel tree to use its `merge_config.sh`:

```sh
./7.2.15/scripts/assemble-config.sh \
    --profile 7.2.15/configs/eudaimonia-08 \
    --tree /path/to/linux-7.2.15 \
    --out /tmp/config-eudaimonia-08
```

`--check-ref` is for profiles that must reproduce a reference config exactly,
such as `-07` against `-06`. `-08` intentionally differs, so it should not be
checked against `-06`. A tree that already has an in-tree `.config` cannot be
used with `--tree` because the round-trip check builds into a separate `O=`
directory.

`build.sh` assembles the profile into the source tree and then runs
`make olddefconfig` and `make syncconfig`.

## Changing the profile

1. Edit the fragment that owns the setting. Do not add the same symbol to two
   fragments.
2. If the change is a new concern, add a new `.config` file and list it in
   `profile.conf`.
3. If the intent is to move away from `-08`, record it as a new profile
   (`eudaimonia-09`) instead of silently changing what `-08` means.

The `-08` name is tied to one exact config. Reusing it after a behavioural
change would break comparisons against this profile.
