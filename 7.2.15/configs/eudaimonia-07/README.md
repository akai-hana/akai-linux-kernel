# eudaimonia-07 fragments

`eudaimonia-07` is the modular form of `config-7.2.15-eudaimonia-06`. The
assembled config is identical to `-06` except for `CONFIG_LOCALVERSION`:

```
CONFIG_LOCALVERSION="-eudaimonia-07"
```

The split is based on the kernel's own `savedefconfig`, so it records only
values that differ from the `v7.2.15` Kconfig defaults (plus the patches in
`../../patches/`). That is a deliberate difference from
[kfragments](https://github.com/linux-kdevops/kfragments): kfragments composes
from `allnoconfig` and makes every dependency explicit, while this profile must
round-trip an existing boot-tested config exactly. A savedefconfig delta is the
smallest form that does that.

## Layout

```
eudaimonia-07/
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
a future default change cannot silently move them.

## Assembly

From the repository root:

```sh
./7.2.15/scripts/assemble-config.sh --profile 7.2.15/configs/eudaimonia-07 \
    --out /tmp/config-eudaimonia-07
```

Add a clean, already-patched kernel tree to use its `merge_config.sh` and verify
a full round trip:

```sh
./7.2.15/scripts/assemble-config.sh \
    --profile 7.2.15/configs/eudaimonia-07 \
    --tree /path/to/linux-7.2.15 \
    --out /tmp/config-eudaimonia-07 \
    --check-ref 7.2.15/configs/config-7.2.15-eudaimonia-06
```

A tree that already has an in-tree `.config` cannot be used with `--tree`
because the check builds into a separate `O=` directory. Omit `--tree` to
compare only the fragment symbols against the reference; that catches drift
without needing a second kernel tree. Toolchain version symbols and
`CONFIG_LOCALVERSION` are ignored in both modes.

`build.sh` does the same assembly into the source tree and then runs
`make olddefconfig` and `make syncconfig`.

## Changing the profile

1. Edit the fragment that owns the setting. Do not add the same symbol to two
   fragments.
2. If the change is a new concern, add a new `.config` file and list it in
   `profile.conf`.
3. If the intent is to move away from `-06`, record it as a new profile
   (`eudaimonia-08`) instead of silently changing what `-07` means.

The `-07` name is tied to one exact config. Reusing it after a behavioural
change would break the comparison with `-06`.
