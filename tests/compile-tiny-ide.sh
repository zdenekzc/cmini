#!/bin/sh
# compile-tiny-ide.sh - cmini (pasm variant) compiles tiny-ide (the small ncurses
# IDE in tiny-ide/ of this repository) for Linux, gcc links the cmini objects with
# glibc and ncursesw, and the result is tested.  Standalone script - not
# numbered, not part of output.sh:
#
#   sh tests/compile-tiny-ide.sh
#
# Everything is created in _build/tiny-ide-linux - the script does not write
# anywhere else in the repository (the sources of tiny-ide are only read; the
# compiler cmini.bin for the test is also built here; _build/tiny-ide-linux is
# not backed up, can be deleted at any time).  Steps:
#
# 1. copies asm into _build/tiny-ide-linux and makes libpasm.a there (pasm as
#    a library of cmini.bin)
# 2. cmini.bin (pasm variant) built by gcc like in cmini/Makefile (-DUSE_LEXER),
#    linked with that libpasm.a; ownheaders symlinked next to it (tiny-ide looks
#    for the cmini headers next to the compiler when it compiles programs)
# 3. the 6 sources of tiny-ide (main app editor runner ui dialogs) compiled one
#    by one by cmini.bin -I cmini/ownheaders -c (pasm), gcc links
#    tiny-ide-cmini.bin with -lncursesw
# 4. tiny-ide-cmini.bin --version and --help (no terminal needed)
# 5. unit tests of the editor (tiny-ide/tests/test_editor.c, 12 tests):
#    a) test_editor.c and editor.c both by cmini
#    b) test_editor.c by gcc, editor.c by cmini - checks editor.c alone, when a)
#       fails the fault is in the cmini compilation of the test itself
# 6. tiny-ide/tests/smoke.py drives tiny-ide-cmini.bin in a pseudo-terminal
#    (edit, save, F5 build + run, unsaved-quit confirmation, F7 compiler error +
#    diagnostic jump); the programs inside the IDE are compiled by the cmini.bin
#    of step 2 (python3 needed, otherwise skipped)

TOP=$(cd "$(dirname "$0")/.." && pwd)
cd "$TOP" || exit 1
B=_build/tiny-ide-linux      # everything the script creates is in this directory
C=$B/_build/cmini/cmini.bin  # the compiler under development (pasm variant), built in step 2
T=$TOP/tiny-ide              # sources of tiny-ide (read only)
OWN=$TOP/cmini/ownheaders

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
   { cat "$B/_build/cmini.log"; echo "compile-tiny-ide.sh: cannot link cmini.bin"; exit 1; }
ln -s "$OWN" "$B/_build/cmini/ownheaders" || exit 1

# 3. tiny-ide by cmini (pasm), one source at a time
O=$B/_build/obj
mkdir -p "$O"
objs=""; okc=0; n=0
for f in main app editor runner ui dialogs
do
   n=$((n+1))
   if "$TOP/$C" -I "$OWN" -c "$O/$f.o" "$T/$f.c" > "$O/$f.log" 2>&1 && [ -s "$O/$f.o" ]
   then okc=$((okc+1)); objs="$objs $O/$f.o"
   else msg=$(grep -m1 -i error "$O/$f.log" 2> /dev/null)
        [ -n "$msg" ] || msg=$(tail -n 1 "$O/$f.log" 2> /dev/null)
        fail "tiny-ide/$f.c (cmini.bin -c): $msg"
   fi
done
echo "  tiny-ide: $okc of $n compiled by cmini"
BIN=$B/tiny-ide-cmini.bin
if [ $okc = $n ] && gcc $objs -lncursesw -o "$BIN" 2> "$B/_build/link.log"
then echo "  OK    $BIN (cmini.bin -c, gcc -lncursesw)"
else [ $okc = $n ] && cat "$B/_build/link.log"; fail "tiny-ide-cmini.bin (link)"
fi

if [ -x "$BIN" ]
then
   # 4. command line options
   v=$("$BIN" --version 2>&1)
   if [ $? = 0 ] && echo "$v" | grep -q "^Tiny IDE"
   then echo "  OK    --version: $v"
   else fail "--version: $v"
   fi
   if "$BIN" --help > "$B/_build/help.txt" 2>&1 && grep -q "^Usage:" "$B/_build/help.txt"
   then echo "  OK    --help"
   else fail "--help (see $B/_build/help.txt)"
   fi

   # 5. unit tests of the editor
   U=$B/_build/unit
   mkdir -p "$U"
   if "$TOP/$C" -I "$OWN" -I "$T" -c "$U/test_editor.o" "$T/tests/test_editor.c" > "$U/cmini.log" 2>&1 &&
      [ -s "$U/test_editor.o" ] && gcc "$U/test_editor.o" "$O/editor.o" -o "$U/test_editor.bin" 2>> "$U/cmini.log"
   then out=$("$U/test_editor.bin" 2>&1)
        if [ $? = 0 ]; then echo "  OK    unit tests (test_editor + editor by cmini): $out"
        else fail "unit tests (test_editor + editor by cmini): $out"
        fi
   else fail "unit tests: test_editor.c (cmini.bin -c): $(grep -m1 -i error "$U/cmini.log")"
   fi
   if gcc -std=c11 -w -I "$T" -c "$T/tests/test_editor.c" -o "$U/test_editor-gcc.o" 2> "$U/gcc.log" &&
      gcc "$U/test_editor-gcc.o" "$O/editor.o" -o "$U/test_editor-gcc.bin" 2>> "$U/gcc.log"
   then out=$("$U/test_editor-gcc.bin" 2>&1)
        if [ $? = 0 ]; then echo "  OK    unit tests (test_editor by gcc, editor by cmini): $out"
        else fail "unit tests (test_editor by gcc, editor by cmini): $out"
        fi
   else cat "$U/gcc.log"; fail "unit tests: test_editor.c (gcc)"
   fi

   # 6. smoke test in a pseudo-terminal
   if command -v python3 > /dev/null 2>&1
   then CMINI="$TOP/$C" timeout 300 python3 -I "$T/tests/smoke.py" "$BIN" > "$B/_build/smoke.log" 2>&1
        if [ $? = 0 ]
        then sed 's/^smoke: /  OK    smoke: /' "$B/_build/smoke.log"
        else cat "$B/_build/smoke.log"; fail "smoke.py (log $B/_build/smoke.log)"
        fi
   else echo "  SKIP  smoke.py (python3 missing)"
   fi
fi

n=$(find "$B" -type f | wc -l)
echo "  $B: $n files"
exit $FAILED
