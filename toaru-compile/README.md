# ToaruOS sources given to cmini

2026-12-16. The experiment: what happens when the C sources of ToaruOS 2.3.2
(https://github.com/klange/toaruos) are given to **cmini**, and whether the
resulting programs run. Unlike the earlier try with cmm (the directory
`toaru-compile` of `/abc/compiler`, nothing linked or run there), cmini both
compiles the sources into working programs and runs them in ToaruOS - see
"Running in ToaruOS" below.

The sources: `_import/toaruos-src` (the clone v2.3.2 that `/abc/tiny` keeps in
`_import/download/toaruos-src`, copied here). `TOARU_SRC` for another tree.

| file | |
|---|---|
| `try-cmini.sh` | every `.c` of the given directories through `cmini.bin -c`; table of the first errors; results in `_build/toaru` (X.o, X.log, summary.txt) |
| `try-tcc.sh` | the same experiment with the cross TinyCC of /abc/tiny (x86_64-toaru-tcc); results in `_build/toaru-tcc` |
| `gen-toaru.py` | for every source a flat header from the ToaruOS headers (`_build/toaru/w/<name>/toaru-cmini.h`): gcc -E -dD flattens what the source includes, the generator keeps what it uses; cmini does not read the headers of a system itself (GNU extensions it cannot handle) |
| `syscall.h` | `syscall.h` of ToaruOS with the inline assembly of the system calls replaced: `DEFN_SYSCALLn` calls `__cm_syscall0` .. `__cm_syscall5` |
| `toaru-rt.asm` | those functions in the syntax of pasm (the moves of the gcc constraints, then `syscall`); `pasm -c toaru-rt.asm` |
| `gas2pasm.py` | a `.S` file of the GNU assembler (AT&T syntax) rewritten to the syntax of pasm (taken from `/abc/compiler/toaru-compile`) |

## What compiles (`sh toaru-compile/try-cmini.sh`)

| directory | compiled by cmini (object written) | note |
|---|---|---|
| libc | 133 of 167 | cmm: 129 |
| lib | 15 of 35 | menu.h (Plan 9 struct embedding), SSE intrinsics |
| apps | 63 of 143 | |
| linker | 0 of 1 | `ld`-like linker: heavy C99 |
| kernel (x86_64) | 23 of 57 | inline assembly of the kernel itself |
| modules | 0 of 16 | `__volatile__`, `process_t` of the kernel module ABI |

"Compiled" means cmini wrote an object. What stops the others (first error of a
source, the words of cmini):

* **Inline assembly of gcc** `asm volatile ("...")` - the kernel, memcpy/memset,
  setjmp, x87 math. Partly replaced: the system calls (the functions of
  `toaru-rt.asm` above), the rest would need more of `toaru-rt.asm`.
* **Functions with `...`**: cmini has no `va_arg` - printf, scanf, open, fcntl.
* **C99 initializers**: `.field = value`, `[INDEX] = value` (strerror,
  localeconv), an array without a size in an initializer (`struct option
  long_opts[] = {...}`), compound literals `(T){...}`.
* **One namespace** for struct tags, enum values and functions of cmini:
  `struct stat` + `stat()`, `struct sigaction` + `sigaction()`,
  `struct dirent` + `readdir()`, an enum value `MenuEntry_Normal` + the struct
  of the same name (menu.h).
* **Plan 9 anonymous struct embedding** (`struct MenuEntry;` as a member,
  `-fplan9-extensions` of gcc): toaru/menu.h and everything using menus.
* **`restrict`** in the sources (memmove and friends), `new` as an identifier
  (a keyword of cmini - link.c), `L"..."` wide literals, `__sync_*` builtins
  (spinlock.h), compound literals `(char*[]){...}`.
* A number with too many digits (math.c), `errno` as `extern int` with TLS
  glibc (only in the host debug build).

## Running in ToaruOS

The applications that compile are also linked and run. The ToaruOS libc of the
release ISO (`/abc/tiny/_build/toaru-lib`: crt0.o crti.o crtn.o libc.a, the
script `mklibc.sh` of /abc/tiny) is linked by the static linker of pasm:

```sh
cmini/cmini.bin -I _build/toaru/w/apps_cat/include -c cat.o _import/toaruos-src/apps/cat.c
asm/pasm.bin -k cat /abc/tiny/_build/toaru-lib/{crt0.o,crti.o} cat.o \
                              /abc/tiny/_build/toaru-lib/{libc.a,crtn.o}
```

(`cmini -L dir -o cat ...` cannot be used here: in that mode cmini gives an
`extern` variable of the headers its own zero-initialized copy - `stdout`
would be NULL, fputc would crash. Through `-c` + `pasm -k` the undefined
references `stdout`, `optind`, `errno` are resolved by libc.a, which is the
right thing for the sources of ToaruOS.)

In ToaruOS 2.3.2 in QEMU (the ramdisk of the ISO with the programs under
`/extras/cmini-toaru`, booted by `toaruos-tools/toaru-vm.sh`), each program
was compared with the original binary of the system - **the outputs are
byte-identical** (`cmp` in the guest):

| program | of ToaruOS sources | against |
|---|---|---|
| cat | apps/cat.c | /bin/cat (both read /etc/motd) |
| head | apps/head.c | /bin/head -n 3 |
| wc | apps/wc.c (+lib/decodeutf8.c) | /bin/wc |
| strings | apps/strings.c | /bin/strings |
| basename | apps/basename.c | /bin/basename |

Also `libc/unistd/write.c` - a source of the libc itself - was compiled by
cmini (its `DEFN_SYSCALL3(write, ...)` is the `__cm_syscall3` of toaru-rt.o)
and linked in place of the `write` of libc.a: the program wrote its message
through it in the guest.

## The assembler

For the `.S` files of ToaruOS, `gas2pasm.py` rewrites the AT&T syntax to
pasm; pasm of this repository was extended for them (the same changes as
`/abc/compiler/asm` made for cmm, ported 2026-12-16; `asm/tests/test-system.sh`
compares every instruction with the GNU assembler - 88 the same):

* system instructions: `wrmsr`, `rdmsr`, `rdtsc`, `rdtscp`, `cpuid`, `ud2`,
  `wbinvd`, `pause`, `swapgs`, `iretq`, `sysret`, `sysretq`, `pushfq`,
  `popfq`, `invlpg`, `fxsave`, `fxrstor`, `ldmxcsr`, `stmxcsr`, `rdfsbase`,
  `rdgsbase`, `wrfsbase`, `wrgsbase`;
* `mov crN, reg` / `mov reg, crN` (and `drN`) in the 64 bit mode, with the
  prefix REX for `r8` - `r15` and `cr4`, `cr8`;
* the coprocessor in the 64 bit mode (`.x64` selects the 80387 too; FWAIT
  only before the waiting forms - FINIT, FCLEX, ...), `faddp`, `fmulp`, ...
  without operands;
* a segment named as a section (`.init segment`) is the section of that name,
  `.init` and `.fini` are code (crti.S, crtn.S).

Converted and assembled (`pasm -c`): `libc/arch/x86_64/crt0.S` - the bytes of
.text are **identical** with the GNU assembler; `crti.S`, `crtn.S` - the same
sections `.init` / `.fini` and instructions; `kernel/arch/x86_64/irq.S` - the
same instructions, only the jumps are 5 bytes long where GNU as shortens them
to 2.

## What cmini would need for the graphical desktop

What "ToaruOS with a graphical desktop" can mean, in three levels of difficulty.
The linking itself already works (static, `pasm -k`, the ramdisk of "Running in
ToaruOS"), so only the compiler is in the way.

### A. The graphical session compiled by cmini (libc and kernel from the ISO) - the realistic goal

The userland of the desktop: compositor, glogin, init, panel, terminal + the
libraries lib/ (yutani, graphics, text, kbd, decorations, menu, termemu, ...).
What stops them today (the first errors of try-cmini.sh), by impact:

| cmini lacks | blocks (first error of the source) | effort |
|---|---|---|
| one namespace for struct tags, functions and variables of C (struct stat vs stat(), a variable tm vs struct tm, an enum value vs a struct) | terminal, panel, menu, stat, sigaction, strftime, graphics | middle - the symbol table (decl.c) |
| Plan 9 anonymous struct embedding (struct MenuEntry; as a member, -fplan9-extensions) | everything using toaru/menu.h | middle - parser + generator |
| preprocessor: macros with `...` and `##__VA_ARGS__` (GNU variadic macros - toaru/trace.h TRACE) | done - the variadic macros worked, only an empty `, ## __VA_ARGS__` left the comma; glogin and live-session now compile | done |
| `__attribute__((...))` in the sources (packed, constructor, malloc, unused) | done - skipped in the lexer (syntax only; packed/aligned is not applied); icon_cache.c, png.c, text.c compile, graphics.c now stops at `(gfx_matrix_t){...}` | done |
| C99 initializers: `.field =`, `[INDEX] =`, an array without a size in an initializer, compound literals | stdio.c, localeconv, about-dialog, elf64, graphics.c (now), init (compound literal) | middle - decl.c + sizes in instr.c |
| string literals over 255 characters (STR_SIZE of lex.h) | done - STR_SIZE 8192; compositor.c now stops at `yutani_options` (a variable with a C99 initializer in the flat header) | done |
| `va_arg` / function definitions with `...` | yutani.c:613 (a bystander of yutani), all of libc printf (level B) | bigger - the register save area of SysV in instr.c |
| `L"..."` wide literals | termemu | small |
| compound literals `(char*[]){...}` | init (start_options) | small |
| SSE intrinsics `_mm_*` (emmintrin.h) | jpeg (graphics.c only includes it in a debug path) | big - or a C decoder (inflate.c compiles) |
| pointer && string (assert(x && "msg")) | lib/list.c and everything with assert | small |
| flexible array member `T m[];` of a structure | done - instr.c structBytes (text.c, decorations.c compile; lib 10 -> 15 of 35) | done |

(The flat header generator has gaps of its own, not cmini: rline.c quote-includes
"rline.h" (with __toaru__ it would include <toaru/rline.h>); sort needs
lib/list.c; compositor.c needs yutani_options - a header variable with a C99
initializer.)

### B. The whole userland including libc compiled by cmini

Besides A: `va_arg` in the generator (printf, scanf, open), the inline assembly
of libc replaced (memcpy/memset: rep movsb, setjmp, x87 of math.c - either C
versions, or inline asm in cmini with the syntax of pasm, which would help the
kernel too), `__builtin_inf`/`__builtin_nan`, long decimal literals.

### C. The kernel and the modules compiled by cmini (the whole OS from one compiler)

The hardest part (23 of 57 kernel sources today, the boot files not among
them): inline assembly everywhere (context switch, IRQ stubs, lgdt/lidt, I/O
ports), `__seg_gs` addressing of this_core, `__sync_*` atomics, bit fields
(shm.c, page descriptors of mmu.c), the link layout of the kernel (higher
half 0xFFFFFFFF80000000, the multiboot header - the pasm linker writes only
ET_EXEC from 0x3F000000 today), bootstrap.S in 16/32 bit code (pasm has
USE16/USE32, gas2pasm does not convert .code16/.code32).

## The kernel built by tcc + cmini + pasm

The other half of the experiment: the kernel of ToaruOS 2.3.2 itself, built
by cmini where it can (19 of the 57 `.c` files) and by the cross TinyCC for
the rest (38; it reads the ToaruOS headers and knows the simple inline
assembly of `ports.c`), with the inline assembly replaced by functions of
`kernel-rt.asm` and the startup rewritten in `bootstrap.pasm` /
`ap-bootstrap.pasm` (the pasm assembler). `build-kernel.sh` builds it all:

```sh
make -C cmini; make -C asm          # cmini.bin, pasm.bin
# _import/toaruos-src = the v2.3.2 sources, _import/toaruos-2.3.2.iso = the ISO
(cd /abc/tiny && ./scripts/mklibc.sh && ./scripts/mktcc.sh)   # cross tcc
sh toaru-compile/build-kernel.sh    # _build/toaru-kernel/{kernel.mb,ramdisk.tgz}
qemu-system-x86_64 -accel kvm -M pc -m 1024 -smp 2 \
  -kernel _build/toaru-kernel/kernel.mb -initrd _build/toaru-kernel/ramdisk.tgz \
  -append 'root=/dev/ram0 migrate start=--headless' -vga std \
  -audiodev none,id=snd0 -device AC97,audiodev=snd0 -netdev user,id=n0 -device e1000,netdev=n0 \
  -fw_cfg name=opt/org.toaruos.bootmode,string=headless \
  -fw_cfg name=opt/org.toaruos.gettyargs,string='-a root /dev/ttyS1 115200 linux' \
  -display none -serial file:ttyS0.log -serial mon:stdio
```

(`toaruos-tools/toaru-vm.sh` with `KERNEL` and `INITRD` set does the same and
gives the root shell on the serial line; `-append ... debug` keeps the kernel
early log on COM1.)

What is in there: `patch-kernel.py` replaces `__seg_gs`/`this_core` by a GS
base read, the inline assembly of the C sources by calls into `kernel-rt.asm`
(`wrmsr/rdmsr/rdtsc`, `lgdt/lidt`, `fxsave/fxrstor`, `iretq` to user mode,
atomics, the FPU setup), the PIT one-shot calibration of the TSC, the
`COMPILER_VERSION` and the dummy `limits.h`; `gas2pasm.py` converts `irq.S`;
`symbols.pasm` is the kernel symbol table like `gensym.krk`; the link is
GNU `ld` with the `link.ld` of ToaruOS plus `.bootstrap64`.

State (2026-12-18): the kernel boots with the root filesystem from the ISO
ramdisk, runs `init`, its `/etc/startup.d` scripts (`esh`, fork/exec, COW
page faults, the dynamic linker `ld.so`, `migrate`, ...) and reaches the
headless serial shell (`uname -a`, `cat /etc/motd`, `ps` work; the userland
binaries are the stock ones of the release ISO, not compiled by cmini). The
two bugs that were in the way of the user mode:

* `process_t` layout: `fp_regs` is `__attribute__((aligned(16)))`; tcc keeps
  the attribute, cmini's flat headers drop it, so the two compilers saw
  `fp_regs` at 0x160 vs 0x158 (everything after it in `process_t` shifted).
  cmini-compiled `user.c` called `__arch_fxsave` with an address ending in
  0x158 -> #GP on the unaligned FXSAVE area. `patch-kernel.py` replaces the
  attribute with an explicit 8-byte pad (both compilers at 0x160; `calloc`
  of `process_t` is page-aligned).
* `__arch_iret_to_user` of `kernel-rt.asm` pushed the iretq frame at offsets
  128..160 of `struct regs`, but 15 registers + `int_no` + `err_code` put
  `rip` at 0x88, `cs` 0x90, `rflags` 0x98, `rsp` 0xa0, `ss` 0xa8 - the
  values were off by 8 (`err_code` became `rip`) -> #GP at the first `iretq`.
* cmini predefines no `__x86_64__` (the userland sources it compiles do not
  need it, the flat headers were already preprocessed by gcc). The kernel
  sources of the cmini half that test it took the aarch64 branch: `pci.c`
  read config space through `pcie_ecam_phys` (all devices 0000:0000, no
  QEMU VGA found, `lfb_resolution_x` stayed 0), `fbterm.c` returned before
  taking over the console. `build-kernel.sh` now passes `-D __x86_64__=1` to
  cmini: `/proc/framebuffer` reports the qemu driver 1440x900, `lspci` lists
  the host bridge, ISA, IDE, VGA, AC97 and e1000.
* the symbol table `symbols.pasm` was missing the `kernel_symbols_start` /
  `kernel_symbols_end` labels of `util/gensym.krk` (the link script only
  `PROVIDE`s them after the section, so both had the same value): no symbol
  was registered and the first `insmod` (now reached because `lspci` works)
  called address 0 (`args_present` of the module) in the kernel.

With these fixed, **the graphical desktop boots** (`start=live-session
vid=auto` with `-vga std`, the same QEMU command without the headless
fw_cfg/`start` change): crash-free compositor, wallpaper, panel and the
"Welcome to ToaruOS!" dialog at 1440x900 (verified with `screendump` from
the monitor, `-display none`). The userland binaries are still the stock
ones of the ISO - compiling the graphical session / libc with cmini is
still the level A goal above.

## The x86-64 kernel built by TinyCC only

`build-kernel-tcc.sh` is the variant without cmini, pasm or GCC: all 57 kernel
`.c` files are compiled by `x86_64-toaru-tcc`. GNU `as` assembles the original
`bootstrap.S` and `irq.S`, plus the GNU as versions of the runtime helpers and
AP trampoline (`kernel-rt-x86_64.S`, `ap-bootstrap-x86_64.S`); GNU `ld` uses the
ToaruOS `link.ld` because TinyCC has no linker scripts. The symbol table is
generated as `.symbols`, like `util/gensym.krk`.

```sh
sh toaru-compile/build-kernel-tcc.sh
# => _build/toaru-kernel-tcc/{kernel.mb,misaka-kernel.64,ramdisk.tgz}

WORK=$PWD/_build/toaru-tcc-vm \
KERNEL=$PWD/_build/toaru-kernel-tcc/kernel.mb \
INITRD=$PWD/_build/toaru-kernel-tcc/ramdisk.tgz \
START=headless TOARU_GUI=0 sh toaruos-tools/toaru-vm.sh start
```

`patch-kernel.py` also adds `cld` and enables SSE (`CR4.OSFXSR` and
`OSXMMEXCPT`) before `kmain` in the GNU bootstrap. TinyCC saves XMM registers in
the variadic prologue of the first `dprintf`; without this setup the kernel
raised #UD before its first serial message. The pasm bootstrap already had the
same setup.

Verified with QEMU (`-M pc`, two CPUs): the kernel reaches the `root@livecd`
serial shell; `uname -a`, `/proc/version` and `ps` work. The userland in
`ramdisk.tgz` is still the stock release ISO userland, not a TinyCC rebuild.

## The x86-64 userland built by TinyCC

`build-userland-tcc.sh` builds a separate ramdisk without taking any userland
binary from the release ISO. All C is compiled by `x86_64-toaru-tcc`: 167 libc
sources, 33 `lib` sources, 42 Kuroko library/module sources plus its interpreter
and `bim`, all 143 applications, `linker.c` and all 16 x86-64 modules. The Kuroko
and bim submodules are initialized automatically. Applications are statically
linked against the newly built `libc.a`, `libtoaru.a` and `libkuroko.a`.

```sh
sh toaru-compile/build-userland-tcc.sh
# => _build/toaru-userland-tcc/{base,ramdisk.tgz,ramdisk.igz,summary.txt}
# use with _build/toaru-kernel-tcc/kernel.mb from the previous section
```

GNU `as` handles the CRT files and `libc-rt-x86_64.S` (x87 math, `setjmp`,
atomics and missing builtins), GNU `ld` links `ld.so`, and GNU `ar` creates the
archives. TinyCC's `ar` truncates long member names and produced an incomplete
libc symbol index; this is why the binutils archiver is used instead. The patches
on the disposable source copy select the existing scalar `NO_SSE` paths, move
two nested comparators to file scope, replace x87 constraints, C11 `U"..."`,
`__VA_OPT__` and `__builtin_mul_overflow`, and rename a Kuroko `clz` helper that
collided with `libtcc1.a`. In `esh`, `qsort(commands, ...)` avoids TinyCC's
incorrect `&VLA` code (the address of the local pointer slot instead of the
array storage); the original libc quicksort remains in use. No cmini, pasm or
GCC takes part.

The module loader in the patched kernel handles TinyCC's `R_X86_64_PLT32` and
`R_X86_64_GOTPCREL` relocations. External calls get a nearby absolute-jump
trampoline through caller-saved `r11`; changing them to `PC32` is not valid
because the module arena at `0xffffffff80000000` is beyond signed 32-bit
PC-relative range from the low-linked kernel. `ramdisk.igz` is the
gzip-compressed form of the uncompressed `ramdisk.tgz`.

Verified with QEMU using the TinyCC kernel and this complete ramdisk: all
startup modules load without relocation warnings, the serial shell reaches
`root@livecd`, and `uname -a`, `/proc/version`, `ps`, `hello` and `esh -v` work.
As a control, the same TinyCC kernel also boots the stock ISO userland to the
shell.

## The ARM64 kernel built by TinyCC

`build-kernel-arm64.sh` builds the aarch64 kernel and bootstub of ToaruOS 2.3.2
from the same sources with the cross TinyCC (`toaruos-tools/mktcc-aarch64.sh`:
aarch64-toaru-tcc, host x86_64 -> aarch64): all 57 kernel `.c` files and the 3
bootstub `.c` files are compiled by TinyCC (0 gcc). The `.S` files (entry,
context, irq, bootstub/bootstrap) and the runtime helpers are assembled by GNU
`aarch64-linux-gnu-as` and linked by `aarch64-linux-gnu-ld` with the `link.ld`
of ToaruOS, because TinyCC's arm64 assembler has no system registers, `tlbi`,
`dc`/`ic` and no linker scripts:

```sh
sh toaru-compile/build-kernel-arm64.sh
# => _build/toaru-kernel-arm64/{misaka-kernel,bootstub}
```

`patch-kernel-arm64.py` (on a copy of `_import/toaruos-src`) replaces what
TinyCC does not read:

* `this_core`: TinyCC ignores `register ... asm("x18")`; `this_core` is read
  from `TPIDR_EL1` by `__arch_get_tpidr_el1` (like `__arch_get_gs` on x86),
  and `context.S` (`arch_restore_context`) uses `TPIDR_EL1` instead of `x18`.
* The system registers (`mrs`/`msr`: CNTPCT/CNTFRQ/CNTV, ESR/FAR/ELR/SPSR,
  MDSCR, CPACR, CNTKCTL, MAIR, TCR, SCTLR, VBAR, TTBR0/1, MIDR, TPIDR, DAIF),
  `tlbi vmalle1is`, `dc cvau/cvac/civac/ivac`, `ic ivau`, the `q0..q31` FPU
  save/restore and the entry to user mode (`eret`) are functions of
  `kernel-rt-aarch64.S` (GNU as).
* `__sync_*` builtins (spin locks, flags, frames) and `__builtin_clzl` are
  implemented in `kernel-rt-aarch64.S`; `smp_bootstrap`,
  `rpi_smp_exit_el2` and `arch_enter_tasklet` moved there too.
* TinyCC emits the AAPCS64 variadic prologue (`stp q0..q7`) even in the kernel,
  so entry.S/bootstrap.S enable FP/SIMD (`CPACR_EL1.FPEN`) before the first
  `dprintf` (the gcc build used `-mgeneral-regs-only` and turned the FPU on
  only for userspace).
* `limits.h` gets values (the dummy of ToaruOS) and `COMPILER_VERSION` is
  `"tcc-aarch64"`.
* `link.ld` is extended with the sections of the TinyCC objects (`.data.ro` in
  `.rodata`, `.got`/`.got.plt` in `.data`); `symbols.S` is generated like
  `util/gensym.krk` (with `kernel_symbols_start/end` in `.symbols`).

`tests/build-arm64-cmini.sh` does the whole experiment and starts QEMU
aarch64 (`-M virt -cpu cortex-a72`, TCG): it builds the cross TinyCC, the
kernel/bootstub above, `cmini-translate.bin` and `mkarm64.sh` - tiny-ide,
mini-commander and the examples are translated by cmini-translate to C and
compiled by the cross TinyCC again, the guest also gets tcc and the aarch64
sysroot in `/extras/tcc`; the release `aarch64-virt.zip` ramdisk is repacked
with that payload (`_build/ramdisk-a64.tgz`). With `START=live` (default) QEMU
opens a GTK window (ramfb, virtio tablet/keyboard); `START=headless TOARU_GUI=0`
runs without a window with the serial log in `_build/toaru-arm64-cmini-vm/ttyS0.log`.

Verified: the kernel+bootstub built by TinyCC boots the repacked ramdisk to
the `local@livecd ~$` shell prompt (TCG, ~30 s); in the guest
`/extras/tiny-ide/tiny-ide-toaru.bin -v` prints `Tiny IDE 1.0` and
`/extras/mini-commander/mc-toaru.bin -v` prints `Version 2.0`.

The aarch64 image has the same `/bin` and `/extras` layout as the x86_64
`build-toaru-cmini.sh`: `/bin/cmini`, `/bin/mc`, `/bin/tiny-ide`, `/bin/tcc`;
`/extras/cmini-toaru` (bin, include = ownheaders + cminirt.h, lib = cminirt.o +
calloc_zero.o, tests/examples), `/extras/cmini-src`, `/extras/cstencils`
(+ `unity.cc`), `/extras/examples` + `build-examples.sh`, sources of tiny-ide
and mini-commander, `build-new-cmini.sh`, `build-new-mc.sh`,
`build-new-tiny-ide.sh`, `cmini-tests.sh`. Because cmini's pasm backend emits
x86-64 only, `/bin/cmini` on aarch64 is a driver (`cmini-aarch64.c`): it runs
the native `cmini-translate.bin` (the same front-end, C-- to C) and then the
guest TinyCC with cminirt.o - the same `cmini -L /lib -I ... -o prog
source.cc` command line. E.g. `/bin/cmini -L /lib -I
/extras/cmini-toaru/include -o /tmp/j /extras/cmini-toaru/tests/examples/jezdec.cc`
builds and runs jezdec (`O.K.`).

## The same experiment with TinyCC (try-tcc.sh)

The cross TinyCC of /abc/tiny (x86_64-toaru-tcc 0.9.28-toaru, built by
mktcc.sh with the headers and libc.a of the release ISO) reads the ToaruOS
headers itself - no flat header needed:

| directory | tcc | cmini |
|---|---|---|
| libc | 160 of 167 | 133 of 167 |
| lib | 31 of 35 | 15 of 35 |
| apps | 139 of 143 | 63 of 143 |
| linker | 1 of 1 | 0 of 1 |
| kernel | 15 of 57 | 23 of 57 |
| modules | 5 of 16 | 0 of 16 |

**The graphical desktop compiles with TinyCC**: compositor, glogin, init,
panel, session, yutani, kbd, decorations, menu, ... all OK.  What fails in the
userland is small (and would be even smaller with a limits.h of values and
-I of the source root, both are artifacts of the dummy limits.h and of the
include paths, not of tcc):

* LONG_MAX / ULONG_MAX / UCHAR_MAX / CHAR_BIT undeclared (7 sources) - the
  limits.h of ToaruOS is a dummy and tcc does not predefine the values of gcc;
* `xmmintrin.h` not found (graphics.c, jpeg.c) - tcc does not ship the gcc
  intrinsic headers (the intrinsics themselves it does not have either);
* local functions (file-browser, package-manager - a gcc extension);
* setjmp.c: the AT&T opcode `jmpq`, math.c: the x87 constraint 't'.

The kernel does not go through tcc: the inline assembly of the kernel (52
sources ";' expected") - the built-in assembler of tcc knows less than gcc's.
