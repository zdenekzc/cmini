#!/bin/bash
# mkarm64.sh - payload for ToaruOS aarch64 (x86_64 host): the cmini TRANSLATE variant.
#
#   ./mkarm64.sh      => _build/ramdisk-a64.tgz, _build/kernel-a64 (+ _build/arm64/bootstub-a64)
#
# The release ramdisk (_import/download/aarch64-virt/ramdisk.igz) is repacked with
#   /extras/tcc/bin/tcc         TinyCC that runs INSIDE ToaruOS aarch64 (mktcc-aarch64.sh)
#   /extras/tcc/lib, include    its sysroot (crt0.o, crti.o, crtn.o, libc.a, libtcc1.a)
#   /extras/cmini-toaru         cmini for aarch64: bin/cmini.bin (driver: cmini-translate
#                               -> C -> TinyCC), bin/cmini-translate.bin, include/ (ownheaders
#                               + cminirt.h), lib/{cminirt.o,calloc_zero.o}, tests/examples
#   /extras/cmini-src           cmini + pasm sources (toaruos-tools/mkguest.sh)
#   /extras/cstencils           cstencils sources + unity.cc
#   /extras/examples, /extras/build-examples.sh   (toaruos-tools/mkexamples.sh a64)
#   /extras/mini-commander/{mc-toaru.bin,src}, /extras/tiny-ide/{tiny-ide-toaru.bin,src}
#   /extras/build-new-cmini.sh, build-new-mc.sh, build-new-tiny-ide.sh (inside ToaruOS)
#   /bin/cmini, /bin/mc, /bin/tiny-ide, /bin/tcc
#
# Needs: _build/tcc-aarch64 (toaruos-tools/mktcc-aarch64.sh),
#        ./cmini/cmini-translate.bin (make -C cmini cmini-translate.bin),
#        fakeroot (optional: owners and setuid bits of the release ramdisk stay as
#        they are; without it the owners are flattened and a warning is printed).
set -euo pipefail

DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TOP=$(cd "$DIR/.." && pwd)
. "$TOP/scripts/need.sh"
need gzip
need python3
# fakeroot is optional here: without it the repack flattens the owners to 1000:1000
# and /bin/sudo loses its setuid bit, but the payload can still be built.
HAVE_FAKEROOT=true
if ! command -v fakeroot > /dev/null 2>&1; then
    HAVE_FAKEROOT=false
    echo "!!! CHYBI fakeroot - vlastnici souboru se zplosti na 1000, sudo v ToaruOS nebude fungovat" >&2
    echo "!!!   nainstalujte: sudo dnf install fakeroot (nebo apt install fakeroot)" >&2
fi

B=$TOP/_build
TCC=$B/tcc-aarch64
OUT=$B/arm64                    # bootstub and the unpacked payload live here
REL=$TOP/_import/download/aarch64-virt
BASE=$REL/ramdisk.igz
W=$OUT/push                     # payload directory (copied over the ramdisk)
[[ -x $TCC/bin/aarch64-toaru-tcc ]] || { echo "error: missing $TCC (toaruos-tools/mktcc-aarch64.sh)" >&2; exit 1; }
[[ -f $BASE ]] || { echo "error: missing $BASE (unzip _import/download/aarch64-virt.zip)" >&2; exit 1; }

rm -rf "$OUT"
mkdir -p "$W/extras/tcc/bin" "$W/extras/tcc/lib" "$W/bin"

echo "== guest tcc and its sysroot"
install -m 755 "$TCC/tcc-guest-aarch64" "$W/extras/tcc/bin/tcc"
ln -s /extras/tcc/bin/tcc "$W/bin/tcc"
install -m 644 "$TCC/lib/crt0.o" "$TCC/lib/crti.o" "$TCC/lib/crtn.o" \
               "$TCC/lib/libc.a" "$TCC/lib/libtcc1.a" "$W/extras/tcc/lib/"
cp -a "$TCC/lib/include" "$W/extras/tcc/include"

echo "== /extras/examples (cmini-translate.bin -C, cminirt.o for aarch64) and /extras/build-examples.sh"
TCC="$TCC/bin/aarch64-toaru-tcc" "$TOP/toaruos-tools/mkexamples.sh" "$W/extras" a64 > /dev/null

