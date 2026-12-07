#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
VDIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
REPO=$(cd -- "$VDIR/.." && pwd)
VERSION=$(basename -- "$VDIR")
CONF="$VDIR/build.conf"

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
log() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }

[[ -f "$CONF" ]] || die "missing $CONF"
# shellcheck disable=SC1090
. "$CONF"

# An empty DEFAULT_PROFILE means "newest fragment profile". Derive it so a new
# eudaimonia-* directory becomes the default without editing build.conf.
if [[ -z "${DEFAULT_PROFILE:-}" && -z "${DEFAULT_CONFIG:-}" ]]; then
    DEFAULT_PROFILE=$(find "$VDIR/configs" -maxdepth 1 -type d -name 'eudaimonia-*' |
        sort -V | tail -n1)
    [[ -n "$DEFAULT_PROFILE" ]] || die "no eudaimonia-* profile under $VDIR/configs"
    DEFAULT_PROFILE=${DEFAULT_PROFILE#"$REPO/"}
fi

[[ "$VERSION" == "$KERNEL_VERSION" ]] || warn "directory '$VERSION' != KERNEL_VERSION '$KERNEL_VERSION'"

CONFIG_PATH=""
FRAGMENTS_DIR=""
LOCALVERSION=""
SOURCE_DIR=""
LEGION_SOURCE=""
BUILD_DIR="$REPO/.build"
JOBS="${JOBS:-$(nproc)}"
COMPILER="${COMPILER:-llvm}"
SKIP_PATCHES=0
SKIP_INSTALL=0
SKIP_ZFS=0
SKIP_LEGION=0
SKIP_INITRAMFS=0
SKIP_VERIFY=0
CLEAN=0
SET_DEFAULT=0
ZBM_DATASET=""

usage() {
    cat <<EOF
usage: $0 [options]

Build and install Linux $KERNEL_VERSION for the eudaimonia configuration.

options:
  --fragments DIR        fragment profile to assemble
                         default: ${DEFAULT_PROFILE:-<none>}
  --config PATH          monolithic kernel config to use instead
                         default: ${DEFAULT_CONFIG:-<none>}
  --localversion SUFFIX  override CONFIG_LOCALVERSION, e.g. -eudaimonia-03
  --source DIR           use an existing (already patched, unless
                         --skip-patches is given) kernel source tree
  --build-dir DIR        clone/scratch directory (default: $BUILD_DIR)
  --legion-source DIR    use an existing LenovoLegionLinux checkout
  --jobs N, -j N         build parallelism (default: nproc)
  --compiler NAME        compiler toolchain: llvm (default) or gcc
  --skip-patches         do not apply the patch series (tree must be ready)
  --skip-install         compile only; do not install anything
  --skip-zfs             do not build/install ZFS and SPL
  --skip-legion          do not build/install the legion-laptop module
  --skip-initramfs       do not run update-initramfs/mkinitcpio
  --skip-verify          do not run the post-install verifier
  --clean                run 'make clean' before building
  --set-default          after a successful build, set the ZFSBootMenu
                         default (org.zfsbootmenu:kernel) to the new kernel
  --zbm-dataset DATASET  ZFS dataset holding the boot environment
                         (default: auto-detect from /boot)
  -h, --help             show this help

The localversion comes from the fragment profile, or from the config
filename for --config, e.g. config-${KERNEL_VERSION}-eudaimonia-03 ->
-eudaimonia-03. This overrides a stale CONFIG_LOCALVERSION stored inside
the config (the historical -02 bug).

The ZFSBootMenu default is not modified unless --set-default is given. It is
then updated only after the build, install, and verifier all succeed; the
previous entry remains available as fallback.
EOF
}

need_value() {
    [[ $# -ge 2 ]] || die "$1 requires a value"
}

while (($#)); do
    case "$1" in
        --config)
            need_value "$@"; CONFIG_PATH=$2; shift 2 ;;
        --config=*) CONFIG_PATH=${1#*=}; shift ;;
        --fragments)
            need_value "$@"; FRAGMENTS_DIR=$2; shift 2 ;;
        --fragments=*) FRAGMENTS_DIR=${1#*=}; shift ;;
        --localversion)
            need_value "$@"; LOCALVERSION=$2; shift 2 ;;
        --localversion=*) LOCALVERSION=${1#*=}; shift ;;
        --source)
            need_value "$@"; SOURCE_DIR=$2; shift 2 ;;
        --source=*) SOURCE_DIR=${1#*=}; shift ;;
        --build-dir)
            need_value "$@"; BUILD_DIR=$2; shift 2 ;;
        --build-dir=*) BUILD_DIR=${1#*=}; shift ;;
        --legion-source)
            need_value "$@"; LEGION_SOURCE=$2; shift 2 ;;
        --legion-source=*) LEGION_SOURCE=${1#*=}; shift ;;
        --jobs|-j)
            need_value "$@"; JOBS=$2; shift 2 ;;
        --jobs=*) JOBS=${1#*=}; shift ;;
        --compiler)
            need_value "$@"; COMPILER=$2; shift 2 ;;
        --compiler=*) COMPILER=${1#*=}; shift ;;
        --skip-patches) SKIP_PATCHES=1; shift ;;
        --skip-install) SKIP_INSTALL=1; shift ;;
        --skip-zfs) SKIP_ZFS=1; shift ;;
        --skip-legion) SKIP_LEGION=1; shift ;;
        --skip-initramfs) SKIP_INITRAMFS=1; shift ;;
        --skip-verify) SKIP_VERIFY=1; shift ;;
        --clean) CLEAN=1; shift ;;
        --set-default) SET_DEFAULT=1; shift ;;
        --zbm-dataset)
            need_value "$@"; ZBM_DATASET=$2; shift 2 ;;
        --zbm-dataset=*) ZBM_DATASET=${1#*=}; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
done

[[ $EUID -eq 0 ]] || die "run as root: sudo $0 ..."
[[ "$JOBS" =~ ^[0-9]+$ ]] && [[ "$JOBS" -ge 1 ]] || die "invalid --jobs value: $JOBS"

if [[ -z "$CONFIG_PATH" && -z "$FRAGMENTS_DIR" ]]; then
    if [[ -n "${DEFAULT_PROFILE:-}" ]]; then
        FRAGMENTS_DIR="$REPO/$DEFAULT_PROFILE"
    elif [[ -n "${DEFAULT_CONFIG:-}" ]]; then
        CONFIG_PATH="$REPO/$DEFAULT_CONFIG"
    else
        die "no default config or fragment profile"
    fi
fi
[[ -z "$CONFIG_PATH" || -z "$FRAGMENTS_DIR" ]] \
    || die "use either --config or --fragments, not both"

if [[ -n "$FRAGMENTS_DIR" ]]; then
    [[ "$FRAGMENTS_DIR" = /* ]] || FRAGMENTS_DIR="$PWD/$FRAGMENTS_DIR"
    FRAGMENTS_DIR=$(cd -- "$FRAGMENTS_DIR" 2>/dev/null && pwd) \
        || die "fragment profile not found: $FRAGMENTS_DIR"
    [[ -f "$FRAGMENTS_DIR/profile.conf" ]] \
        || die "missing $FRAGMENTS_DIR/profile.conf"
    # shellcheck disable=SC1090
    . "$FRAGMENTS_DIR/profile.conf"
    [[ -n "${PROFILE_NAME:-}" ]] || die "$FRAGMENTS_DIR/profile.conf defines no PROFILE_NAME"
else
    if [[ "$CONFIG_PATH" != /* ]]; then
        CONFIG_PATH="$PWD/$CONFIG_PATH"
    fi
    CONFIG_DIR=$(cd -- "$(dirname -- "$CONFIG_PATH")" 2>/dev/null && pwd) \
        || die "config directory not found: $CONFIG_PATH"
    CONFIG_PATH="$CONFIG_DIR/$(basename -- "$CONFIG_PATH")"
    [[ -f "$CONFIG_PATH" ]] || die "config not found: $CONFIG_PATH"
fi

[[ "$KERNEL_PATCH" = /* ]] || KERNEL_PATCH="$REPO/$KERNEL_PATCH"
[[ "$LEGION_PATCH" = /* ]] || LEGION_PATCH="$REPO/$LEGION_PATCH"
[[ -f "$KERNEL_PATCH" ]] || die "kernel patch not found: $KERNEL_PATCH"
[[ -f "$LEGION_PATCH" ]] || die "legion patch not found: $LEGION_PATCH"

KERNEL_PATCH_LIST=("$KERNEL_PATCH")
if [[ -n "${KERNEL_EXTRA_PATCHES:-}" ]]; then
    read -r -a _extra_patches <<< "$KERNEL_EXTRA_PATCHES"
    for _patch in "${_extra_patches[@]}"; do
        [[ "$_patch" = /* ]] || _patch="$REPO/$_patch"
        [[ -f "$_patch" ]] || die "kernel patch not found: $_patch"
        KERNEL_PATCH_LIST+=("$_patch")
    done
fi

if [[ -n "$SOURCE_DIR" ]]; then
    SOURCE_DIR=$(cd -- "$SOURCE_DIR" 2>/dev/null && pwd) \
        || die "source directory not found: $SOURCE_DIR"
fi

mkdir -p "$BUILD_DIR"
BUILD_DIR=$(cd -- "$BUILD_DIR" && pwd)
[[ -n "$SOURCE_DIR" ]] || SOURCE_DIR="$BUILD_DIR/linux-$KERNEL_VERSION"

need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"; }
for cmd in make bc bison flex perl cpio zstd openssl git depmod install; do
    need_cmd "$cmd"
done

# The boot environment lives on a ZFS dataset. findmnt reports the dataset
# name (not a device) for ZFS mounts, e.g. rpool/ROOT/chimera.
detect_zbm_dataset() {
    local target src
    for target in /boot /; do
        src=$(findmnt -n -o SOURCE --target "$target" 2>/dev/null || true)
        if [[ -n "$src" ]] && zfs list -H -o name "$src" >/dev/null 2>&1; then
            printf '%s\n' "$src"
            return 0
        fi
    done
    return 1
}

if [[ $SET_DEFAULT -eq 1 ]]; then
    [[ $SKIP_INSTALL -eq 0 ]] \
        || die "--set-default cannot be combined with --skip-install"
    [[ $SKIP_INITRAMFS -eq 0 ]] \
        || warn "--set-default with --skip-initramfs; the entry needs an existing initramfs"
    need_cmd zfs
    if [[ -z "$ZBM_DATASET" ]]; then
        ZBM_DATASET=$(detect_zbm_dataset) \
            || die "cannot detect the ZFS boot dataset; pass --zbm-dataset"
    fi
    zfs list -H -o name "$ZBM_DATASET" >/dev/null 2>&1 \
        || die "not a ZFS dataset: $ZBM_DATASET"
    log "will set the ZFSBootMenu default on $ZBM_DATASET after a successful build"
fi

SED_TMPDIR=""
cleanup() {
    if [[ -n "$SED_TMPDIR" ]]; then
        rm -rf -- "$SED_TMPDIR"
    fi
    return 0
}
trap cleanup EXIT

ensure_gnu_sed() {
    if sed --version 2>/dev/null | grep -q 'GNU sed'; then
        return
    fi
    if [[ -x /usr/local/gnubin/sed ]]; then
        PATH="/usr/local/gnubin:$PATH"
        export PATH
        log "using GNU sed from /usr/local/gnubin"
        return
    fi
    if command -v gsed >/dev/null 2>&1; then
        SED_TMPDIR=$(mktemp -d)
        ln -s "$(command -v gsed)" "$SED_TMPDIR/sed"
        PATH="$SED_TMPDIR:$PATH"
        export PATH
        log "using GNU sed from gsed"
        return
    fi
    die "GNU sed is required for the kernel build; install gsed or add GNU sed to PATH"
}

ensure_gnu_sed

MAKE_ARGS=()
case "$COMPILER" in
    llvm)
        MAKE_ARGS=(LLVM=1)
        for cmd in clang ld.lld llvm-ar llvm-nm llvm-objcopy llvm-objdump llvm-readelf llvm-strip; do
            need_cmd "$cmd"
        done
        ;;
    gcc)
        MAKE_ARGS=(CC=gcc)
        need_cmd gcc
        ;;
    *)
        die "unknown compiler '$COMPILER' (use llvm or gcc)"
        ;;
esac
if [[ $SKIP_INSTALL -eq 0 ]]; then
    if ! command -v update-initramfs >/dev/null 2>&1 && ! command -v mkinitcpio >/dev/null 2>&1; then
        die "neither update-initramfs nor mkinitcpio found (use --skip-initramfs)"
    fi
fi
if [[ $SKIP_INSTALL -eq 0 && $SKIP_ZFS -eq 0 ]]; then
    need_cmd ckms
fi

if [[ -e "$SOURCE_DIR/.git" ]]; then
    log "using kernel source: $SOURCE_DIR"
else
    if [[ -d "$SOURCE_DIR" && -n "$(ls -A "$SOURCE_DIR" 2>/dev/null)" ]]; then
        die "source directory exists but is not a git tree: $SOURCE_DIR"
    fi
    log "cloning $KERNEL_GIT_URL ($KERNEL_GIT_REF)"
    git clone --depth 1 --branch "$KERNEL_GIT_REF" "$KERNEL_GIT_URL" "$SOURCE_DIR"
fi

# The build runs as root, but the source checkout may belong to the invoking
# user. Git refuses that mismatch unless the directory is explicitly trusted.
git_source() { git -c safe.directory="$SOURCE_DIR" -C "$SOURCE_DIR" "$@"; }

log "source version: $(git_source describe --tags --always 2>/dev/null || echo unknown)"

if [[ $SKIP_PATCHES -eq 0 ]]; then
    for patch in "${KERNEL_PATCH_LIST[@]}"; do
        if git_source apply --check "$patch" 2>/dev/null; then
            log "applying $patch"
            git_source apply "$patch"
        elif git_source apply --reverse --check "$patch" 2>/dev/null; then
            log "kernel patch is already applied: $patch"
        else
            die "kernel patch does not apply: $patch; prepare the tree or use --skip-patches if it is already patched"
        fi
    done
fi

if [[ -n "$FRAGMENTS_DIR" ]]; then
    log "assembling fragment profile: $PROFILE_NAME ($FRAGMENTS_DIR)"
    "$VDIR/scripts/assemble-config.sh" --profile "$FRAGMENTS_DIR" \
        --tree "$SOURCE_DIR" --out "$SOURCE_DIR/.config"
    CONFIG_SOURCE="$SOURCE_DIR/.config"
else
    log "using config: $CONFIG_PATH"
    install -m 644 "$CONFIG_PATH" "$SOURCE_DIR/.config"
    CONFIG_SOURCE="$CONFIG_PATH"
fi

stored_lv=$(sed -n 's/^CONFIG_LOCALVERSION="\(.*\)"$/\1/p' "$CONFIG_SOURCE" | head -n 1)
if [[ -n "$LOCALVERSION" ]]; then
    log "localversion from command line: $LOCALVERSION"
elif [[ -n "$FRAGMENTS_DIR" ]]; then
    if [[ -n "${PROFILE_LOCALVERSION:-}" ]]; then
        LOCALVERSION=$PROFILE_LOCALVERSION
        if [[ -n "$stored_lv" && "$stored_lv" != "$LOCALVERSION" ]]; then
            warn "fragments store CONFIG_LOCALVERSION=$stored_lv; overriding with $LOCALVERSION"
        fi
        log "localversion from fragment profile: $LOCALVERSION"
    elif [[ -n "$stored_lv" ]]; then
        LOCALVERSION=$stored_lv
        log "localversion from assembled fragments: $LOCALVERSION"
    else
        die "cannot determine localversion; pass --localversion"
    fi
else
    base=$(basename -- "$CONFIG_PATH")
    prefix="config-${KERNEL_VERSION}-eudaimonia-"
    if [[ "$base" == "$prefix"* && -n "${base#"$prefix"}" ]]; then
        LOCALVERSION="-eudaimonia-${base#"$prefix"}"
        if [[ -n "$stored_lv" && "$stored_lv" != "$LOCALVERSION" ]]; then
            warn "config stores CONFIG_LOCALVERSION=$stored_lv; overriding with $LOCALVERSION"
        fi
        log "localversion from config filename: $LOCALVERSION"
    elif [[ -n "$stored_lv" ]]; then
        LOCALVERSION=$stored_lv
        log "localversion from config: $LOCALVERSION"
    else
        die "cannot determine localversion; pass --localversion"
    fi
fi
[[ "$LOCALVERSION" == -* ]] || LOCALVERSION="-$LOCALVERSION"

"$SOURCE_DIR/scripts/config" --file "$SOURCE_DIR/.config" --set-str LOCALVERSION "$LOCALVERSION"
make -C "$SOURCE_DIR" "${MAKE_ARGS[@]}" olddefconfig
# olddefconfig only rewrites .config; kernelrelease is a no-sync-config
# target and would otherwise read the stale include/config/auto.conf.
make -C "$SOURCE_DIR" "${MAKE_ARGS[@]}" syncconfig

# kernelrelease reuses this cached file when the localversion changes.
rm -f "$SOURCE_DIR/include/config/kernel.release"

if grep -q '^CONFIG_DEBUG_INFO_BTF=y' "$SOURCE_DIR/.config"; then
    need_cmd pahole
fi

KREL=$(make -C "$SOURCE_DIR" "${MAKE_ARGS[@]}" -s kernelrelease | tail -n 1)
[[ -n "$KREL" ]] || die "make kernelrelease returned an empty release"
EXPECTED="${KERNEL_VERSION}${LOCALVERSION}"
[[ "$KREL" == "$EXPECTED" ]] || die "kernelrelease mismatch: got '$KREL', expected '$EXPECTED'"
log "kernel release: $KREL"

if [[ $CLEAN -eq 1 ]]; then
    log "cleaning build tree"
    make -C "$SOURCE_DIR" "${MAKE_ARGS[@]}" clean
fi

log "building with $JOBS jobs ($COMPILER)"
make -C "$SOURCE_DIR" "${MAKE_ARGS[@]}" -j"$JOBS"

if [[ $SKIP_INSTALL -eq 1 ]]; then
    log "skipping installation (--skip-install)"
    log "built: $KREL"
    exit 0
fi

log "installing modules"
make -C "$SOURCE_DIR" "${MAKE_ARGS[@]}" -j"$JOBS" INSTALL_MOD_STRIP=1 modules_install
log "installing kernel image"
make -C "$SOURCE_DIR" "${MAKE_ARGS[@]}" install

install -m 644 "$SOURCE_DIR/.config" "/boot/config-$KREL"
[[ -f "$SOURCE_DIR/System.map" ]] && install -m 644 "$SOURCE_DIR/System.map" "/boot/System.map-$KREL"
[[ -s "$SOURCE_DIR/arch/x86/boot/bzImage" ]] || die "missing $SOURCE_DIR/arch/x86/boot/bzImage"
install -m 644 "$SOURCE_DIR/arch/x86/boot/bzImage" "/boot/vmlinuz-$KREL"
[[ -s "/boot/vmlinuz-$KREL" ]] || die "missing /boot/vmlinuz-$KREL after install"
MODDIR="/lib/modules/$KREL"
[[ -d "$MODDIR" ]] || die "missing module tree: $MODDIR"
if [[ ! -e "$MODDIR/build" ]]; then
    ln -s "$SOURCE_DIR" "$MODDIR/build"
fi

if [[ $SKIP_ZFS -eq 0 ]]; then
    # ckms builds as the unprivileged _ckms user and signs the modules with
    # this build's key, so it must be able to read the private key. The
    # kernel generates it as 0600 root:root.
    SIGNING_KEY="$SOURCE_DIR/certs/signing_key.pem"
    if [[ -f "$SIGNING_KEY" ]]; then
        if chgrp _ckms "$SIGNING_KEY" 2>/dev/null; then
            chmod 640 "$SIGNING_KEY"
        else
            chmod 644 "$SIGNING_KEY"
        fi
    fi

    log "building/installing ZFS and SPL $ZFS_VERSION for $KREL"
    rm -f "$MODDIR"/extra/zfs.ko "$MODDIR"/extra/zfs.ko.* \
          "$MODDIR"/extra/spl.ko "$MODDIR"/extra/spl.ko.* 2>/dev/null || true

    CKMS_STATE="${CKMS_STATE:-/var/lib/ckms}"
    CKMS_ARGS=(-k "$KREL")
    [[ -n "${CKMS_STATE:-}" ]] && CKMS_ARGS+=(-s "$CKMS_STATE")
    if [[ ! -f "$CKMS_STATE/zfs/$ZFS_VERSION/ckms.ini" && -f "$VDIR/zfs/ckms.ini" ]]; then
        install -D -m 644 "$VDIR/zfs/ckms.ini" "$CKMS_STATE/zfs/$ZFS_VERSION/ckms.ini"
        warn "installed ckms.ini; the ZFS source must already exist at $CKMS_STATE/zfs/$ZFS_VERSION/source"
    fi

    if ! ckms "${CKMS_ARGS[@]}" install "zfs=$ZFS_VERSION"; then
        warn "ckms install returned an error; trying to build it first"
        if ckms "${CKMS_ARGS[@]}" build "zfs=$ZFS_VERSION"; then
            ckms "${CKMS_ARGS[@]}" install "zfs=$ZFS_VERSION" \
                || warn "ckms install still failed; checking for prebuilt modules"
        else
            warn "ckms build failed; checking for prebuilt modules"
        fi
    fi

    for m in zfs spl; do
        if ! modinfo -k "$KREL" -F vermagic "$m" >/dev/null 2>&1; then
            src=$(find "$CKMS_STATE/zfs/$ZFS_VERSION/$KREL" -type f -name "$m.ko" 2>/dev/null | head -n 1 || true)
            [[ -n "$src" ]] || die "ZFS module '$m' was not installed and no prebuilt $m.ko exists for $KREL"
            install -d "$MODDIR/extra"
            zstd -q -f -19 "$src" -o "$MODDIR/extra/$m.ko.zst"
            log "installed $m.ko.zst from ckms build output"
        fi
    done
    depmod -a "$KREL"
fi

if [[ $SKIP_LEGION -eq 0 ]]; then
    if [[ -n "$LEGION_SOURCE" ]]; then
        LEGION_SRC=$(cd -- "$LEGION_SOURCE" 2>/dev/null && pwd) \
            || die "legion source not found: $LEGION_SOURCE"
        log "using legion source: $LEGION_SRC"
    else
        LEGION_SRC="$BUILD_DIR/LenovoLegionLinux"
        if [[ ! -d "$LEGION_SRC/.git" ]]; then
            log "cloning $LEGION_GIT_URL"
            git clone "$LEGION_GIT_URL" "$LEGION_SRC"
        fi
        git -c safe.directory="$LEGION_SRC" -C "$LEGION_SRC" fetch --all --tags
        git -c safe.directory="$LEGION_SRC" -C "$LEGION_SRC" checkout --detach "$LEGION_GIT_REF"
    fi

    if git -c safe.directory="$LEGION_SRC" -C "$LEGION_SRC" apply --check "$LEGION_PATCH" 2>/dev/null; then
        git -c safe.directory="$LEGION_SRC" -C "$LEGION_SRC" apply "$LEGION_PATCH"
    elif git -c safe.directory="$LEGION_SRC" -C "$LEGION_SRC" apply --reverse --check "$LEGION_PATCH" 2>/dev/null; then
        log "legion patch is already applied"
    else
        die "legion patch does not apply to $LEGION_SRC"
    fi

    log "building legion-laptop for $KREL"
    make -C "$LEGION_SRC/kernel_module" "${MAKE_ARGS[@]}" KERNELVERSION="$KREL" -j"$JOBS"
    install -D -m 644 "$LEGION_SRC/kernel_module/legion-laptop.ko" "$MODDIR/extra/legion-laptop.ko"
    if [[ -x "$SOURCE_DIR/scripts/sign-file" && -f "$SOURCE_DIR/certs/signing_key.pem" && -f "$SOURCE_DIR/certs/signing_key.x509" ]]; then
        log "signing legion-laptop"
        "$SOURCE_DIR/scripts/sign-file" sha512 \
            "$SOURCE_DIR/certs/signing_key.pem" \
            "$SOURCE_DIR/certs/signing_key.x509" \
            "$MODDIR/extra/legion-laptop.ko"
    fi
    depmod -a "$KREL"
fi

if [[ $SKIP_INITRAMFS -eq 0 ]]; then
    log "updating initramfs for $KREL"
    if command -v update-initramfs >/dev/null 2>&1; then
        update-initramfs -u -k "$KREL"
    elif command -v mkinitcpio >/dev/null 2>&1; then
        mkinitcpio -k "$KREL" -g "/boot/initrd.img-$KREL"
    else
        die "no initramfs tool found (use --skip-initramfs)"
    fi
fi

if [[ $SKIP_VERIFY -eq 0 ]]; then
    VERIFY_ARGS=(--krel "$KREL")
    [[ $SKIP_ZFS -eq 1 ]] && VERIFY_ARGS+=(--skip-zfs)
    [[ $SKIP_LEGION -eq 1 ]] && VERIFY_ARGS+=(--skip-legion)
    [[ $SKIP_INITRAMFS -eq 1 ]] && VERIFY_ARGS+=(--skip-initramfs)
    "$VDIR/scripts/verify.sh" "${VERIFY_ARGS[@]}"
fi

if [[ $SET_DEFAULT -eq 1 ]]; then
    ZBM_ENTRY="vmlinuz-$KREL\$"
    log "setting ZFSBootMenu default on $ZBM_DATASET: $ZBM_ENTRY"
    zfs set "org.zfsbootmenu:kernel=$ZBM_ENTRY" "$ZBM_DATASET"
    ZBM_ACTUAL=$(zfs get -H -o value org.zfsbootmenu:kernel "$ZBM_DATASET")
    [[ "$ZBM_ACTUAL" == "$ZBM_ENTRY" ]] \
        || die "ZFSBootMenu default did not update: got '$ZBM_ACTUAL', expected '$ZBM_ENTRY'"
    log "ZFSBootMenu default is now $ZBM_ACTUAL"
fi

if [[ $SET_DEFAULT -eq 1 ]]; then
    cat <<EOF

Built and installed: $KREL
ZFSBootMenu default: $ZBM_ENTRY on $ZBM_DATASET

Reboot to test it. The previous default remains available as fallback. On
dinit systems use dinitctl, not systemctl.
EOF
else
    cat <<EOF

Built and installed: $KREL

The ZFSBootMenu default was NOT changed. Test this entry explicitly and keep
the known-good kernel as fallback. On dinit systems use dinitctl, not systemctl.
EOF
fi
