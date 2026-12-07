#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
VDIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
REPO=$(cd -- "$VDIR/.." && pwd)
CONF="$VDIR/build.conf"

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
pass() { printf '  ok   %s\n' "$*"; OK=$((OK + 1)); }
bad() { printf '  FAIL %s\n' "$*"; FAIL=$((FAIL + 1)); }
note() { printf '  warn %s\n' "$*"; WARN=$((WARN + 1)); }

[[ -f "$CONF" ]] || die "missing $CONF"
# shellcheck disable=SC1090
. "$CONF"

KREL=""
SKIP_ZFS=0
SKIP_LEGION=0
SKIP_INITRAMFS=0

usage() {
    cat <<EOF
usage: $0 [--krel RELEASE] [--skip-zfs] [--skip-legion] [--skip-initramfs]

Verify the installed $KERNEL_VERSION kernel, modules, ZFS/SPL, legion-laptop,
initramfs and key config options. Without --krel the running kernel is used.

This script only reads the system. It exits non-zero if a hard check fails.
EOF
}

need_value() {
    [[ $# -ge 2 ]] || die "$1 requires a value"
}

while (($#)); do
    case "$1" in
        --krel)
            need_value "$@"; KREL=$2; shift 2 ;;
        --krel=*) KREL=${1#*=}; shift ;;
        --skip-zfs) SKIP_ZFS=1; shift ;;
        --skip-legion) SKIP_LEGION=1; shift ;;
        --skip-initramfs) SKIP_INITRAMFS=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

[[ -n "$KREL" ]] || KREL=$(uname -r)
[[ -n "$KREL" ]] || die "cannot determine kernel release"
MODDIR="/lib/modules/$KREL"
CONFIG="/boot/config-$KREL"

OK=0
FAIL=0
WARN=0

printf 'verifying %s\n' "$KREL"

check_file() {
    if [[ -s "$1" ]]; then
        pass "$1"
    else
        bad "missing or empty: $1"
    fi
}

config_is() {
    local sym=$1 want=$2
    if grep -q "^${sym}=${want}$" "$CONFIG" 2>/dev/null; then
        pass "config $sym=$want"
    else
        bad "config $sym is not '$want'"
    fi
}

config_not() {
    local sym=$1
    if grep -q "^${sym}[= ]" "$CONFIG" 2>/dev/null; then
        bad "config $sym is enabled (expected absent)"
    else
        pass "config $sym absent"
    fi
}

check_module() {
    local m=$1 v k
    v=$(modinfo -k "$KREL" -F vermagic "$m" 2>/dev/null || true)
    if [[ "$v" == "$KREL" || "$v" == "$KREL "* ]]; then
        pass "module $m vermagic: $v"
    else
        bad "module $m missing or wrong vermagic: ${v:-<none>}"
    fi
    k=$(modinfo -k "$KREL" -F sig_key "$m" 2>/dev/null || true)
    if [[ -n "$k" ]]; then
        pass "module $m signed: $k"
    else
        note "module $m is not signed"
    fi
}

check_file "/boot/vmlinuz-$KREL"
check_file "/boot/System.map-$KREL"
check_file "$CONFIG"
if [[ $SKIP_INITRAMFS -eq 0 ]]; then
    check_file "/boot/initrd.img-$KREL"
fi