echo "== tiny-ide and mini-commander: cmini-translate.bin -C, compiled by the cross TinyCC"
# the same sources and the same curses layer (toaruos-tools/cmini-curses) as the x86_64 builds;
# uintmax_t: cmini_libc.h (mini-commander) declares it as long unsigned int, the sysroot as tcc's type
CTCC="$TCC/bin/aarch64-toaru-tcc"
CMINI=$TOP/cmini/cmini-translate.bin
TCCFLAGS=(-B"$TCC/lib" -w -I "$TOP/cminirt" -include "$TOP/toaruos-tools/tcc/cmini-compat.h" "-D__UINTMAX_TYPE__=long unsigned int" -D TOARU_CMINI=1 -D calloc=cm_calloc)
A=$B/arm64/apps
rm -rf "$A"; mkdir -p "$A/tide" "$A/mc"
SHIM=$TOP/toaruos-tools/cmini-curses
(
    cd "$TOP/tiny-ide"
    for f in main app editor runner ui dialogs
    do "$CMINI" -C -I "$TOP/cmini/ownheaders" -I "$SHIM" -D TOARU_CMINI=1 -D calloc=cm_calloc -o "$A/tide/$f.c" "$f.c" \
          || { echo "error: cmini-translate.bin -C tiny-ide/$f.c" >&2; exit 1; }
    done
)
(
    cd "$TOP/mini-commander"
    for f in mc cmd operations dialog filelist init panel ui view_edit progress
    do "$CMINI" -C -I "$TOP/mini-commander/cmini-toaru" -I "$SHIM" -D TOARU_CMINI=1 -D calloc=cm_calloc -o "$A/mc/$f.c" "$f.c" \
          || { echo "error: cmini-translate.bin -C mini-commander/$f.c" >&2; exit 1; }
    done
)
for f in curses8 glue
do "$CTCC" "${TCCFLAGS[@]}" -I "$SHIM" -c "$SHIM/$f.c" -o "$A/tide/$f.o" || { echo "error: tcc $f.c" >&2; exit 1; }
done
"$CTCC" -B"$TCC/lib" -w -c "$TOP/toaruos-tools/selfhost/calloc_zero.c" -o "$A/tide/calloc_zero.o" || exit 1
"$CTCC" -B"$TCC/lib" -w -c "$TOP/cminirt/cminirt.c" -I "$TOP/cminirt" -o "$A/tide/cminirt.o" || exit 1
for f in main app editor runner ui dialogs
do "$CTCC" "${TCCFLAGS[@]}" -I "$SHIM" -I "$TOP/tiny-ide/toaru-cmini" -c "$A/tide/$f.c" -o "$A/tide/$f.o" || { echo "error: tcc tiny-ide/$f.c" >&2; exit 1; }
done
"$CTCC" "${TCCFLAGS[@]}" -o "$A/tide/tiny-ide-toaru.bin" "$A/tide"/{main,app,editor,runner,ui,dialogs,curses8,glue,calloc_zero}.o "$A/tide/cminirt.o" \
      || { echo "error: link tiny-ide" >&2; exit 1; }
for f in mc cmd operations dialog filelist init panel ui view_edit progress
do "$CTCC" "${TCCFLAGS[@]}" -I "$TOP/mini-commander/cmini-toaru" -I "$SHIM" -c "$A/mc/$f.c" -o "$A/mc/$f.o" || { echo "error: tcc mc/$f.c" >&2; exit 1; }
done
"$CTCC" "${TCCFLAGS[@]}" -o "$A/mc/mc-toaru.bin" "$A/mc"/{mc,cmd,operations,dialog,filelist,init,panel,ui,view_edit,progress}.o \
      "$A/tide/curses8.o" "$A/tide/glue.o" "$A/tide/calloc_zero.o" "$A/tide/cminirt.o" \
      || { echo "error: link mini-commander" >&2; exit 1; }
mkdir -p "$W/extras/tiny-ide"; install -m 755 "$A/tide/tiny-ide-toaru.bin" "$W/extras/tiny-ide/tiny-ide-toaru.bin"
mkdir -p "$W/extras/mini-commander"; install -m 755 "$A/mc/mc-toaru.bin" "$W/extras/mini-commander/mc-toaru.bin"

echo "== cmini for aarch64: cmini-translate.bin and the cmini.bin driver (translate -> C -> TinyCC)"
CM=$B/arm64/cmini
rm -rf "$CM"; mkdir -p "$CM/obj"
for f in translate_drv front translate decl expr stat sem util lexer
do
    "$CTCC" -B"$TCC/lib" -w -DUSE_LEXER -I "$TOP/cmini" -c "$TOP/cmini/$f.c" -o "$CM/obj/$f.o" \
        || { echo "error: tcc cmini/$f.c" >&2; exit 1; }
