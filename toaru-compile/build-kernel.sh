#!/bin/sh
# build-kernel.sh - the kernel of ToaruOS 2.3.2 built by tcc + cmini + pasm (the experiment
# "tcc and cmini together, first the kernel"; toaru-compile/README.md).
#
#   sh toaru-compile/build-kernel.sh
#
# What is built, per file:
#   kernel/*.c       cmini where it can (the flat headers of gen-toaru.py against the patched
#                    tree), TinyCC for the rest (it reads the ToaruOS headers itself and knows
#                    the simple inline assembly of ports.c)
#   irq.S            converted to pasm by gas2pasm.py, assembled by pasm
#   kernel-rt.asm    the inline assembly of the C sources as functions (patch-kernel.py)
#   ap-bootstrap.pasm  the startup code of the application processors (out of smp.c)
#   bootstrap.pasm   the entry of the kernel from the bootloader (from bootstrap.S)
#   symbols          generated like util/gensym.krk of ToaruOS (nm -> .quad/.asciz), by pasm
#   link             GNU ld with the link.ld of ToaruOS + .bootstrap64 (the 64 bit part of
#                    the entry, pasm cannot switch the mode inside one segment)
#
# Everything is created in _build/toaru-kernel (src = the patched copy of _import/toaruos-src,
# obj = the objects, kernel.mb = the bootable kernel for qemu -kernel).
# The compilers: cmini/cmini.bin and asm/pasm.bin of this repository, TinyCC
# /abc/tiny/_build/tcc-toaru/bin/x86_64-toaru-tcc (mktcc.sh of /abc/tiny, version 0.9.28).

set -e
cd "$(dirname "$0")/.." || exit 2
TOP=$(pwd)
B=$TOP/_build/toaru-kernel
SRC=$B/src
OBJ=$B/obj
CMINI=$TOP/cmini/cmini.bin
PASM=$TOP/asm/pasm.bin
TCC=${TCC:-/abc/tiny/_build/tcc-toaru/bin/x86_64-toaru-tcc}
TCCROOT=$B/tccroot                    # -B of tcc: the patched headers + the gcc ones
[ -x "$CMINI" ] && [ -x "$PASM" ] && [ -x "$TCC" ] || { echo "build-kernel.sh: cmini.bin, pasm.bin or x86_64-toaru-tcc missing"; exit 2; }

# 1. the sources: a fresh copy with the patches of patch-kernel.py
mkdir -p $B
if [ ! -f $SRC/kernel/arch/x86_64/main.c ] || ! grep -q __arch_rdmsr $SRC/kernel/arch/x86_64/main.c 2>/dev/null; then
   rm -rf $SRC
   cp -a $TOP/_import/toaruos-src $SRC
   python3 $TOP/toaru-compile/patch-kernel.py $SRC > $B/patch.log || { cat $B/patch.log; exit 2; }
fi
mkdir -p $OBJ
cp /abc/tiny/_build/tcc-toaru/lib/libtcc1.a $B/ 2>/dev/null || true

# 2. tcc: the headers (the patched ones of the sources, the limits.h with values,
#    the gcc ones: stddef.h, stdarg.h, tccdefs.h)
rm -rf $TCCROOT && mkdir -p $TCCROOT/include
cp -a $SRC/base/usr/include/. $TCCROOT/include/
cp /abc/tiny/_build/tcc-toaru/lib/include/{alloca.h,float.h,stdarg.h,stdalign.h,stdatomic.h,stdbool.h,stddef.h,stdnoreturn.h,tccdefs.h,tgmath.h,varargs.h} $TCCROOT/include/ 2>/dev/null || true

# 3. cmini: the flat headers against the patched tree
if [ ! -d $B/w/kernel_arch_x86_64_ports ]; then
   TOARU_SRC=$SRC OUT=$B KERNEL=1 python3 $TOP/toaru-compile/gen-toaru.py kernel > $B/gen.log 2>&1 || { cat $B/gen.log; exit 2; }
fi

