# akai-linux-kernel

Reproducible kernel builds for my Lenovo Legion on Chimera Linux with a ZFS
root. The current target is Linux **7.2.15**.

## Hardware

- Lenovo Legion laptop
- AMD Rembrandt iGPU + Navi 22 dGPU (`amdgpu`)
- MediaTek MT7921E Wi-Fi, Realtek R8169 Ethernet
- Realtek HDA audio, UVC webcam, i2c-hid touchpad
- NVMe storage, ZFS root on `rpool/ROOT/chimera`
- `legion-laptop` out-of-tree module
- Chimera Linux with dinit

## Configs

The default build always uses the newest fragment profile under
`7.2.15/configs/`: the highest-numbered `eudaimonia-*` directory. Adding a
profile with a higher number makes it the default automatically, so this README
never needs to name a specific version. Profiles are deliberate behavioural
changes, so a newer profile does not necessarily assemble to the same
configuration as an older one.

The per-version history, including which profiles are installed, statically
verified, or boot-tested, lives in `7.2.15/README.md`. The newest profile's own
README documents its changes, removed options, select-induced pins, and
runtime-only tuning.

## Quick start

```sh
git clone git@github.com:akai-hana/akai-linux-kernel.git
cd akai-linux-kernel && sudo ./build.sh
```

Run `./build.sh --help` for options. The build installs the kernel, modules,
ZFS/SPL, `legion-laptop`, and an initramfs, then runs the verifier. It does not
change the ZFSBootMenu default unless `--set-default` is given; that happens
only after the build, install, and verifier all succeed.

## Layout

```
.
├── build.sh                 top-level dispatcher
├── verify.sh                post-install verifier
├── bench.sh                 measurement-harness dispatcher
├── 7.2.15/
│   ├── build.conf           versions, refs, defaults
│   ├── configs/
│   │   ├── eudaimonia-*/    fragment profiles (newest is the build default)
│   │   │   ├── profile.conf
│   │   │   ├── fragments/   topical .config fragments
│   │   │   └── README.md
│   │   └── config-*         monolithic config snapshots
│   ├── patches/             kernel, amd-pstate, and legion patches
│   ├── scripts/             build, assemble, and verify scripts
│   ├── tkg/                 linux-tkg reference inputs
│   └── zfs/                 ckms package configuration
└── docs/
```

The newest `eudaimonia-*` fragments follow the kernel's `kernel/configs/`
style. They are `savedefconfig` deltas from the pinned `v7.2.15` defaults, not
an `allnoconfig` composition. `profile.conf` defines the local version and
merge order; the assembler rejects duplicate symbols and fragments that are not
listed. Every fragment line carries a one-line rationale, and the profile's
README lists the removed options, select-induced pins, and runtime-only tuning.

```sh
profile=$(ls -d 7.2.15/configs/eudaimonia-* | sort -V | tail -n1)
./7.2.15/scripts/assemble-config.sh --profile "$profile" \
    --tree /path/to/clean-linux-7.2.15 --out /tmp/config
```

`--tree` uses the tree's `merge_config.sh` and needs a clean, already-patched
tree for a full `olddefconfig` round trip. Add `--check-ref` only for profiles
that must reproduce a snapshot exactly (for example an older profile against
its reference); newer profiles intentionally differ. Omit `--tree` to compare
fragment symbols only.

Other versions and configs are selected with `--version`, `--fragments`, or
`--config`. Details live in `7.2.15/README.md` and the newest profile's README.

## Measurement

The newest profile keeps BTF so BORE can be compared with `scx_*` schedulers,
and `bench.sh` records the evidence around a boot test. It captures the kernel,
command line, isolation/workqueue masks, governor/EPP state, and tool versions,
then runs whichever of `rtla osnoise`/`cyclictest`, `schbench`, `fio` on the ZFS
pool, and MangoHud frame-time analysis are available:

```sh
sudo ./bench.sh --out ~/bench/eudaimonia-12
./bench.sh --skip-noise --skip-io --frame-log ~/mangohud/game.csv
sudo ./bench.sh --duration 120 --zfs-dir /home/akai
```

Missing tools are skips, not failures. Run the harness once per kernel entry
and compare the `summary.txt` files. Use the same game, CPU affinity, power
profile, and ZFS workload for both sides. The fio harness writes one temporary
file under `--zfs-dir` and removes it on exit. See
[`docs/benchmarking.md`](docs/benchmarking.md) for the full protocol, including
the `workqueue.unbound_cpus` A/B and an sched_ext comparison.

## Testing and rollback

ZFSBootMenu points at the kernel you last selected. `--set-default` updates it
only after the build, install, and verifier succeed, so treat the new entry as
provisional until you have boot-tested it. Check the running and configured
versions instead of assuming a number:

```sh
uname -r
zfs get org.zfsbootmenu:kernel rpool/ROOT/chimera
```

To test a profile, build and install it, then point ZFSBootMenu at its local
version. If it fails, boot any boot-tested entry from the ZFSBootMenu menu and
restore that entry:

```sh
sudo zfs set org.zfsbootmenu:kernel='vmlinuz-7.2.15-<localversion>$' rpool/ROOT/chimera
```

`CONFIG_PSTORE` is built into the current profiles, but the EFI
backend is disabled by default (`EFI_VARS_PSTORE_DEFAULT_DISABLE=y`) and no
RAM/BLK backend is enabled. To capture a failed boot, mount the filesystem with
`mount -t pstore pstore /sys/fs/pstore` and add `efi_pstore.pstore_disable=0`
to the command line. The historical `-03` profile panicked with
`Attempted to kill init!` and the cause was never isolated.

## Notes

- Signing keys are generated by each build and are never stored in this
  repository. ZFS/SPL and `legion-laptop` are signed with the same local key.
- ZFS host IDs and machine-specific boot arguments are not hardcoded.
- On this system use `dinitctl`, not `systemctl`.
- Fragment profiles disable the original BBR driver because it conflicts with
  BBR3 in the BTF ID set. BBR3 remains the default congestion control.
- The newest profile restores BTF and module BTF, so `sched_ext`, bpftrace,
  bpftool, and libbpf CO-RE tools work. `pahole` is required to build it. The
  previous `-11` profile deliberately dropped BTF to save about 4.85 MB; `-12`
  reverses that trade.
- The amd-pstate EPP boost is opt-in at runtime:
  `echo 1 > /sys/module/amd_pstate/parameters/epp_boost`. It only works with a
  non-`performance` governor; the newest profile defaults to `schedutil`.
- Recent profiles drop Intel CPU support, NUMA, hibernation, HSA/P2P, ATA/SATA,
  legacy USB HCI, and zswap. `INTEL_RAPL` stays because it also handles AMD
  RAPL. See `7.2.15/README.md` for the full profile notes.
- If the boot command line forces `cpufreq.default_governor=performance`,
  remove it so `amd-pstate-epp` can honour EPP and the boost. See the newest
  profile's README for the runtime commands.

## License

The scripts and configuration files written for this repository are released
under GPL-2.0-only; see [`LICENSE`](LICENSE). Kernel patches and `legion-laptop`
keep their upstream licenses and authorship (see [`CREDITS.md`](CREDITS.md)),
and OpenZFS remains CDDL-licensed. OpenZFS source is not included here.