done
"$CTCC" -B"$TCC/lib" -w -o "$CM/cmini-translate.bin" \
    "$CM/obj"/{translate_drv,front,translate,decl,expr,stat,sem,util,lexer}.o \
    || { echo "error: link cmini-translate.bin" >&2; exit 1; }
"$CTCC" -B"$TCC/lib" -w -o "$CM/cmini.bin" "$TOP/toaruos-tools/cmini-aarch64.c" \
    || { echo "error: tcc cmini-aarch64.c" >&2; exit 1; }
"$CTCC" -B"$TCC/lib" -w -I "$TOP/cminirt" -Dcalloc=cm_calloc -c "$TOP/cminirt/cminirt.c" -o "$CM/cminirt.o" \
    || { echo "error: tcc cminirt.c" >&2; exit 1; }
"$CTCC" -B"$TCC/lib" -w -c "$TOP/toaruos-tools/selfhost/calloc_zero.c" -o "$CM/calloc_zero.o" \
    || { echo "error: tcc calloc_zero.c" >&2; exit 1; }
mkdir -p "$W/extras/cmini-toaru/bin" "$W/extras/cmini-toaru/lib" \
         "$W/extras/cmini-toaru/include" "$W/extras/cmini-toaru/tests/examples" "$W/bin"
install -m 755 "$CM/cmini.bin" "$W/extras/cmini-toaru/bin/cmini.bin"
install -m 755 "$CM/cmini-translate.bin" "$W/extras/cmini-toaru/bin/cmini-translate.bin"
install -m 644 "$CM/cminirt.o" "$CM/calloc_zero.o" "$W/extras/cmini-toaru/lib/"
cp -a "$TOP/cmini/ownheaders/." "$W/extras/cmini-toaru/include/"
cp "$TOP/cminirt/cminirt.h" "$W/extras/cmini-toaru/include/"
cp "$DIR/tcc/cmini-compat.h" "$W/extras/cmini-toaru/include/"
cp "$TOP/cminirt/cminirt.h" "$W/extras/cmini-toaru/lib/"
cp "$TOP"/tests/examples/*.cc "$W/extras/cmini-toaru/tests/examples/"
cat > "$W/extras/cmini-toaru/README.txt" <<'A64README'
cmini for ToaruOS aarch64 - the driver of this experiment.

  bin/cmini.bin           cmini command line over cmini-translate.bin + TinyCC:
                          cmini.bin -L /lib -I include -o prog source.cc
                          (cmini-translate.bin: C-- to C, TinyCC: C to aarch64,
                           cminirt.o is the runtime library)
  bin/cmini-translate.bin the C-- to C translator of cmini (native aarch64)
  include/                cmini ownheaders + cminirt.h
  lib/cminirt.o, calloc_zero.o
  tests/examples/         the C-- examples of the tests (jezdec.cc, dama.cc, ...)

The pasm backend of cmini emits x86-64 only; on aarch64 the same front-end is
used through C and the TinyCC in /extras/tcc (see /bin/cmini, /bin/tcc).
A64README
ln -sfn /extras/cmini-toaru/bin/cmini.bin "$W/bin/cmini"
ln -sfn /extras/mini-commander/mc-toaru.bin "$W/bin/mc"
ln -sfn /extras/tiny-ide/tiny-ide-toaru.bin "$W/bin/tiny-ide"

echo "== /extras/cmini-src (sources of cmini and pasm)"
CS=$B/arm64/cmini-src
rm -rf "$CS"
OUT="$CS" "$DIR/mkguest.sh" > /dev/null
cp -a "$CS" "$W/extras/cmini-src"
mkdir -p "$W/extras/cmini-src/selfhost"
cp "$DIR/selfhost/calloc_zero.c" "$DIR/selfhost/setjmp_alias.asm" "$W/extras/cmini-src/selfhost/"
cp "$TOP/toaruos-tools/cmini-aarch64.c" "$W/extras/cmini-src/selfhost/"

echo "== /extras/cstencils (sources + unity.cc)"
rm -rf "$W/extras/cstencils"
(cd "$TOP" && tar --exclude='cstencils/rtl' -cf - cstencils) | tar -xf - -C "$W/extras"
cat > "$W/extras/cstencils/unity.cc" <<'UNITY'
/* unity.cc - cstencils as one translation unit */
#include "utils/inf.cc"
#include "utils/str.cc"
#include "utils/conv.cc"
#include "utils/envio.cc"
#include "utils/textio.cc"
#include "elem.cc"
#include "fact.cc"
#include "field.cc"
#include "flexible.cc"
#include "stencil.cc"
#include "code.cc"
#include "main-code.cc"
UNITY

