# 7.2.15 configs

These are snapshots of `/boot/config-7.2.15-eudaimonia-*` from the laptop,
plus the `eudaimonia-*/` fragment profiles. Monolithic snapshots are used as-is
by `../scripts/build.sh`, which only rewrites `CONFIG_LOCALVERSION`. Fragment
profiles are assembled first; see the newest profile's README.

The highest-numbered `eudaimonia-*` profile is the build default. The table
below records build history and does not name the default, so it does not need
to change when a new profile is added.

| File | Local version inside | `=y` / `=m` | Purpose |
| --- | --- | --- | --- |
| `config-7.2.15-eudaimonia-01` | `-eudaimonia-01` | 2328 / 189 | Known-good fallback. Kernel `#8` adds `CONFIG_BRIDGE=y` and `CONFIG_BRIDGE_NETFILTER=y`. BTF, Bluetooth, HDMI audio. |
| `config-7.2.15-eudaimonia-02` | `-eudaimonia-01` (stale) | 2261 / 184 | Historical `#4`. Booted, but X failed because the boot entry was named `-02` while modules were installed under `-01`. |
| `config-7.2.15-eudaimonia-03` | `-eudaimonia-03` | 2117 / 165 | Historical lean `#7`. Panicked with `Attempted to kill init!`; do not use. |
| `config-7.2.15-eudaimonia-04` | `-eudaimonia-04` | 2252 / 170 | Conservative lean `#9` based on the `-02` config. Bridge enabled; Bluetooth and HDMI audio disabled. Boot-tested fallback. |
| `config-7.2.15-eudaimonia-05` | `-eudaimonia-05` | 2038 / 163 | Leaner AMD-only profile based on `-04`: no Intel CPU support, NUMA, hibernation, HSA/P2P, ATA/SATA, legacy USB HCI, inactive LSMs, or zswap. Adds the amd-pstate EPP boost patch and enables `CONFIG_FONT_TER16x32` for the 2560x1600 panel. Installed and statically verified, not yet boot-tested. |
| `config-7.2.15-eudaimonia-06` | `-eudaimonia-06` | 1887 / 160 | Lean follow-up to `-05`: BBR3 built in and default, original BBR disabled, `fq` default, TEO idle, audit/watchdog/guest-virtio/legacy infrastructure removed, exFAT/NLS UTF-8, `BINFMT_MISC=y`, USB serial generic, minimal initramfs. Installed, statically verified (119 checks), and boot-tested. The identical `-07` profile is also boot-tested. |
| `eudaimonia-07/` | `-eudaimonia-07` | 1887 / 160 | Modular profile assembled from `eudaimonia-07/fragments/`. Identical to `-06` except the local version. Installed, statically verified (119 checks), and boot-tested. |
| `eudaimonia-08/` | `-eudaimonia-08` | 1863 / 161 | `-07` with dead built-in code removed. Installed, statically verified (119 checks), and boot-tested. Its ELAN touchpad is broken because `I2C_DESIGNWARE_PLATFORM` is off. |
| `eudaimonia-09/` | `-eudaimonia-09` | 1754 / 162 (resolved) | Successor to the fixed `-08`: restores the I2C DesignWare platform driver for the touchpad and removes another layer of dead code and runtime accounting. Built, installed, statically verified (213 checks), and boot-tested; previous ZFSBootMenu default. With `amd_pstate=active` its `schedutil` default is unused; see the profile README. |
| `eudaimonia-10/` | `-eudaimonia-10` | 1759 / 162 (resolved) | `-09` plus full dynticks and offloaded RCU for the game CPUs: `CONFIG_NO_HZ_FULL=y`, `CONFIG_RCU_NOCB_CPU=y`, `CONFIG_VIRT_CPU_ACCOUNTING_GEN=y`, `CONFIG_CONTEXT_TRACKING_USER=y`. Built, installed, statically verified (217 checks), boot-tested, and running; now the fallback behind `-11`. The live command line adds `nohz_full=8-15`, `rcu_nocbs=8-15`, `isolcpus=managed_irq,8-15`, `irqaffinity=0-7`, `skew_tick=1`, and `workqueue.unbound_cpus=0-7`. |
| `eudaimonia-11/` | `-eudaimonia-11` | 1699 / 160 (resolved) | `-10` plus the audited safe dead-code removals, BTF removal, and device-mapper removal. Drops TPM, DAMON/page reporting, EDAC, PSP, TCP-AO/MD5, SRv6 HMAC, DCB/MPLS/switchdev, MCTP/netkit, VMGENID, the PS/2 mouse stack, non-x86 XZ filters, `dm_mod`, and BTF. Built, installed, statically verified (251 checks), and boot-tested; it is the running kernel and previous ZFSBootMenu default. `vmlinuz` is 8,957,952 B (1.53 MB smaller than `-10`), the module tree is ~14 MiB, and there are no BTF sections. `-10` remains the conservative fallback. |
| `eudaimonia-12/` | `-eudaimonia-12` | 1709 / 160 (resolved) | `-11` with BTF and module BTF restored, bringing back `sched_ext`, bpftrace/bpftool, and libbpf CO-RE tooling. Adds the measurement harness and the repository license; all `-11` dead-code and device-mapper removals stay. ThinLTO was already enabled. Built, installed, statically verified (259 checks), and set as the ZFSBootMenu default; not yet boot-tested. `vmlinuz` is 10,260,480 B, `vmlinux` has a 4,723,004-byte `.BTF` section, module BTF is generated, and `kernelrelease` is `7.2.15-eudaimonia-12`. |

