#!/bin/sh
# compile-compiler.sh - cmini (pasm variant) compiles the cmm compiler (C--) from
# the compiler project (/abc/compiler - the follow-up tree of cecko: cmm sources
# split into more files, shared files in utils/, the runtime library in cminirt/)
# and the new cmm.bin (pasm backend: asm/asmlist.h, cmm/instr-pasm.cc) compiles the
# examples.  Standalone script - not numbered, not part of output.sh:
#
#   sh tests/compile-compiler.sh
#
# Everything is created in _build/compiler - the script does not write anywhere
# else in the repository (the compiler cmini.bin for the test is also built here,
# into _build/compiler/_build/cmini; _build/compiler is not backed up, can be
# deleted at any time).  Steps:
#
# 1. copies gram, asm, cmm, tests/examples and additionally cminirt and utils from
#    /abc/compiler into _build/compiler (fresh copy on every run)
# 2. make -C asm libpasm.a - pasm as a library (asmlist.c, AsmAssemble)
# 3. cmini.bin (pasm variant) built by gcc like in cmini/Makefile (-DUSE_LEXER,
#    instr_drv front decl expr stat sem util lexer instr + cminirt.o), linked with
#    the libpasm.a of the copied asm (the asm headers of both projects are the
#    same, only the comments are translated)
# 4. gram/gram.bin (g++, like make -C gram) generates the cmm parser from cmm.g
#    (cmm_lexer.cpp, cmm_parser.cpp, cmm_data.cpp, cmm_product.cpp)
# 5. the cmm sources (38 files: utils shared files, generated parser, cmm *.cc
#    incl. the pasm backend instr-pasm.cc) compiled one by one by cmini.bin -S -c
#    (includes like cmm-self.sh: ., ../utils, ../cminirt, ../asm):
#    cmini builds the program as a list of nodes from asm/asmlist.h which pasm
#    reads directly, the .asm text is an extra output (cmm-asm/).  When all files
#    compile, gcc links cmm/cmm.bin (cminirt-host.cc compiled as C, cminirt.o,
#    asm/libpasm.a, -lffi -ldl -lm -rdynamic, -no-pie).
# 6. the new cmm.bin --pasm compiles tests/examples/*.cc => .asm, .lst, .o;
#    gcc -no-pie with cminirt.o => .bin; the program runs and its output is compared
#    with expected/<p>.txt (quicksort and heapsort - random data - only the last
#    line "O.K.")

TOP=$(cd "$(dirname "$0")/.." && pwd)
cd "$TOP" || exit 1
COMPILER=${COMPILER:-/abc/compiler}   # source tree of the compiler project (read only, override: COMPILER=...)
B=_build/compiler            # everything the script creates is in this directory
C=$B/_build/cmini/cmini.bin  # the compiler under development (pasm variant), built in step 3

[ -d "$COMPILER/cmm" ] || { echo "compile-compiler.sh: $COMPILER not found (set COMPILER=...)"; exit 1; }

FAILED=0
fail ()   # fail <text> - write and remember
{
   echo "  FAIL  $1"
   FAILED=1
}

# 1. fresh copy of the sources from the compiler project
rm -rf "$B"
mkdir -p "$B" || exit 1
cp -a "$COMPILER/gram" "$COMPILER/asm" "$COMPILER/cmm" "$COMPILER/cminirt" "$COMPILER/utils" "$B/" || exit 1
mkdir -p "$B/tests" && cp -a "$COMPILER/tests/examples" "$B/tests/" || exit 1
mkdir -p "$B/_build" || exit 1

# 2. pasm as a library for cmini.bin and cmm.bin (the pasm backend assembles
#    the instruction list)
make -s -C "$B/asm" libpasm.a > "$B/_build/libpasm.log" 2>&1 || { cat "$B/_build/libpasm.log"; exit 1; }

# 3. cmini.bin built here as well - like cmini/Makefile: gcc, -g -std=gnu11 -w
#    -fno-asynchronous-unwind-tables, -DUSE_LEXER (front-end with lexer.c)
CF="-g -std=gnu11 -w -fno-asynchronous-unwind-tables"
mkdir -p "$B/_build/cmini"
objs=""
for f in instr_drv front decl expr stat sem util lexer instr
do
   gcc $CF -DUSE_LEXER -c "$TOP/cmini/$f.c" -o "$B/_build/cmini/$f.o" 2>> "$B/_build/cmini.log" ||
      { cat "$B/_build/cmini.log"; exit 1; }
   objs="$objs $B/_build/cmini/$f.o"
done
gcc $CF -DUSE_LEXER -c "$TOP/cminirt/cminirt.c" -o "$B/_build/cmini/cminirt.o" 2>> "$B/_build/cmini.log" ||
   { cat "$B/_build/cmini.log"; exit 1; }
gcc $CF $objs "$B/_build/cmini/cminirt.o" "$B/asm/libpasm.a" -o "$TOP/$C" 2>> "$B/_build/cmini.log" ||
   { cat "$B/_build/cmini.log"; echo "compile-compiler.sh: cannot link cmini.bin"; exit 1; }

# 4. gram.bin (g++) => parser generator, cmm.g => cmm_lexer.cpp and more
make -s -C "$B/gram" gram.bin > "$B/_build/gram.log" 2>&1 || { cat "$B/_build/gram.log"; exit 1; }
(cd "$B/cmm" && ../gram/gram.bin input_dir=. output_dir=. cmm.g) > "$B/_build/cmm-gram.log" 2>&1 ||
   { cat "$B/_build/cmm-gram.log"; exit 1; }
[ -f "$B/cmm/cmm_lexer.cpp" ] || { echo "compile-compiler.sh: parser generation failed"; exit 1; }

