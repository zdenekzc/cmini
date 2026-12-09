#!/bin/sh
# compile-cstencils2.sh - cmini (pasm variant) compiles cstencils2 (the newer
# c-stencils generator: templates from stencil files, template.cc) and the
# generated .hpp and .cpp must be byte-identical with the output of the same
# sources built by g++.  Standalone script - not numbered, not part of
# output.sh:
#
#   sh tests/compile-cstencils2.sh
#
# Everything is created in _build/cstencils2 - the script does not write
# anywhere else in the repository (the sources of cstencils2 are only read;
# the compiler cmini.bin for the test is also built here; _build/cstencils2 is
# not backed up, can be deleted at any time).  Steps:
#
# 1. copies asm into _build/cstencils2 and makes libpasm.a there
# 2. cmini.bin (pasm variant) built by gcc like in cmini/Makefile (-DUSE_LEXER),
#    linked with that libpasm.a
# 3. the units of cstencils2 (main-code elem fact field flexible stencil
#    template code + utils/conv envio inf str textio; the other .cc files are
#    fragments included by code.cc and elem.cc) compiled one by one by
#    cmini.bin -c (pasm) in the directory cstencils2 (the links to ../cstencils
#    must see the new code.h), gcc -no-pie links code-cmini.bin with cminirt.o
# 4. the g++ reference code-gpp.bin from the same sources
# 5. every cstencils2/example/*.t: code-cmini.bin and code-gpp.bin
#    --output-dir => <base>.hpp, <base>.cpp; the files must be the same
#    (list.t: generated from the templates of stencil.t, list-hardcoded.t:
#    hardcoded stencils, stencil.t: the stencil file itself as a module)

TOP=$(cd "$(dirname "$0")/.." && pwd)
cd "$TOP" || exit 1
B=_build/cstencils2          # everything the script creates is in this directory
C=$B/_build/cmini/cmini.bin  # the compiler under development (pasm variant), built in step 2
CST=$TOP/cstencils2          # sources (read only)
UNITS="main-code elem fact field flexible stencil template code utils/conv utils/envio utils/inf utils/str utils/textio"

for t in gcc g++ cmp
do
   command -v $t > /dev/null 2>&1 ||
      { echo "compile-cstencils2.sh: $t missing (sudo dnf install gcc gcc-c++ diffutils)"; exit 1; }
done

FAILED=0
fail ()   # fail <text> - write and remember
{
   echo "  FAIL  $1"
   FAILED=1
}

# 1. pasm as a library
rm -rf "$B"
mkdir -p "$B/_build" || exit 1
cp -a "$TOP/asm" "$B/" || exit 1
make -s -C "$B/asm" libpasm.a > "$B/_build/libpasm.log" 2>&1 || { cat "$B/_build/libpasm.log"; exit 1; }

# 2. cmini.bin built here as well - like cmini/Makefile: gcc, -g -std=gnu11 -w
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
   { cat "$B/_build/cmini.log"; echo "compile-cstencils2.sh: cannot link cmini.bin"; exit 1; }

# 3. cstencils2 by cmini (pasm) - missing headers are errors (not skipped)
O=$TOP/$B/_build/obj
mkdir -p "$O/cmini" "$O/gpp"
objs=""; okc=0; n=0
for u in $UNITS
do
   n=$((n+1))
   b=$(echo $u | tr / _)
   if (cd "$CST" && CMINI_MISSING_HEADERS=error "$TOP/$C" -I . -I utils -I "$TOP/cmini/ownheaders" \
          -c "$O/cmini/$b.o" $u.cc) > "$O/cmini/$b.log" 2>&1 && [ -s "$O/cmini/$b.o" ]
   then okc=$((okc+1)); objs="$objs $O/cmini/$b.o"
   else msg=$(grep -m1 -i error "$O/cmini/$b.log" 2> /dev/null)
        [ -n "$msg" ] || msg=$(tail -n 1 "$O/cmini/$b.log" 2> /dev/null)
        fail "cstencils2/$u.cc (cmini.bin -c): $msg"
   fi
done
echo "  cstencils2: $okc of $n units compiled by cmini"
if [ $okc = $n ] && gcc -no-pie $objs "$B/_build/cmini/cminirt.o" -o "$B/code-cmini.bin" 2> "$B/_build/link-cmini.log"
then echo "  OK    $B/code-cmini.bin (cmini.bin -c, gcc -no-pie)"
else [ $okc = $n ] && cat "$B/_build/link-cmini.log"; fail "code-cmini.bin (link)"
fi

# 4. the g++ reference
objs=""; okg=0
for u in $UNITS
do
   b=$(echo $u | tr / _)
   (cd "$CST" && g++ -std=c++17 -w -I . -I utils -c $u.cc -o "$O/gpp/$b.o") > "$O/gpp/$b.log" 2>&1 &&
      { okg=$((okg+1)); objs="$objs $O/gpp/$b.o"; } ||
      fail "cstencils2/$u.cc (g++): $(grep -m1 error "$O/gpp/$b.log")"
done
if [ $okg = $n ] && g++ $objs -o "$B/code-gpp.bin" 2> "$B/_build/link-gpp.log"
then echo "  OK    $B/code-gpp.bin (g++ reference)"
else [ $okg = $n ] && cat "$B/_build/link-gpp.log"; fail "code-gpp.bin (link)"
fi

# 5. the outputs of both on every example
if [ -x "$B/code-cmini.bin" ] && [ -x "$B/code-gpp.bin" ]
then
   mkdir -p "$B/out-cmini" "$B/out-gpp"
   for t in "$CST"/example/*.t
   do
      e=$(basename "$t" .t)
      "$B/code-cmini.bin" --output-dir "$B/out-cmini" "$t" > "$B/_build/$e-cmini.log" 2>&1; rc=$?
      "$B/code-gpp.bin" --output-dir "$B/out-gpp" "$t" > "$B/_build/$e-gpp.log" 2>&1; rg=$?
      if [ $rc = 0 ] && [ $rg = 0 ] && [ -s "$B/out-cmini/$e.hpp" ] && [ -s "$B/out-cmini/$e.cpp" ] &&
         cmp -s "$B/out-cmini/$e.hpp" "$B/out-gpp/$e.hpp" && cmp -s "$B/out-cmini/$e.cpp" "$B/out-gpp/$e.cpp"
      then echo "  OK    example/$e.t: $e.hpp ($(wc -l < "$B/out-cmini/$e.hpp") lines)," \
                "$e.cpp ($(wc -l < "$B/out-cmini/$e.cpp") lines) same as g++"
      else fail "example/$e.t: cmini rc=$rc, g++ rc=$rg, outputs differ (see $B/out-cmini, $B/out-gpp)"
      fi
   done
fi

n=$(find "$B" -type f | wc -l)
echo "  $B: $n files"
exit $FAILED