The build script infers the target local version from the filename for
monolithic configs:

```
config-7.2.15-eudaimonia-02  ->  -eudaimonia-02
```

That is intentional. The `-02` file was built with `-eudaimonia-01` on disk,
so naming the boot entry `-02` produced a kernel whose modules were installed
under `-01`. Let the script fix it, or pass `--localversion` explicitly.

## Choosing one

The highest-numbered `eudaimonia-*` fragment profile is the build default. It
is not treated as stable until it has been built, verified, and boot-tested;
`uname -r` reports the running kernel, and the table above records which builds
have been boot-tested.

```sh
sudo ./build.sh
newest=$(ls -d 7.2.15/configs/eudaimonia-* | sort -V | tail -n1)
sudo ./build.sh --fragments "$newest"
sudo ./build.sh --config 7.2.15/configs/config-7.2.15-eudaimonia-04
sudo ./build.sh --config 7.2.15/configs/config-7.2.15-eudaimonia-01
```

`eudaimonia-11` drops BTF, so `pahole` is not needed for it. `-10` and earlier,
and `-12` again, enable `CONFIG_DEBUG_INFO_BTF=y` and do need `pahole`. `-12`
keeps every `-11` removal but restores BTF so `sched_ext`, bpftrace, and CO-RE
tooling work. `-04` removes Bluetooth
and HDMI audio, and keeps the Realtek ALC257
analog audio path. `-05` additionally removes Intel CPU support, NUMA,
hibernation, HSA/P2P, ATA/SATA, legacy USB HCI, inactive LSMs, and zswap. `-06`
makes BBR3 the built-in default and removes another layer of unused
infrastructure while keeping AMD IOMMU/pstate, RAPL, KVM/VFIO/vhost, ZFS,
eBPF/BTF, and the same graphics, audio, Wi-Fi, and Ethernet drivers. `-03` is
historical and panics.

Fragment profiles disable `CONFIG_TCP_CONG_BBR` because the BBR3 patch and the
original BBR driver both define the `tcp_bbr_check_kfunc_ids` BTF ID set.
Building both into `vmlinux` makes `resolve_btfids` fail on the duplicate set;
BBR3 remains the default congestion control. `-11` keeps the original BBR
disabled even though it no longer builds BTF, and `-12` must keep it disabled
because BTF is back.

## Fragment profile

The newest `eudaimonia-*` directory is the current fragment profile. It keeps
the previous profile's fragment layout and is a deliberate behavioural change;
older directories stay frozen as references. `profile.conf` lists the merge
order and the local version. Every fragment line carries a one-line reason. The
assembly script rejects duplicate and unlisted fragments:

```sh
newest=$(ls -d 7.2.15/configs/eudaimonia-* | sort -V | tail -n1)
./7.2.15/scripts/assemble-config.sh --profile "$newest" \
    --tree /path/to/clean-linux-7.2.15 --out /tmp/config
```

`--tree` uses the tree's `merge_config.sh` and needs a clean, already-patched
tree for a full round trip. Add `--check-ref` only when the profile must
reproduce a snapshot exactly (for example an older profile against its
reference); without `--tree`, `--check-ref` compares only fragment symbols. A
full `olddefconfig` round trip is important: removing a menu can drop options
that were only selected by it. Profiles pin any option that a removed menu used
to select; the newest one pins `CMA`, `KEXEC_FILE`, `DEBUG_FS`,
`BLK_DEV_INITRD`, `JUMP_LABEL`, and `PROC_CHILDREN` for exactly that reason.

Use a new profile directory with the next number for a further behavioural
change instead of editing the newest one in place. See the newest profile's
README.

## Bridge support

Docker/netavark needs a kernel bridge. Without it, container creation fails
with `netlink error: Not supported (os error 95)`. The maintained profiles
contain:

```
CONFIG_STP=y
CONFIG_BRIDGE=y
CONFIG_LLC=y
CONFIG_BRIDGE_NETFILTER=y
CONFIG_VETH=m
```

`CONFIG_BRIDGE=y` makes `bridge` built-in, so it is available before any module
loading.

## Realtek codec module naming

The laptop has a Realtek ALC257. Newer kernels split the old
`snd-hda-codec-realtek` module, so `modinfo snd_hda_codec_realtek` can report
"MISSING" even when analog audio is fine. The ALC257 path is provided by
`snd-hda-codec-alc269` plus `snd-hda-codec-realtek-lib`, both of which are in
the maintained profiles.

Do not hand-edit a monolithic config and expect the local version to follow.
Either rename the file to match the desired `eudaimonia-XX` suffix or pass
`--localversion -eudaimonia-XX`. For a fragment profile, edit
`PROFILE_LOCALVERSION` and the localversion fragment together.