# 5. cmm compiled by cmini (pasm) - one by one, like g++ in cmm/Makefile
#    (the list like cmm-self.sh: cmm_OBJECTS without cminirt-host.cc and cminirt.c,
#    those are compiled by gcc)
CMM_SRC="../utils/conv.cc ../utils/str.cc ../utils/inf.cc ../utils/textio.cc ../utils/envio.cc \
cmm_lexer.cpp cmm_parser.cpp cmm_data.cpp cmm_product.cpp cmm_decl.cc comp.cc comp-passes.cc \
comp-lower.cc cmm-classes.cc lower-lifetime.cc cmm-passes.cc c2cpp.cc c2c.cc c2c-class.cc \
c2c-data.cc c2c-expr.cc c2c-cpp.cc c2py.cc qt-comp.cc c2cpp-qt.cc c2py-qt.cc cpp-common.cc \
instr-asm.cc instr-asm-data.cc instr-asm-stat.cc instr-asm-class.cc instr-pasm.cc basic.cc \
basic-expr.cc basic-ffi.cc dump.cc cmm-front.cc cmm_main.cc"
mkdir -p "$B/cmm-asm" "$B/_build/cmm-objs" "$B/_build/cmm-logs"
objs=""; cmm_ok=0; cmm_n=0
for f in $CMM_SRC
do
   b=$(basename "$f"); b=${b%.*}
   cmm_n=$((cmm_n+1))
   if (cd "$B/cmm" && "$TOP/$C" -S "$TOP/$B/cmm-asm/$b.asm" -I "$TOP/cmini/ownheaders" \
          -iquote . -iquote ../utils -iquote ../cminirt -iquote ../asm \
          -c "$TOP/$B/_build/cmm-objs/$b.o" "$f") \
          > "$B/_build/cmm-logs/$b.log" 2>&1 && [ -s "$B/_build/cmm-objs/$b.o" ]
   then cmm_ok=$((cmm_ok+1)); objs="$objs $B/_build/cmm-objs/$b.o"
   else grep -m1 -i error "$B/_build/cmm-logs/$b.log" > /dev/null 2>&1 &&
           echo "  FAIL  cmm/$f (cmini.bin -c): $(grep -m1 -i error "$B/_build/cmm-logs/$b.log")" ||
           { echo "  FAIL  cmm/$f (cmini.bin -c): log $B/_build/cmm-logs/$b.log"; }
        FAILED=1
   fi
done
echo "  cmm sources compiled by cmini (pasm): $cmm_ok of $cmm_n, .asm in $B/cmm-asm"
# cminirt-host.cc: symbols of the runtime library in cmm.bin - gcc compiles it as C;
# cminirt.c (the copied runtime library) as a separate object, like cmm/Makefile
gcc -std=gnu11 -g -w -I "$B/cminirt" -I "$B/asm" -x c -c "$B/cmm/cminirt-host.cc" \
    -o "$B/_build/cmm-objs/cminirt-host.o" 2> "$B/_build/cmm-host.log" ||
   { cat "$B/_build/cmm-host.log"; fail "cmm/cminirt-host.cc (gcc -x c)"; }
gcc -std=gnu11 -g -w -c "$B/cminirt/cminirt.c" -o "$B/_build/cmm-objs/cminirt.o" \
    2> "$B/_build/cmm-cminirt.log" ||
   { cat "$B/_build/cmm-cminirt.log"; fail "cminirt/cminirt.c (gcc)"; }
if [ $cmm_ok = $cmm_n ] && [ -f "$B/_build/cmm-objs/cminirt-host.o" ] &&
   gcc -no-pie $objs "$B/_build/cmm-objs/cminirt-host.o" "$B/_build/cmm-objs/cminirt.o" \
       "$B/asm/libpasm.a" -lffi -ldl -lm -rdynamic -o "$B/cmm/cmm.bin" 2> "$B/_build/cmm-link.log"
then echo "  OK    cmm.bin (cmini.bin -c, pasm): $B/cmm/cmm.bin"
else cat "$B/_build/cmm-link.log" 2> /dev/null; fail "cmm.bin (link)"
fi

# 6. the new cmm.bin --pasm compiles the examples => .asm, .lst, .o; gcc => .bin
EXAMPLES="dama jezdec quicksort heapsort veze avl btree classes dtors floats objcopy \
strings defaults chars dyncast sequence dictionary pointers"
mkdir -p "$B/examples"
ok=0; bad=""
for p in $EXAMPLES
do
   (cd "$B" && ./cmm/cmm.bin --pasm "examples/$p.asm" "tests/examples/$p.cc") \
      > "$B/_build/example-$p.log" 2>&1
   if [ -f "$B/examples/$p.o" ]
   then gcc -no-pie "$B/examples/$p.o" "$B/_build/cmm-objs/cminirt.o" -o "$B/examples/$p.bin" -lm \
           2>> "$B/_build/example-$p.log" || :
        rm -f "$B/examples/$p.o"
   fi
   [ -x "$B/examples/$p.bin" ] || { bad="$bad $p"; continue; }
   (cd "$B/examples" && timeout 10 ./"$p.bin" > "$p.out" 2>&1)
   if [ -f "$B/tests/examples/expected/$p.txt" ]
   then cmp -s "$B/examples/$p.out" "$B/tests/examples/expected/$p.txt"
   else [ "$(tail -n 1 "$B/examples/$p.out")" = "O.K." ]
   fi
   if [ $? = 0 ]; then ok=$((ok+1)); else bad="$bad $p"; fi
done
echo "  examples compiled by cmm.bin --pasm: output OK $ok,${bad:+ differs:$bad}"
[ -n "$bad" ] && FAILED=1

n=$(find "$B" -type f | wc -l)
echo "  $B: $n files"
exit $FAILED
