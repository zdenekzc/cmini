#!/bin/sh
# compile-boef.sh - cmini (pasm variant) compiles the cmm compiler (C--) from the
# boef project (/abc/boef - the parser generator is written in Python: grm/ and
# code/ instead of the C++ gram/) and the new cmm.bin (pasm backend:
# asm/asmlist.h, cmm/instr-pasm.cc) compiles the examples.  Standalone script -
# not numbered, not part of output.sh:
#
#   sh tests/compile-boef.sh
#
# Everything is created in _build/boef - the script does not write anywhere else
# in the repository (the compiler cmini.bin for the test is also built here, into
# _build/boef/_build/cmini; _build/boef is not backed up, can be deleted at any
# time).  Steps:
#
# 1. copies grm, code, asm, cmm, tests/examples and additionally cminirt and utils
#    from /abc/boef into _build/boef (fresh copy on every run)
# 2. make -C asm libpasm.a - pasm as a library (asmlist.c, AsmAssemble)
# 3. cmini.bin (pasm variant) built by gcc like in cmini/Makefile (-DUSE_LEXER,
#    instr_drv front decl expr stat sem util lexer instr + cminirt.o), linked with
#    the libpasm.a of the copied asm (the asm headers of both projects are the
#    same, only the comments are translated)
# 4. regenerates the generated parser in cmm: deletes cmm_lexer, cmm_parser,
#    cmm_data and cmm_product (.hpp and .cpp) and cmm_description.tpp, then
#    grm/cparser.py and grm/cproduct.py create them again from cmm.g (python3,
#    like cmm/Makefile: --cpp --gram-compat with the namespace placeholders)
# 5. the cmm sources (22 files: utils shared files, generated parser, cmm *.cc
#    incl. the pasm backend instr-pasm.cc) compiled one by one by cmini.bin -S -c
#    with -D PYTHON_GRM -D GRAM_COMPAT (like cmm/Makefile) and the include
#    directories of cmm-self.sh (., ../utils, ../cminirt, ../asm): cmini builds
#    the program as a list of nodes from asm/asmlist.h which pasm reads directly,
#    the .asm text is an extra output (cmm-asm/).  When all files compile, gcc
#    links cmm/cmm.bin (cminirt-host.cc compiled as C, cminirt.o, asm/libpasm.a,
#    -lffi -ldl -lm -rdynamic, -no-pie).
# 6. the new cmm.bin --pasm compiles tests/examples/*.cc => .asm, .lst, .o;
#    gcc -no-pie with cminirt.o => .bin; the program runs and its output is
#    compared with expected/<p>.txt (quicksort and heapsort - random data - only
#    the last line "O.K.")

TOP=$(cd "$(dirname "$0")/.." && pwd)
cd "$TOP" || exit 1
BOEF=${BOEF:-/abc/boef}      # source tree of the boef project (read only, override: BOEF=...)
B=_build/boef                # everything the script creates is in this directory
C=$B/_build/cmini/cmini.bin  # the compiler under development (pasm variant), built in step 3

[ -d "$BOEF/cmm" ] || { echo "compile-boef.sh: $BOEF not found (set BOEF=...)"; exit 1; }
command -v python3 > /dev/null 2>&1 || { echo "compile-boef.sh: python3 missing"; exit 1; }

FAILED=0
fail ()   # fail <text> - write and remember
{
   echo "  FAIL  $1"
   FAILED=1
}

# 1. fresh copy of the sources from boef
rm -rf "$B"
mkdir -p "$B" || exit 1
cp -a "$BOEF/grm" "$BOEF/code" "$BOEF/asm" "$BOEF/cmm" "$BOEF/cminirt" "$BOEF/utils" "$B/" || exit 1
mkdir -p "$B/tests" && cp -a "$BOEF/tests/examples" "$B/tests/" || exit 1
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
   { cat "$B/_build/cmini.log"; echo "compile-boef.sh: cannot link cmini.bin"; exit 1; }

# 4. regeneration of the generated parser from cmm.g by grm (python3) - like the
#    cmm-grammar.stamp rule of cmm/Makefile; the committed files are deleted first
rm -f "$B/cmm/cmm_lexer.hpp" "$B/cmm/cmm_lexer.cpp" "$B/cmm/cmm_parser.hpp" "$B/cmm/cmm_parser.cpp" \
      "$B/cmm/cmm_data.hpp" "$B/cmm/cmm_data.cpp" "$B/cmm/cmm_product.hpp" "$B/cmm/cmm_product.cpp" \
      "$B/cmm/cmm_description.tpp"
(cd "$B/grm" && python3 cparser.py --cpp --gram-compat --namespace-open OPEN_NAMESPACE \
    --namespace-close CLOSE_NAMESPACE --header ../cmm/cmm_parser.hpp --code ../cmm/cmm_parser.cpp \
    ../cmm/cmm.g) > "$B/_build/cparser.log" 2>&1 || { cat "$B/_build/cparser.log"; exit 1; }
(cd "$B/grm" && python3 cproduct.py --cpp --gram-compat --namespace-open OPEN_NAMESPACE \
    --namespace-close CLOSE_NAMESPACE --header ../cmm/cmm_product.hpp --code ../cmm/cmm_product.cpp \
    ../cmm/cmm.g) > "$B/_build/cproduct.log" 2>&1 || { cat "$B/_build/cproduct.log"; exit 1; }
for f in cmm_lexer.hpp cmm_lexer.cpp cmm_parser.hpp cmm_parser.cpp cmm_data.hpp cmm_data.cpp \
         cmm_product.hpp cmm_product.cpp cmm_description.tpp
do
   [ -f "$B/cmm/$f" ] || { echo "compile-boef.sh: grm did not generate cmm/$f"; exit 1; }
done

# 5. cmm compiled by cmini (pasm) - one by one, like g++ in cmm/Makefile
#    (the list like cmm-self.sh; cminirt-host.cc and cminirt.c are compiled by gcc)
CMM_SRC="../utils/conv.cc ../utils/str.cc ../utils/inf.cc ../utils/textio.cc ../utils/envio.cc \
cmm_parser.cpp cmm_product.cpp cmm_lexer.cpp cmm_data.cpp cmm_decl.cc comp.cc cmm-classes.cc \
c2cpp.cc c2c.cc c2c-cpp.cc c2py.cc cpp-common.cc instr-asm.cc instr-pasm.cc basic.cc dump.cc cmm_main.cc"
mkdir -p "$B/cmm-asm" "$B/_build/cmm-objs" "$B/_build/cmm-logs"
objs=""; cmm_ok=0; cmm_n=0
for f in $CMM_SRC
do
   b=$(basename "$f"); b=${b%.*}
   cmm_n=$((cmm_n+1))
   if (cd "$B/cmm" && "$TOP/$C" -S "$TOP/$B/cmm-asm/$b.asm" -I "$TOP/cmini/ownheaders" \
          -D PYTHON_GRM -D GRAM_COMPAT -iquote . -iquote ../utils -iquote ../cminirt -iquote ../asm \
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