# 4. the C sources: cmini first, tcc for the rest
cd $B
TCCF="$TCC -B$TCCROOT -I $SRC -D _KERNEL_ -D KERNEL_ARCH=x86_64 -D COMPILER_VERSION=\"tcc-0.9.28\""
MINIF="$CMINI -D __x86_64__=1 -D _KERNEL_=1 -D KERNEL_ARCH=x86_64 -D COMPILER_VERSION=\"cmini\""
n_mini=0; n_tcc=0; n_fail=0
: > $B/assignment.txt
for f in $(find $SRC/kernel -name '*.c' | grep -v aarch64 | sort); do
   n=$(echo ${f#$SRC/} | sed 's|/|_|g; s|\.c$||')
   # files that must go to tcc: TCC_ONLY="file1.c file2.c"; TCC_ALL=1 = everything by tcc
   # (an experiment: the kernel crashed in the write_console buffer flush)
   use_mini=1
   case " ${TCC_ONLY:-} ${TCC_ALL:+.} " in *". "*|*" ${f#$SRC/} "*) use_mini=0;; esac
   if [ $use_mini = 1 ] && $MINIF -I $B/w/$n/include -c $OBJ/$n.o $f > $OBJ/$n.log 2>&1 && [ -s $OBJ/$n.o ]; then
      n_mini=$((n_mini+1)); echo "cmini  ${f#$SRC/}" >> $B/assignment.txt
   elif $TCCF -c -o $OBJ/$n.o $f > $OBJ/$n-tcc.log 2>&1 && [ -s $OBJ/$n.o ]; then
      n_tcc=$((n_tcc+1)); echo "tcc    ${f#$SRC/}" >> $B/assignment.txt
   else
      n_fail=$((n_fail+1)); echo "FAIL   ${f#$SRC/}: $(grep -a -m1 -i error $OBJ/$n.log $OBJ/$n-tcc.log | head -1 | cut -c1-150)" >> $B/assignment.txt
   fi
done
echo "kernel .c: $n_mini by cmini, $n_tcc by tcc, $n_fail failed"
[ $n_fail = 0 ] || { echo "see $B/assignment.txt"; exit 2; }

# 5. the assembly: irq.S by gas2pasm + pasm, the hand-written parts
python3 $TOP/toaru-compile/gas2pasm.py $SRC/kernel/arch/x86_64/irq.S $OBJ/kernel_irq.asm > /dev/null
for a in kernel-rt ap-bootstrap bootstrap; do
   ext=asm; [ -f $TOP/toaru-compile/$a.pasm ] && ext=pasm
   cp $TOP/toaru-compile/$a.$ext $B/
   (cd $B && $PASM -c $a.$ext > $OBJ/$a.log 2>&1) || { cat $OBJ/$a.log; exit 2; }
   mv $B/$a.o $OBJ/$a.o
done
(cd $OBJ && $PASM -c kernel_irq.asm > kernel_irq.log 2>&1) || { cat $OBJ/kernel_irq.log; exit 2; }

# 6. symbols.o (like util/gensym.krk: global symbols as .quad address + .asciz name)
nm -g $OBJ/*.o 2>/dev/null | awk '$2 ~ /^[TDB]$/ {print $3}' | sort -u | grep -v -E '^(abs|kernel_symbols_start|kernel_symbols_end|_GLOBAL_OFFSET_TABLE_|start|start_mbi2|stack_top)$' > $B/symbols.list
{
  echo '; symbols.pasm - generated by build-kernel.sh (like util/gensym.krk of ToaruOS)'
  echo '        .x64'
  echo "        public  ks_start 'kernel_symbols_start'"
  echo "        public  ks_end 'kernel_symbols_end'"
  echo 'symbols segment use64 para'
  for s in $(cat $B/symbols.list); do echo "        extrn   $s: qword"; done
  echo 'ks_start:'
  for s in $(cat $B/symbols.list); do echo "        dq      $s"; echo "        db      '$s', 0"; done
  echo 'ks_end:'
  echo 'symbols ends'
  echo '        end'
} > $B/symbols.pasm
(cd $B && $PASM -c symbols.pasm > $OBJ/symbols.log 2>&1) || { cat $OBJ/symbols.log; exit 2; }
mv $B/symbols.o $OBJ/kernel_symbols.o

# 7. link.ld of ToaruOS + .bootstrap64 (the 64 bit part of the entry)
sed 's|\*(\.text)|*(.text)\n\t\t*(.bootstrap64)|' $SRC/kernel/arch/x86_64/link.ld > $B/link.ld
KOBJS=$(ls $OBJ/kernel_*.o 2>/dev/null | grep -v symbols)
ld -T $B/link.ld -o $B/misaka-kernel.64 $OBJ/bootstrap.o $OBJ/ap-bootstrap.o $OBJ/kernel-rt.o $KOBJS $OBJ/kernel_symbols.o $TOP/_build/toaru-kernel/libtcc1.a > $B/link.log 2>&1 || { cat $B/link.log; exit 2; }

# 8. kernel.mb: the VBE bit in the multiboot header cleared (qemu -kernel refuses
#    "multiboot knows VBE"); like toaruos-tools/mkramdisk.sh
python3 -I - $B/misaka-kernel.64 $B/kernel.mb <<'PY'
import struct, sys
data = bytearray(open(sys.argv[1], "rb").read())
idx = data.find(struct.pack("<I", 0x1BADB002))
if idx < 0:
    sys.exit("multiboot1 header not found")
magic, flags, checksum = struct.unpack_from("<III", data, idx)
flags &= ~0x4
struct.pack_into("<III", data, idx, magic, flags, -(magic + flags) & 0xFFFFFFFF)
open(sys.argv[2], "wb").write(data)
print("kernel.mb: %d bytes, VBE bit cleared" % len(data))
PY
# 9. ramdisk.tgz: the initramfs of the ISO for -initrd (the tar root filesystem)
if command -v isoinfo > /dev/null 2>&1 && [ -f $TOP/_import/toaruos-2.3.2.iso ]; then
   isoinfo -R -i $TOP/_import/toaruos-2.3.2.iso -x /ramdisk.igz 2>/dev/null | gzip -dc > $B/ramdisk.tgz
fi
echo "build-kernel.sh: $B/kernel.mb (boot: qemu -kernel kernel.mb -initrd ramdisk.tgz -append 'root=/dev/ram0 migrate start=--headless')"
