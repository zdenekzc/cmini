#!/bin/sh
# try-tcc.sh - the same experiment as try-cmini.sh, but with TinyCC: the C sources of
# ToaruOS 2.3.2 given to the cross tcc of /abc/tiny (x86_64-toaru-tcc, version 0.9.28-toaru,
# built by /abc/tiny/scripts/mktcc.sh with the headers and libc.a of the release ISO).
# TinyCC reads the ToaruOS headers itself - no flat header is needed.
#   sh toaru-compile/try-tcc.sh [DIRS...]     default: libc lib apps linker kernel modules
# Results in _build/toaru-tcc (X.o, X.log, summary.txt).
cd "$(dirname "$0")/.." || exit 2
TOP=$(pwd)
SRC=${TOARU_SRC:-$TOP/_import/toaruos-src}
TCC=${TCC:-/abc/tiny/_build/tcc-toaru/bin/x86_64-toaru-tcc}
TCCINC=$(dirname $(dirname $TCC))/lib/include        # tccdefs.h (not found by default)
B=${B:-$TOP/_build/toaru-tcc}
[ -x "$TCC" ] || { echo "no x86_64-toaru-tcc in $TCC (mktcc.sh of /abc/tiny)"; exit 2; }
[ -f $SRC/libc/main.c ] || { echo "no sources of ToaruOS in $SRC"; exit 2; }
[ $# -gt 0 ] || set -- libc lib apps linker kernel modules
mkdir -p $B
: > $B/summary.txt
for d in "$@"
do
   ok=0; all=0
   D=""
   case $d in
      kernel)   D="-D_KERNEL_ -D KERNEL_ARCH=x86_64 -I $SRC";;
      modules)  D="-D_KERNEL_ -I $SRC";;
   esac
   for f in $(find $SRC/$d -name '*.c' | grep -v aarch64 | sort)
   do
      n=$(echo ${f#$SRC/} | sed 's|/|_|g; s|\.c$||')
      rm -f $B/$n.o
      timeout 120 $TCC -I $TCCINC $D -c -o $B/$n.o $f > $B/$n.log 2>&1
      all=$((all+1))
      if [ -s $B/$n.o ]
      then ok=$((ok+1)); echo "OK   ${f#$SRC/}" >> $B/summary.txt
      else echo "FAIL ${f#$SRC/}: $(grep -a -m1 -i 'error' $B/$n.log | sed "s|$SRC/||g" | cut -c1-190)" >> $B/summary.txt
      fi
   done
   printf "  %-8s %3d of %3d sources compiled\n" $d $ok $all
done
echo "first errors (number of sources):"
grep "^FAIL" $B/summary.txt | sed -E 's/^FAIL [^:]*: //; s/^[^ ]*:[0-9]+:?//; s/error: //; s/,.*//; s/ \(.*//' | sort | uniq -c | sort -rn | head -${TOP_N:-25}
