#!/bin/sh
# try-cmini.sh - the experiment: the C sources of ToaruOS 2.3.2 given to cmini, one by one.
#   sh toaru-compile/try-cmini.sh [DIRS...]     default: libc lib apps linker kernel modules
# What is done for every source:
#   1. toaru-compile/gen-toaru.py makes its flat header (w/<name>/toaru-cmini.h): gcc -E -dD
#      flattens the ToaruOS headers that the source includes, the generator keeps what the
#      source uses; the inline assembly of syscall.h is replaced by toaru-compile/syscall.h
#      (the functions of toaru-rt.asm)
#   2. cmini.bin -I w/<name>/include -c <name>.o <source>   (pasm, ELF64 object for gcc/ld)
# "Compiled" means cmini wrote an object; the objects are not linked and nothing is run.
# Results in _build/toaru (X.o, X.log, summary.txt); the sources of the other architecture
# (aarch64) are left out.
cd "$(dirname "$0")/.." || exit 2
TOP=$(pwd)
SRC=${TOARU_SRC:-$TOP/_import/toaruos-src}
B=${B:-$TOP/_build/toaru}
C=${CMINI:-$TOP/cmini/cmini.bin}
[ -f "$C" ] || { echo "no cmini.bin in $TOP/cmini (make)"; exit 2; }
[ -f $SRC/libc/main.c ] || { echo "no sources of ToaruOS in $SRC (see toaru-compile/README.md)"; exit 2; }
[ -x "$(command -v python3)" ] || { echo "python3 is needed (gen-toaru.py)"; exit 2; }
command -v gcc > /dev/null || { echo "gcc is needed (gen-toaru.py, only its preprocessor)"; exit 2; }
[ $# -gt 0 ] || set -- libc lib apps linker kernel modules

# 1. flat headers of the userland and of the kernel (the first run takes ~20 s)
USER_DIRS=""; KERNEL_DIRS=""
for d in "$@"
do
   case $d in kernel|modules) KERNEL_DIRS="$KERNEL_DIRS $d";; *) USER_DIRS="$USER_DIRS $d";; esac
done
mkdir -p $B
rm -f $B/sources.txt
[ -n "$USER_DIRS" ] && python3 $TOP/toaru-compile/gen-toaru.py $USER_DIRS > $B/gen.log 2>&1
[ -n "$KERNEL_DIRS" ] && KERNEL=1 python3 $TOP/toaru-compile/gen-toaru.py $KERNEL_DIRS >> $B/gen.log 2>&1
[ -s $B/sources.txt ] || { echo "gen-toaru.py failed:"; cat $B/gen.log; exit 2; }

# 2. every source through cmini
: > $B/summary.txt
for d in "$@"
do
   ok=0; all=0
   D=""
   case $d in
      kernel)   D="-D _KERNEL_=1 -D KERNEL_ARCH=x86_64";;
      modules)  D="-D _KERNEL_=1";;
   esac
   for f in $(find $SRC/$d -name '*.c' | grep -v aarch64 | sort)
   do
      n=$(echo ${f#$SRC/} | sed 's|/|_|g; s|\.c$||')
      w=$B/w/$n
      if [ -f $w/toaru-cmini.h ]
      then
         rm -f $B/$n.o
         timeout 120 $C -I $w/include $D -c $B/$n.o $f > $B/$n.log 2>&1
         all=$((all+1))
         if [ -s $B/$n.o ]
         then ok=$((ok+1)); echo "OK   ${f#$SRC/}" >> $B/summary.txt
         else echo "FAIL ${f#$SRC/}: $(grep -a -m1 -i 'error' $B/$n.log | sed "s|$SRC/||g" | cut -c1-190)" >> $B/summary.txt
         fi
      else
         all=$((all+1)); echo "FAIL ${f#$SRC/}: gen-toaru.py wrote no header" >> $B/summary.txt
      fi
   done
   printf "  %-8s %3d of %3d sources compiled\n" $d $ok $all
done
echo "first errors (number of sources):"
grep "^FAIL" $B/summary.txt | sed -E 's/^FAIL [^:]*: //; s/^[^ ]*:[0-9]+:[0-9]*:?//; s/error: //; s/,.*//; s/ \(.*//' | sort | uniq -c | sort -rn | head -${TOP_N:-25}
