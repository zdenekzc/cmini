#!/bin/sh
# build-toaru-cmini.sh - build ToaruOS (kernel) with TinyCC + cmini + pasm,
# put the programs built by cmini into its ramdisk (cmini + pasm,
# mini-commander, tiny-ide) and start a visible QEMU with the desktop.
#
#   sh tests/build-toaru-cmini.sh
#   START=headless TOARU_GUI=0 sh tests/build-toaru-cmini.sh   # no window (serial shell)
#
# Run from anywhere; everything is created in _build/ of this repository:
#   _build/toaru-kernel/   kernel.mb built by toaru-compile/build-kernel.sh
#                          (57 .c: 19 by cmini, 38 by TinyCC; pasm assembly)
#   _build/ramdisk.tgz     ramdisk of the ISO + /extras/cmini-toaru (cmini.bin,
#                          pasm.bin), /extras/mini-commander/mc-toaru.bin,
#                          /extras/tiny-ide/tiny-ide-toaru.bin; /bin/cmini,
#                          /bin/mc, /bin/tiny-ide (toaruos-tools/mkramdisk.sh)
#   _build/toaru-cmini-vm/ QEMU monitor/FIFO/log of the running VM
#
# Needs: _import/toaruos-src + _import/toaruos-2.3.2.iso (seeded from
# /abc/tiny/_import/download when present), the cross TinyCC
# (/abc/tiny/_build/tcc-toaru, built by /abc/tiny/scripts/mktcc.sh when
# missing), qemu-system-x86_64, 7z, fakeroot, python3, gcc, make.
# TCC=, START=, TOARU_GUI=, WORK= can be overridden in the environment.
set -e

TOP=$(cd "$(dirname "$0")/.." && pwd)
cd "$TOP" || exit 2
B=$TOP/_build
TCC=${TCC:-/abc/tiny/_build/tcc-toaru/bin/x86_64-toaru-tcc}
export TCC

say() { echo "== $*"; }
die() { echo "build-toaru-cmini.sh: $*" >&2; exit 2; }

# ---- 1. the ToaruOS sources and ISO (_import is not part of git) ----
mkdir -p "$TOP/_import"
if [ ! -d "$TOP/_import/toaruos-src" ]; then
   if [ -d /abc/tiny/_import/download/toaruos-src ]; then
      say "copying ToaruOS 2.3.2 sources from /abc/tiny/_import/download/toaruos-src"
      cp -a /abc/tiny/_import/download/toaruos-src "$TOP/_import/toaruos-src"
   else
      die "missing _import/toaruos-src (the ToaruOS 2.3.2 sources)"
   fi
fi
if [ ! -f "$TOP/_import/toaruos-2.3.2.iso" ]; then
   if [ -f /abc/tiny/_import/download/image.iso ]; then
      say "copying the ToaruOS 2.3.2 ISO from /abc/tiny/_import/download/image.iso"
      cp /abc/tiny/_import/download/image.iso "$TOP/_import/toaruos-2.3.2.iso"
   else
      die "missing _import/toaruos-2.3.2.iso (the ToaruOS 2.3.2 release ISO)"
   fi
fi

# ---- 2. cmini and pasm of this repository (host binaries) ----
say "building cmini and pasm (make)"
make -s

# ---- 3. the cross TinyCC (build-kernel.sh uses it for 38 kernel .c files) ----
if [ ! -x "$TCC" ]; then
   if [ -x /abc/tiny/scripts/mktcc.sh ] && [ -x /abc/tiny/scripts/mklibc.sh ]; then
      say "building the cross TinyCC in /abc/tiny (mklibc.sh + mktcc.sh)"
      log=$B/toaru-cmini-tcc.log
      mkdir -p "$B"
      { /abc/tiny/scripts/mklibc.sh && /abc/tiny/scripts/mktcc.sh; } > "$log" 2>&1 ||
         { tail -40 "$log" >&2; die "cross TinyCC build failed (log $log)"; }
   fi
fi
[ -x "$TCC" ] || die "missing cross TinyCC $TCC (set TCC=... or build /abc/tiny/_build/tcc-toaru)"

# ---- 4. ToaruOS libc + headers for the programs built by cmini ----
if [ ! -f "$B/toaru-lib/libc.a" ] || [ ! -f "$B/toaru-include/stdio.h" ]; then
   say "extracting ToaruOS libc and headers from the ISO (mklibc.sh)"
   sh "$TOP/toaruos-tools/mklibc.sh"
fi

# ---- 5. the kernel: TinyCC + cmini + pasm (toaru-compile/build-kernel.sh) ----
say "building the ToaruOS kernel with TinyCC + cmini + pasm"
sh "$TOP/toaru-compile/build-kernel.sh"
[ -f "$B/toaru-kernel/kernel.mb" ] || die "missing $B/toaru-kernel/kernel.mb"

# ---- 6. cmini, pasm, mini-commander and tiny-ide for ToaruOS (all by cmini) ----
say "cross-building cmini and pasm for ToaruOS (mkcross.sh)"
sh "$TOP/toaruos-tools/mkcross.sh"
say "building mini-commander by cmini for ToaruOS"
sh "$TOP/mini-commander/build-toaru-cmini.sh"
say "building tiny-ide by cmini for ToaruOS"
sh "$TOP/tiny-ide/build-toaru-cmini.sh"

# ---- 7. ramdisk: ISO root + the cmini programs in /extras and /bin ----
say "packing the ramdisk with cmini, mini-commander and tiny-ide (mkramdisk.sh)"
sh "$TOP/toaruos-tools/mkramdisk.sh"
[ -f "$B/ramdisk.tgz" ] || die "missing $B/ramdisk.tgz"

# ---- 8. visible QEMU with the kernel built by TinyCC + cmini ----
WORK=${WORK:-$B/toaru-cmini-vm}
KERNEL=${KERNEL:-$B/toaru-kernel/kernel.mb}
INITRD=${INITRD:-$B/ramdisk.tgz}
START=${START:-live}
TOARU_GUI=${TOARU_GUI:-1}
export WORK KERNEL INITRD START TOARU_GUI
VM=$TOP/toaruos-tools/toaru-vm.sh

if [ "$START" = live ] && [ "$TOARU_GUI" != 0 ] &&
   [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
   die "START=live needs a display (DISPLAY / WAYLAND_DISPLAY); for no window use START=headless TOARU_GUI=0"
fi

# an older VM in our own working directory
"$VM" stop > /dev/null 2>&1 || true
say "starting QEMU ($START)"
# redirect to a file: the FIFO holder sleep of toaru-vm.sh inherits stderr and
# would keep a pipe of this script open forever (and it is not our output)
vmstart=$B/toaru-cmini-vm-start.log
if ! "$VM" start > "$vmstart" 2>&1; then
   cat "$vmstart" >&2
   exit 1
fi
cat "$vmstart"

case "$START" in
   live)
      echo "== ToaruOS desktop is booting in a QEMU window (kernel: $KERNEL)"
      echo "== inside the desktop: terminal / applications; cmini programs are /bin/cmini,"
      echo "== /bin/mc (mini-commander) and /bin/tiny-ide (the sources in /extras/mini-commander,"
      echo "== /extras/tiny-ide, /extras/cmini-toaru); try /bin/tiny-ide /extras/examples/jezdec.cc"
      ;;
   *)
      echo "== ToaruOS is booting; log: $WORK/out.log (send commands: WORK=$WORK $VM send '...')"
      ;;
esac
echo "== stop: WORK=$WORK $VM stop"