if [[ -f "$CONFIG" ]]; then
    lv=$(sed -n 's/^CONFIG_LOCALVERSION="\(.*\)"$/\1/p' "$CONFIG" | head -n 1)
    if [[ "${KERNEL_VERSION}${lv}" == "$KREL" ]]; then
        pass "config localversion matches release (${KERNEL_VERSION}${lv})"
    else
        bad "config localversion mismatch: ${KERNEL_VERSION}${lv} != $KREL"
    fi

    config_is CONFIG_SCHED_BORE y
    config_is CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3 y
    config_is CONFIG_MODULE_SIG y
    config_is CONFIG_MODULE_SIG_ALL y
    config_is CONFIG_MODULE_COMPRESS_ZSTD y
    config_is CONFIG_DRM_AMD_DC y
    config_is CONFIG_AMD_IOMMU y
    config_is CONFIG_X86_AMD_PSTATE y
    config_is CONFIG_DRM_AMDGPU m
    config_is CONFIG_MT7921E m
    config_is CONFIG_R8169 m
    config_is CONFIG_SND_HDA_INTEL m
    config_is CONFIG_NVME_CORE y
    config_is CONFIG_PSTORE y
    config_not CONFIG_MODULE_SIG_FORCE

    if [[ "$KREL" == *-eudaimonia-01* || "$KREL" == *-eudaimonia-04* || "$KREL" == *-eudaimonia-05* || "$KREL" == *-eudaimonia-06* || "$KREL" == *-eudaimonia-07* || "$KREL" == *-eudaimonia-08* || "$KREL" == *-eudaimonia-09* || "$KREL" == *-eudaimonia-10* || "$KREL" == *-eudaimonia-11* || "$KREL" == *-eudaimonia-12* ]]; then
        config_is CONFIG_BRIDGE y
        config_is CONFIG_BRIDGE_NETFILTER y
        config_is CONFIG_VETH m
    fi

    if [[ "$KREL" == *-eudaimonia-03* ]]; then
        config_is CONFIG_TCP_CONG_BBR3 m
        config_not CONFIG_BT
        config_not CONFIG_SND_HDA_CODEC_HDMI
        config_not CONFIG_DRM_AMD_DC_HDCP
        config_not CONFIG_DEBUG_INFO_BTF
    fi

    if [[ "$KREL" == *-eudaimonia-04* ]]; then
        config_is CONFIG_TCP_CONG_BBR3 m
        config_not CONFIG_BT
        config_not CONFIG_SND_HDA_CODEC_HDMI
        config_not CONFIG_DRM_PANIC
    fi

    if [[ "$KREL" == *-eudaimonia-05* ]]; then
        config_is CONFIG_TCP_CONG_BBR3 m
        config_not CONFIG_BT
        config_not CONFIG_SND_HDA_CODEC_HDMI
        config_not CONFIG_DRM_PANIC
        config_is CONFIG_INTEL_RAPL m
        config_not CONFIG_CPU_SUP_INTEL
        config_not CONFIG_NUMA
        config_not CONFIG_HIBERNATION
        config_not CONFIG_HSA_AMD
        config_is CONFIG_KEXEC y
        config_is CONFIG_KEXEC_FILE y
        config_is CONFIG_DEBUG_INFO_BTF y
        config_is CONFIG_AMD_MEM_ENCRYPT y
        config_is CONFIG_KVM_AMD m
        config_is CONFIG_FONT_TER16x32 y
    fi

    if [[ "$KREL" == *-eudaimonia-06* || "$KREL" == *-eudaimonia-07* || "$KREL" == *-eudaimonia-08* || "$KREL" == *-eudaimonia-09* || "$KREL" == *-eudaimonia-10* || "$KREL" == *-eudaimonia-11* || "$KREL" == *-eudaimonia-12* ]]; then
        config_is CONFIG_TCP_CONG_BBR3 y
        config_not CONFIG_TCP_CONG_BBR
        config_is CONFIG_DEFAULT_BBR3 y
        config_is CONFIG_DEFAULT_TCP_CONG '"bbr3"'
        config_is CONFIG_DEFAULT_FQ y
        config_is CONFIG_DEFAULT_NET_SCH '"fq"'
        config_is CONFIG_NET_SCH_FQ y
        config_is CONFIG_CPU_IDLE_GOV_TEO y
        config_not CONFIG_CPU_IDLE_GOV_MENU
        config_not CONFIG_CPU_IDLE_GOV_LADDER
        config_is CONFIG_CPU_FREQ_GOV_PERFORMANCE y
        config_is CONFIG_CPU_FREQ_GOV_SCHEDUTIL y
        config_not CONFIG_CPU_FREQ_GOV_ONDEMAND
        config_not CONFIG_THERMAL_GOV_POWER_ALLOCATOR
        config_is CONFIG_FTRACE y
        config_is CONFIG_FUNCTION_TRACER y
        config_is CONFIG_KPROBE_EVENTS y
        config_is CONFIG_UPROBE_EVENTS y
        config_is CONFIG_BPF_EVENTS y
        if [[ "$KREL" == *-eudaimonia-11* ]]; then
            config_not CONFIG_DEBUG_INFO_BTF
        else
            config_is CONFIG_DEBUG_INFO_BTF y
        fi
        config_not CONFIG_AUDIT
        config_not CONFIG_WATCHDOG
        config_not CONFIG_LOCKUP_DETECTOR
        config_not CONFIG_DETECT_HUNG_TASK
        config_not CONFIG_HYPERVISOR_GUEST
        config_not CONFIG_KVM_GUEST
        config_not CONFIG_KVM_XEN
        config_not CONFIG_SERIAL_8250
        config_not CONFIG_CONFIGFS_FS
        config_not CONFIG_CUSE
        config_not CONFIG_AUTOFS_FS
        config_not CONFIG_ISO9660_FS
        config_not CONFIG_UDF_FS
        config_not CONFIG_QUOTA
        config_not CONFIG_TMPFS_QUOTA
        config_not CONFIG_CGROUP_RDMA
        config_not CONFIG_CGROUP_DMEM
        config_not CONFIG_CGROUP_HUGETLB
        config_not CONFIG_CGROUP_MISC
        config_not CONFIG_CGROUP_PERF
        config_not CONFIG_MODULE_FORCE_LOAD
        config_not CONFIG_MODULE_FORCE_UNLOAD
        config_not CONFIG_MODULE_DEBUGFS
        config_not CONFIG_RANDOMIZE_KSTACK_OFFSET
        config_not CONFIG_SHUFFLE_PAGE_ALLOCATOR
        config_not CONFIG_X86_CHECK_BIOS_CORRUPTION
        config_not CONFIG_BOOT_PRINTK_DELAY
        config_not CONFIG_PRINTK_INDEX
        config_not CONFIG_RCU_DOUBLE_CHECK_CB_TIME
        config_not CONFIG_ACPI_TAD
        config_not CONFIG_INPUT_PCSPKR
        config_not CONFIG_SERIO_RAW
        config_not CONFIG_DRM_AMD_ISP
        config_not CONFIG_VFIO_DEBUGFS
        config_not CONFIG_SCSI_LOWLEVEL
        config_not CONFIG_SCSI_VIRTIO
        config_not CONFIG_VIRTIO_BLK
        config_not CONFIG_VIRTIO_PCI
        config_not CONFIG_VIRTIO_FS
        config_not CONFIG_VIRTIO_CONSOLE
        config_not CONFIG_USB4_CONFIGFS
        config_is CONFIG_BINFMT_MISC y
        config_is CONFIG_MD y
        if [[ "$KREL" == *-eudaimonia-11* || "$KREL" == *-eudaimonia-12* ]]; then
            config_not CONFIG_BLK_DEV_DM
        else
            config_is CONFIG_BLK_DEV_DM m
        fi
        config_is CONFIG_BLK_DEV_SD y
        config_is CONFIG_EXT4_FS y
        config_is CONFIG_BTRFS_FS m
        config_is CONFIG_EXFAT_FS m
        config_is CONFIG_NLS_UTF8 m
        config_is CONFIG_VFAT_FS m
        config_is CONFIG_FAT_FS m
        config_is CONFIG_USB_SERIAL m
        config_is CONFIG_USB_SERIAL_GENERIC y
        config_is CONFIG_VHOST_VSOCK m
        config_is CONFIG_VSOCKETS m
        config_is CONFIG_USB4 m
        config_is CONFIG_TYPEC m
        config_is CONFIG_UCSI_ACPI m
    fi

    if [[ "$KREL" == *-eudaimonia-09* || "$KREL" == *-eudaimonia-10* || "$KREL" == *-eudaimonia-11* || "$KREL" == *-eudaimonia-12* ]]; then
        # Touchpad and HID input path.
        config_is CONFIG_I2C_DESIGNWARE_PLATFORM y
        config_is CONFIG_I2C_HID m
        config_is CONFIG_I2C_HID_ACPI m
        config_is CONFIG_HID_MULTITOUCH m
        config_is CONFIG_HID_BPF y

        # Governor/EPP default and the dependencies that must not be lost.
        config_is CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL y
        config_is CONFIG_CPU_FREQ_GOV_PERFORMANCE y
        config_is CONFIG_CMA y
        config_is CONFIG_KEXEC_FILE y
        config_is CONFIG_KEXEC_SIG y
        config_is CONFIG_DEBUG_FS y
        config_is CONFIG_IOSF_MBI m
        config_is CONFIG_BLK_DEV_INITRD y
        config_is CONFIG_JUMP_LABEL y
        config_is CONFIG_PROC_CHILDREN y

        # Dead code and runtime overhead removed in -09.
        config_not CONFIG_X86_FRED
        config_not CONFIG_PERF_EVENTS_AMD_BRS
        config_not CONFIG_X86_CPA_STATISTICS
        config_not CONFIG_ACPI_DPTF
        config_not CONFIG_AMD_HFI
        config_not CONFIG_CHROME_PLATFORMS
        config_not CONFIG_MELLANOX_PLATFORM
        config_not CONFIG_X86_PLATFORM_DRIVERS_DELL
        config_not CONFIG_X86_PLATFORM_DRIVERS_HP
        config_not CONFIG_X86_PLATFORM_DRIVERS_UNIWILL
        config_not CONFIG_GOOGLE_FIRMWARE
        config_not CONFIG_OVMF_DEBUG_LOG
        config_not CONFIG_IOMMU_PT_VTDSS
        config_not CONFIG_PCI_NPEM
        config_not CONFIG_HOTPLUG_PCI_CPCI
        config_not CONFIG_HOTPLUG_PCI_SHPC
        config_not CONFIG_PVPANIC
        config_not CONFIG_SERIAL_NONSTANDARD
        config_not CONFIG_NVRAM
        config_not CONFIG_ANDROID_BINDER_IPC
        config_not CONFIG_DAX
        config_not CONFIG_DMADEVICES
        config_not CONFIG_DW_DMAC_PCI
        config_not CONFIG_ASYNC_TX_DMA
        config_not CONFIG_RC_CORE
        config_not CONFIG_BPF_LIRC_MODE2
        config_not CONFIG_LIRC
        config_not CONFIG_MEDIA_CEC_SUPPORT
        config_not CONFIG_STAGING
        config_not CONFIG_STAGING_MEDIA
        config_not CONFIG_AGP
        config_not CONFIG_DRM_LOAD_EDID_FIRMWARE
        config_not CONFIG_DRM_DISPLAY_DP_AUX_CEC
        config_not CONFIG_DRM_DISPLAY_DP_AUX_CHARDEV
        config_not CONFIG_FB_VESA
        config_not CONFIG_FRAMEBUFFER_CONSOLE_ROTATION
        config_not CONFIG_TRACE_GPU_MEM
        config_not CONFIG_DRM_ACCEL
        config_not CONFIG_DMABUF_HEAPS_SYSTEM_CC_SHARED
        config_not CONFIG_INPUT_TABLET
        config_not CONFIG_INPUT_TOUCHSCREEN
        config_not CONFIG_USB_HIDDEV
        config_not CONFIG_BLK_DEV_INTEGRITY
        config_not CONFIG_BLK_DEV_ZONED
        config_not CONFIG_BLK_SED_OPAL
        config_not CONFIG_BLK_INLINE_ENCRYPTION
        config_not CONFIG_BLK_ERROR_INJECTION
        config_not CONFIG_PARTITION_ADVANCED
        config_not CONFIG_FUSION
        config_not CONFIG_NET_FC
        config_not CONFIG_NET_TULIP
        config_not CONFIG_KEXEC_HANDOVER
        config_not CONFIG_LIVEUPDATE
        if [[ "$KREL" == *-eudaimonia-10* || "$KREL" == *-eudaimonia-11* || "$KREL" == *-eudaimonia-12* ]]; then
            config_is CONFIG_VIRT_CPU_ACCOUNTING_GEN y
            config_is CONFIG_NO_HZ_FULL y
            config_not CONFIG_NO_HZ_IDLE
            config_is CONFIG_RCU_NOCB_CPU y
            config_is CONFIG_CONTEXT_TRACKING_USER y
        else
            config_not CONFIG_VIRT_CPU_ACCOUNTING_GEN
        fi
        config_not CONFIG_IRQ_TIME_ACCOUNTING
        config_not CONFIG_BSD_PROCESS_ACCT
        config_not CONFIG_CHECKPOINT_RESTORE
        config_not CONFIG_RELAY
        config_not CONFIG_BOOT_CONFIG
        config_not CONFIG_LOCK_EVENT_COUNTS
        config_not CONFIG_BPF_KPROBE_OVERRIDE
        config_not CONFIG_DEBUG_BUGVERBOSE_DETAILED
        config_not CONFIG_EARLY_PRINTK_DBGP
        config_not CONFIG_EARLY_PRINTK_USB_XDBC
        config_not CONFIG_DEBUG_BOOT_PARAMS
        config_not CONFIG_FUNCTION_ERROR_INJECTION
        config_not CONFIG_MEMTEST
        config_not CONFIG_CPU_FREQ_STAT
        config_not CONFIG_IDLE_INJECT
        config_not CONFIG_SOC_TI
        config_not CONFIG_EXTCON
        config_not CONFIG_MEMORY
        config_not CONFIG_PWM
        config_not CONFIG_RESET_CONTROLLER
        config_not CONFIG_GENERIC_PHY
        config_not CONFIG_MUX_CORE
        config_not CONFIG_INTERCONNECT
        config_not CONFIG_HTE
        config_not CONFIG_HWSPINLOCK
    fi

    if [[ "$KREL" == *-eudaimonia-11* || "$KREL" == *-eudaimonia-12* ]]; then
        # Dead code and feature stacks removed in -11 and kept out in -12.
        config_not CONFIG_TCG_TPM
        config_not CONFIG_TCG_TIS
        config_not CONFIG_TCG_CRB
        config_not CONFIG_TCG_TPM2_HMAC
        config_not CONFIG_BLK_DEV_DM
        config_not CONFIG_DM_UEVENT
        config_not CONFIG_DAMON
        config_not CONFIG_PAGE_REPORTING
        config_not CONFIG_EDAC
        config_not CONFIG_INET_PSP
        config_not CONFIG_TCP_AO
        config_not CONFIG_TCP_MD5SIG
        config_not CONFIG_IPV6_SEG6_HMAC
        config_not CONFIG_DCB
        config_not CONFIG_MPLS
        config_not CONFIG_NET_SWITCHDEV
        config_not CONFIG_MCTP
        config_not CONFIG_NETKIT
        config_not CONFIG_VMGENID
        config_not CONFIG_MOUSE_PS2
        config_not CONFIG_XZ_DEC_POWERPC
        config_not CONFIG_XZ_DEC_ARM
        config_not CONFIG_XZ_DEC_ARMTHUMB
        config_not CONFIG_XZ_DEC_ARM64
        config_not CONFIG_XZ_DEC_SPARC
        config_not CONFIG_XZ_DEC_RISCV
        config_not CONFIG_XZ_DEC_MICROLZMA

        # Things that must survive the removals.
        config_is CONFIG_XZ_DEC_X86 y
        config_is CONFIG_SERIO_I8042 y
        config_is CONFIG_KEYBOARD_ATKBD y
        config_is CONFIG_SECURITYFS y
        config_is CONFIG_HID_BPF y
    fi

    if [[ "$KREL" == *-eudaimonia-11* ]]; then
        # -11 deliberately built without BTF.
        config_not CONFIG_DEBUG_INFO_BTF
        config_not CONFIG_DEBUG_INFO_BTF_MODULES
    fi

    if [[ "$KREL" == *-eudaimonia-12* ]]; then
        # BTF and sched_ext restored in -12.
        config_is CONFIG_DEBUG_INFO_BTF y
        config_is CONFIG_DEBUG_INFO_BTF_MODULES y
        config_is CONFIG_SCHED_CLASS_EXT y
        config_is CONFIG_EXT_GROUP_SCHED y
        config_is CONFIG_EXT_SUB_SCHED y
        config_is CONFIG_IO_URING_BPF_OPS y
        config_is CONFIG_NET_SCH_BPF y
        config_is CONFIG_FUNCTION_TRACE_ARGS y
        config_is CONFIG_PROBE_EVENTS_BTF_ARGS y
        config_is CONFIG_DEBUG_INFO_DWARF5 y
    fi

    if [[ "$KREL" != *-eudaimonia-01* && "$KREL" != *-eudaimonia-03* && "$KREL" != *-eudaimonia-04* && "$KREL" != *-eudaimonia-05* && "$KREL" != *-eudaimonia-06* && "$KREL" != *-eudaimonia-07* && "$KREL" != *-eudaimonia-08* && "$KREL" != *-eudaimonia-09* && "$KREL" != *-eudaimonia-10* && "$KREL" != *-eudaimonia-11* && "$KREL" != *-eudaimonia-12* ]]; then
        note "profile-specific checks skipped for $KREL"
    fi