echo "== /extras/mini-commander/src and /extras/tiny-ide/src"
MCS=$W/extras/mini-commander/src
mkdir -p "$MCS/cmini-toaru"
cp "$TOP"/mini-commander/*.c "$TOP"/mini-commander/*.h "$TOP/mini-commander/LICENSE" "$TOP/mini-commander/README.md" "$MCS/"
cp "$TOP/mini-commander/cmini-toaru/cmini_libc.h" "$MCS/cmini-toaru/"
cp -r "$DIR/cmini-curses" "$MCS/curses"
rm -rf "$MCS/curses/tests"
cp "$DIR/selfhost/calloc_zero.c" "$MCS/"
TIS=$W/extras/tiny-ide/src
mkdir -p "$TIS"
cp "$TOP"/tiny-ide/*.c "$TOP"/tiny-ide/*.h "$TOP/tiny-ide/README.md" "$TIS/"
cp -r "$TOP/tiny-ide/toaru-cmini" "$TIS/toaru-cmini"
cp -r "$DIR/cmini-curses" "$TIS/curses"
rm -rf "$TIS/curses/tests"
cp "$DIR/selfhost/calloc_zero.c" "$TIS/"

echo "== /extras/build-new-cmini.sh, build-new-mc.sh, build-new-tiny-ide.sh (inside ToaruOS)"
cat > "$W/extras/build-new-tiny-ide.sh" <<'SH'
#!/bin/sh
# build-new-tiny-ide.sh - /bin/cmini (cmini-translate + TinyCC) builds tiny-ide inside ToaruOS
echo "== 1. /extras/new-tiny-ide"
mkdir -p /extras/new-tiny-ide
rm -rf /extras/new-tiny-ide
mkdir -p /extras/new-tiny-ide/obj
cd /extras/tiny-ide/src
echo "== 2. /bin/cmini -c (C-- -> C -> TinyCC -c)"
/bin/cmini -L /lib -I curses -I toaru-cmini -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-tiny-ide/obj/main.o main.c
/bin/cmini -L /lib -I curses -I toaru-cmini -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-tiny-ide/obj/app.o app.c
/bin/cmini -L /lib -I curses -I toaru-cmini -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-tiny-ide/obj/editor.o editor.c
/bin/cmini -L /lib -I curses -I toaru-cmini -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-tiny-ide/obj/runner.o runner.c
/bin/cmini -L /lib -I curses -I toaru-cmini -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-tiny-ide/obj/ui.o ui.c
/bin/cmini -L /lib -I curses -I toaru-cmini -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-tiny-ide/obj/dialogs.o dialogs.c
/bin/cmini -L /lib -I curses -I toaru-cmini -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-tiny-ide/obj/curses8.o curses/curses8.c
/bin/cmini -L /lib -I curses -I toaru-cmini -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-tiny-ide/obj/glue.o curses/glue.c
/bin/cmini -L /lib -I /extras/cmini-toaru/include -c /extras/new-tiny-ide/obj/calloc_zero.o calloc_zero.c
echo "== 3. link (tcc, ToaruOS libc + cminirt.o)"
/extras/tcc/bin/tcc -w -o /extras/new-tiny-ide/tiny-ide-toaru.bin /extras/new-tiny-ide/obj/main.o /extras/new-tiny-ide/obj/app.o /extras/new-tiny-ide/obj/editor.o /extras/new-tiny-ide/obj/runner.o /extras/new-tiny-ide/obj/ui.o /extras/new-tiny-ide/obj/dialogs.o /extras/new-tiny-ide/obj/curses8.o /extras/new-tiny-ide/obj/glue.o /extras/new-tiny-ide/obj/calloc_zero.o /extras/cmini-toaru/lib/cminirt.o
ls -l /extras/new-tiny-ide/tiny-ide-toaru.bin
echo "== done: /extras/new-tiny-ide/tiny-ide-toaru.bin"
SH
chmod 755 "$W/extras/build-new-tiny-ide.sh"
cat > "$W/extras/build-new-mc.sh" <<'SH'
#!/bin/sh
# build-new-mc.sh - /bin/cmini (cmini-translate + TinyCC) builds mini-commander inside ToaruOS
echo "== 1. /extras/new-mc"
mkdir -p /extras/new-mc
rm -rf /extras/new-mc
mkdir -p /extras/new-mc/obj
cd /extras/mini-commander/src
echo "== 2. /bin/cmini -c (C-- -> C -> TinyCC -c)"
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/mc.o mc.c
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/cmd.o cmd.c
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/operations.o operations.c
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/dialog.o dialog.c
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/filelist.o filelist.c
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/init.o init.c
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/panel.o panel.c
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/ui.o ui.c
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/view_edit.o view_edit.c
/bin/cmini -L /lib -I cmini-toaru -I curses -I /extras/cmini-toaru/include -D TOARU_CMINI=1 -D calloc=cm_calloc -c /extras/new-mc/obj/progress.o progress.c
/bin/cmini -L /lib -I curses -I /extras/cmini-toaru/include -c /extras/new-mc/obj/curses8.o curses/curses8.c
/bin/cmini -L /lib -I /extras/cmini-toaru/include -c /extras/new-mc/obj/glue.o curses/glue.c
/bin/cmini -L /lib -I /extras/cmini-toaru/include -c /extras/new-mc/obj/calloc_zero.o calloc_zero.c
echo "== 3. link (tcc, ToaruOS libc + cminirt.o)"
/extras/tcc/bin/tcc -w -o /extras/new-mc/mc-toaru.bin /extras/new-mc/obj/mc.o /extras/new-mc/obj/cmd.o /extras/new-mc/obj/operations.o /extras/new-mc/obj/dialog.o /extras/new-mc/obj/filelist.o /extras/new-mc/obj/init.o /extras/new-mc/obj/panel.o /extras/new-mc/obj/ui.o /extras/new-mc/obj/view_edit.o /extras/new-mc/obj/progress.o /extras/new-mc/obj/curses8.o /extras/new-mc/obj/glue.o /extras/new-mc/obj/calloc_zero.o /extras/cmini-toaru/lib/cminirt.o
ls -l /extras/new-mc/mc-toaru.bin
echo "== done: /extras/new-mc/mc-toaru.bin"
SH
chmod 755 "$W/extras/build-new-mc.sh"
cat > "$W/extras/build-new-cmini.sh" <<'SH'
#!/bin/sh
# build-new-cmini.sh - /bin/tcc rebuilds cmini-translate.bin and the cmini.bin driver of
# aarch64 from /extras/cmini-src (the cmini sources are plain C; no gcc needed)
echo "== 1. /extras/new-cmini"
mkdir -p /extras/new-cmini
rm -rf /extras/new-cmini
mkdir -p /extras/new-cmini/obj
mkdir -p /extras/new-cmini/bin
mkdir -p /extras/new-cmini/lib
cd /extras/cmini-src
echo "== 2. cmini-translate.bin (tcc)"
/extras/tcc/bin/tcc -w -DUSE_LEXER -I cmini -c -o /extras/new-cmini/obj/translate_drv.o cmini/translate_drv.c
/extras/tcc/bin/tcc -w -DUSE_LEXER -I cmini -c -o /extras/new-cmini/obj/front.o cmini/front.c
/extras/tcc/bin/tcc -w -DUSE_LEXER -I cmini -c -o /extras/new-cmini/obj/translate.o cmini/translate.c
/extras/tcc/bin/tcc -w -DUSE_LEXER -I cmini -c -o /extras/new-cmini/obj/decl.o cmini/decl.c
/extras/tcc/bin/tcc -w -DUSE_LEXER -I cmini -c -o /extras/new-cmini/obj/expr.o cmini/expr.c
/extras/tcc/bin/tcc -w -DUSE_LEXER -I cmini -c -o /extras/new-cmini/obj/stat.o cmini/stat.c
/extras/tcc/bin/tcc -w -DUSE_LEXER -I cmini -c -o /extras/new-cmini/obj/sem.o cmini/sem.c
/extras/tcc/bin/tcc -w -DUSE_LEXER -I cmini -c -o /extras/new-cmini/obj/util.o cmini/util.c
/extras/tcc/bin/tcc -w -DUSE_LEXER -I cmini -c -o /extras/new-cmini/obj/lexer.o cmini/lexer.c
/extras/tcc/bin/tcc -w -o /extras/new-cmini/bin/cmini-translate.bin /extras/new-cmini/obj/translate_drv.o /extras/new-cmini/obj/front.o /extras/new-cmini/obj/translate.o /extras/new-cmini/obj/decl.o /extras/new-cmini/obj/expr.o /extras/new-cmini/obj/stat.o /extras/new-cmini/obj/sem.o /extras/new-cmini/obj/util.o /extras/new-cmini/obj/lexer.o
echo "== 3. cmini.bin (driver)"
/extras/tcc/bin/tcc -w -o /extras/new-cmini/bin/cmini.bin selfhost/cmini-aarch64.c
echo "== 4. runtime and headers"
/extras/tcc/bin/tcc -w -I cmini -Dcalloc=cm_calloc -c -o /extras/new-cmini/lib/cminirt.o cmini/cminirt.c
cp /extras/cmini-toaru/lib/calloc_zero.o /extras/new-cmini/lib/calloc_zero.o
cp /extras/cmini-toaru/lib/cminirt.h /extras/new-cmini/lib/cminirt.h
cp -r /extras/cmini-toaru/include /extras/new-cmini/include
echo "== 5. check: jezdec.cc"
/extras/new-cmini/bin/cmini.bin -L /lib -I /extras/new-cmini/include -o /tmp/new-jezdec /extras/cmini-toaru/tests/examples/jezdec.cc
/tmp/new-jezdec
echo "RC=$?"
ls -l /extras/new-cmini/bin
echo "== done: /extras/new-cmini"
SH
chmod 755 "$W/extras/build-new-cmini.sh"

cat > "$W/extras/cmini-tests.sh" <<'SH'
#!/bin/sh
# cmini-tests.sh - /bin/cmini (cmini-translate + TinyCC) on the C-- examples in ToaruOS aarch64
echo "== 1. /bin/cmini: jezdec.cc"
/bin/cmini -L /lib -I /extras/cmini-toaru/include -o /tmp/g-jezdec /extras/cmini-toaru/tests/examples/jezdec.cc
/tmp/g-jezdec
echo "RC=$?"
echo "== 2. /bin/cmini: dama.cc"
/bin/cmini -L /lib -I /extras/cmini-toaru/include -o /tmp/g-dama /extras/cmini-toaru/tests/examples/dama.cc
/tmp/g-dama
echo "RC=$?"
echo "== 3. /bin/cmini: classes.cc"
/bin/cmini -L /lib -I /extras/cmini-toaru/include -o /tmp/g-classes /extras/cmini-toaru/tests/examples/classes.cc
/tmp/g-classes
echo "RC=$?"
echo "== 4. /bin/cmini: avl.cc"
/bin/cmini -L /lib -I /extras/cmini-toaru/include -o /tmp/g-avl /extras/cmini-toaru/tests/examples/avl.cc
/tmp/g-avl
echo "RC=$?"
echo "== 5. /extras/build-examples.sh (examples via tcc, pretranslated C)"
sh /extras/build-examples.sh
echo "== done"
SH
chmod 755 "$W/extras/cmini-tests.sh"

UNPACK=$(mktemp -d "$OUT/unpack.XXXXXX")
if $HAVE_FAKEROOT
then
    echo "== repacking the release ramdisk under fakeroot"
    fakeroot -- bash -c '
        set -eu
        W="$1"; BASE="$2"; PUSH="$3"; OUT="$4"
        gzip -dc "$BASE" | tar --same-owner -xf - -C "$W"
        cp -a "$PUSH/." "$W/"
        find "$W/extras" -exec chown 1000:1000 {} +
        ( cd "$W" && find . -mindepth 1 -maxdepth 1 -printf "%P\0" |
            tar --null --numeric-owner -cf - -T - ) | gzip -9 -n > "$OUT"
    ' repack "$UNPACK" "$BASE" "$W" "$B/ramdisk-a64.tgz"
else
    # the same fallback as /abc/tiny/tests/run-arm64.sh: flat owners, sudo stays broken
    echo "== repacking the release ramdisk without fakeroot (owners flattened)"
    gzip -dc "$BASE" | tar --same-owner -xf - -C "$UNPACK"
    cp -a "$W/." "$UNPACK/"
    ( cd "$UNPACK" && find . -mindepth 1 -maxdepth 1 -printf "%P\0" |
        tar --null --owner=1000 --group=1000 -cf - -T - ) | gzip -9 -n > "$B/ramdisk-a64.tgz"
fi
rm -rf "$UNPACK"

install -m 644 "$REL/misaka-kernel" "$B/kernel-a64"
install -m 755 "$REL/bootstub" "$OUT/bootstub-a64"
rm -rf "$W"
echo "== done: $B/ramdisk-a64.tgz, $B/kernel-a64, $OUT/bootstub-a64"
