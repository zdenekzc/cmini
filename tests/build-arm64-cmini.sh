#!/bin/sh
# build-arm64-cmini.sh - build ToaruOS for ARM64 (aarch64) with TinyCC and start a
# visible QEMU (GTK window):
#   - kernel + bootstub of ToaruOS 2.3.2 (57 + 3 .c) compiled by the cross TinyCC
#     aarch64-toaru-tcc (toaru-compile/build-kernel-arm64.sh; GNU as/ld for the .S
#     files and the link, because TinyCC's arm64 assembler/linker has no system
#     registers, tlbi/dc and linker scripts)
#   - the ramdisk of the release aarch64-virt.zip + payload built with
#     cmini-translate.bin -> C -> TinyCC: tiny-ide, mini-commander, examples in
#     /extras/build-examples.sh, guest tcc (/extras/tcc/bin/tcc), /extras/cmini-toaru
#     (cmini.bin driver: cmini-translate + TinyCC, cmini-translate.bin, include,
#     cminirt.o), /extras/cmini-src, /extras/cstencils, sources of tiny-ide and
#     mini-commander, build-new-*.sh; /bin links cmini, mc, tiny-ide, tcc (mkarm64.sh)
#   - QEMU aarch64 with the kernel/bootstub built here and that ramdisk
#
#   sh tests/build-arm64-cmini.sh
#   START=headless TOARU_GUI=0 sh tests/build-arm64-cmini.sh    # no window (serial log)
#
# Everything is created in _build/:
#   _build/toaru-kernel-arm64/{misaka-kernel,bootstub}
#   _build/ramdisk-a64.tgz      (release ramdisk + /extras: tiny-ide, mc, tcc, examples)
#   _build/toaru-arm64-cmini-vm/ qemu.pid, qemu.log, ttyS0.log
#
# Needs: qemu-system-aarch64, unzip, python3, aarch64-linux-gnu-{as,ld,nm},
# gcc (the cross TinyCC build), _import/toaruos-src and _import/download/
# {aarch64-virt.zip,tinycc} (seeded from /abc/tiny/_import/download when present).
# START=live (default) needs DISPLAY or WAYLAND_DISPLAY; TOARU_DISPLAY overrides gtk.
set -e

TOP=$(cd "$(dirname "$0")/.." && pwd)
cd "$TOP" || exit 2
B=$TOP/_build
WORK=${WORK:-$B/toaru-arm64-cmini-vm}
START=${START:-live}
TOARU_GUI=${TOARU_GUI:-1}
export WORK START TOARU_GUI

say() { echo "== $*"; }
die() { echo "build-arm64-cmini.sh: $*" >&2; exit 2; }

# ---- 1. downloaded inputs (not in git) ----
mkdir -p "$TOP/_import/download"
if [ ! -d "$TOP/_import/toaruos-src" ]; then
   if [ -d /abc/tiny/_import/download/toaruos-src ]; then
      say "copying ToaruOS 2.3.2 sources from /abc/tiny/_import/download/toaruos-src"
      cp -a /abc/tiny/_import/download/toaruos-src "$TOP/_import/toaruos-src"
   else
      die "missing _import/toaruos-src (the ToaruOS 2.3.2 sources)"
   fi
fi
if [ ! -f "$TOP/_import/download/aarch64-virt.zip" ]; then
   if [ -f /abc/tiny/_import/download/aarch64-virt.zip ]; then
      say "copying aarch64-virt.zip from /abc/tiny/_import/download"
      cp /abc/tiny/_import/download/aarch64-virt.zip "$TOP/_import/download/aarch64-virt.zip"
   elif command -v curl > /dev/null 2>&1; then
      say "downloading ToaruOS 2.3.2 aarch64-virt.zip"
      curl -fL --retry 2 -o "$TOP/_import/download/aarch64-virt.zip.part" \
         https://github.com/klange/toaruos/releases/download/v2.3.2/aarch64-virt.zip &&
         mv "$TOP/_import/download/aarch64-virt.zip.part" "$TOP/_import/download/aarch64-virt.zip" ||
         die "aarch64-virt.zip download failed"
   else
      die "missing _import/download/aarch64-virt.zip (ToaruOS 2.3.2 ARM64 release)"
   fi
fi
if [ ! -f "$TOP/_import/download/aarch64-virt/ramdisk.igz" ]; then
   say "unpacking aarch64-virt.zip"
   unzip -oq "$TOP/_import/download/aarch64-virt.zip" -d "$TOP/_import/download/aarch64-virt" ||
      die "unzip aarch64-virt.zip"
fi
if [ ! -d "$TOP/_import/download/tinycc" ]; then
   if [ -d /abc/tiny/_import/download/tinycc ]; then
      say "copying the TinyCC clone from /abc/tiny/_import/download/tinycc"
      cp -a /abc/tiny/_import/download/tinycc "$TOP/_import/download/tinycc"
   fi
fi