fi

if [[ -d "$MODDIR" ]]; then
    pass "$MODDIR"
    if [[ -f "$MODDIR/modules.dep" ]]; then
        pass "$MODDIR/modules.dep"
        if [[ $SKIP_ZFS -eq 0 ]] && ! grep -qE 'extra/zfs\.ko[^:]*:.*extra/spl\.ko' "$MODDIR/modules.dep"; then
            bad "modules.dep lacks zfs -> spl dependency"
        fi
    else
        bad "missing $MODDIR/modules.dep"
    fi

    if [[ "$KREL" == *-eudaimonia-01* || "$KREL" == *-eudaimonia-04* || "$KREL" == *-eudaimonia-05* || "$KREL" == *-eudaimonia-06* || "$KREL" == *-eudaimonia-07* || "$KREL" == *-eudaimonia-08* || "$KREL" == *-eudaimonia-09* || "$KREL" == *-eudaimonia-10* || "$KREL" == *-eudaimonia-11* || "$KREL" == *-eudaimonia-12* ]]; then
        if grep -qE '(^|/)bridge\.ko$' "$MODDIR/modules.builtin"; then
            pass "bridge is built in"
        else
            bad "bridge is not built in"
        fi
    fi
else
    bad "missing module tree: $MODDIR"
fi

if [[ $SKIP_ZFS -eq 0 ]]; then
    check_module zfs
    check_module spl
fi
if [[ $SKIP_LEGION -eq 0 ]]; then
    check_module legion-laptop
fi
if [[ "$KREL" == *-eudaimonia-01* || "$KREL" == *-eudaimonia-04* || "$KREL" == *-eudaimonia-05* || "$KREL" == *-eudaimonia-06* || "$KREL" == *-eudaimonia-07* || "$KREL" == *-eudaimonia-08* || "$KREL" == *-eudaimonia-09* || "$KREL" == *-eudaimonia-10* || "$KREL" == *-eudaimonia-11* || "$KREL" == *-eudaimonia-12* ]]; then
    check_module snd-hda-codec-alc269
    check_module snd-hda-codec-realtek-lib
fi
if [[ "$KREL" == *-eudaimonia-03* || "$KREL" == *-eudaimonia-04* || "$KREL" == *-eudaimonia-05* ]]; then
    check_module tcp_bbr3
fi

if [[ $SKIP_INITRAMFS -eq 0 && -s "/boot/initrd.img-$KREL" ]]; then
    if command -v lsinitramfs >/dev/null 2>&1; then
        LIST=$(lsinitramfs "/boot/initrd.img-$KREL" 2>/dev/null || true)
        if [[ -z "$LIST" ]]; then
            bad "lsinitramfs could not read /boot/initrd.img-$KREL"
        else
            if [[ $SKIP_ZFS -eq 0 ]]; then
                for pat in 'zfs\.ko' 'spl\.ko' 'scripts/local-top/zfs' 'conf/conf.d/zfs'; do
                    if grep -Eq "$pat" <<<"$LIST"; then
                        pass "initramfs contains $pat"
                    else
                        bad "initramfs lacks $pat"
                    fi
                done
                for pat in '(^|/)(zfs|zpool|mount\.zfs)$'; do
                    if grep -Eq "$pat" <<<"$LIST"; then
                        pass "initramfs contains ZFS userspace tools"
                    else
                        bad "initramfs lacks ZFS userspace tools"
                    fi
                done
            fi
        fi
    else
        note "lsinitramfs not found; skipping initramfs content checks"
    fi
fi

printf '\n%d passed, %d failed, %d warnings\n' "$OK" "$FAIL" "$WARN"
[[ $FAIL -eq 0 ]]