# ---- 2. cmini, cmini-translate.bin and the cross TinyCC for aarch64 ----
say "building cmini, cmini-translate.bin and the cross TinyCC for aarch64"
make -s
make -s -C cmini cmini-translate.bin
if [ ! -x "$B/tcc-aarch64/bin/aarch64-toaru-tcc" ] ||
   [ ! -f "$B/tcc-aarch64/tcc-guest-aarch64" ] ||
   [ ! -f "$B/tcc-aarch64/lib/libtcc1.a" ]; then
   sh "$TOP/toaruos-tools/mktcc-aarch64.sh"
fi

# ---- 3. the kernel and bootstub compiled by TinyCC ----
say "building the aarch64 kernel and bootstub by TinyCC (toaru-compile/build-kernel-arm64.sh)"
sh "$TOP/toaru-compile/build-kernel-arm64.sh"
KERNEL=${KERNEL:-$B/toaru-kernel-arm64/misaka-kernel}
BOOTSTUB=${BOOTSTUB:-$B/toaru-kernel-arm64/bootstub}
[ -f "$KERNEL" ] || die "missing $KERNEL"
[ -f "$BOOTSTUB" ] || die "missing $BOOTSTUB"

# ---- 4. the ramdisk: release rootfs + cmini-translate -> C -> TinyCC payload ----
say "building the ARM64 payload (cmini-translate + TinyCC: tiny-ide, mini-commander, examples, guest tcc)"
sh "$TOP/toaruos-tools/mkarm64.sh"
RAMDISK=${RAMDISK:-$B/ramdisk-a64.tgz}
[ -f "$RAMDISK" ] || die "missing $RAMDISK"

# ---- 5. visible (or headless) QEMU aarch64 ----
command -v qemu-system-aarch64 > /dev/null 2>&1 || die "missing qemu-system-aarch64"
if [ "$START" = live ] && [ "$TOARU_GUI" != 0 ] &&
   [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
   die "START=live needs a display (DISPLAY / WAYLAND_DISPLAY); for no window use START=headless TOARU_GUI=0"
fi

mkdir -p "$WORK"
# stop an older VM started by this script (same working directory)
if [ -f "$WORK/qemu.pid" ]; then
   p=$(cat "$WORK/qemu.pid" 2>/dev/null || true)
   if [ -n "$p" ] && [ -r "/proc/$p/cmdline" ] &&
      tr '\0' ' ' < "/proc/$p/cmdline" | grep -q "qemu-system-aarch64.*$WORK"; then
      say "stopping previous QEMU (pid $p)"
      kill "$p" 2>/dev/null || true
      sleep 1
      [ -d "/proc/$p" ] && kill -9 "$p" 2>/dev/null || true
   fi
fi
rm -f "$WORK/ttyS0.log" "$WORK/qemu.log"

if [ "$START" = live ] && [ "$TOARU_GUI" != 0 ]; then
   say "starting QEMU aarch64 (visible, display ${TOARU_DISPLAY:-gtk})"
   qemu-system-aarch64 -M virt -cpu cortex-a72 -m "${RAM:-4G}" -smp "${SMP:-4}" \
      -no-reboot -display "${TOARU_DISPLAY:-gtk}" \
      -device ramfb -device virtio-tablet-pci -device virtio-keyboard-pci \
      -append "root=/dev/ram0 migrate start=live-session ramfb vid=preset" \
      -kernel "$BOOTSTUB" \
      -fw_cfg name=opt/org.toaruos.initrd,file="$RAMDISK" \
      -fw_cfg name=opt/org.toaruos.kernel,file="$KERNEL" \
      -serial file:"$WORK/ttyS0.log" > "$WORK/qemu.log" 2>&1 &
else
   say "starting QEMU aarch64 (headless, serial log: $WORK/ttyS0.log)"
   qemu-system-aarch64 -M virt -cpu cortex-a72 -m "${RAM:-2G}" -smp "${SMP:-2}" \
      -no-reboot -display none \
      -fw_cfg "name=opt/org.toaruos.gettyargs,string=-a local /dev/ttyS0 115200 xterm" \
      -append "root=/dev/ram0 migrate start=--headless" \
      -kernel "$BOOTSTUB" \
      -fw_cfg name=opt/org.toaruos.initrd,file="$RAMDISK" \
      -fw_cfg name=opt/org.toaruos.kernel,file="$KERNEL" \
      -serial file:"$WORK/ttyS0.log" > "$WORK/qemu.log" 2>&1 &
fi
qpid=$!
echo "$qpid" > "$WORK/qemu.pid"
sleep 1
kill -0 "$qpid" 2>/dev/null || { cat "$WORK/qemu.log" >&2; die "QEMU failed to start"; }

echo "== ToaruOS ARM64 is booting in QEMU (pid $qpid; TCG: the desktop takes a minute)"
echo "== kernel: $KERNEL (C sources by TinyCC), bootstub: $BOOTSTUB"
echo "== ramdisk: $RAMDISK (/bin/cmini, /bin/mc, /bin/tiny-ide, /bin/tcc; /extras/cmini-toaru,"
echo "== cmini-src, cstencils, tiny-ide/src, mini-commander/src, examples, build-new-*.sh)"
echo "== serial log: $WORK/ttyS0.log"
echo "== stop: kill \$(cat $WORK/qemu.pid)"
