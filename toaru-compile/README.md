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
| `gen-toaru.py` | for every source a flat header from the ToaruOS headers (`_build/toaru/w/<name>/toaru-cmini.h`): gcc -E -dD flattens what the source includes, the generator keeps what it uses; cmini does not read the headers of a system itself (GNU extensions it cannot handle) |
| `syscall.h` | `syscall.h` of ToaruOS with the inline assembly of the system calls replaced: `DEFN_SYSCALLn` calls `__cm_syscall0` .. `__cm_syscall5` |
| `toaru-rt.asm` | those functions in the syntax of pasm (the moves of the gcc constraints, then `syscall`); `pasm -c toaru-rt.asm` |
| `gas2pasm.py` | a `.S` file of the GNU assembler (AT&T syntax) rewritten to the syntax of pasm (taken from `/abc/compiler/toaru-compile`) |

## What compiles (`sh toaru-compile/try-cmini.sh`)

| directory | compiled by cmini (object written) | note |
|---|---|---|
| libc | 133 of 167 | cmm: 129 |
| lib | 10 of 35 | menu.h (Plan 9 struct embedding), SSE intrinsics |
| apps | 52 of 143 | |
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
  long_opts[] = {...}`), a structure ending with `[]` (yutani_message).
* **`__attribute__`** in the sources (constructor, weak, malloc, packed) -
  the generator strips it from the headers, but not from the sources.
* **One namespace** for struct tags, enum values and functions of cmini:
  `struct stat` + `stat()`, `struct sigaction` + `sigaction()`,
  `struct dirent` + `readdir()`, an enum value `MenuEntry_Normal` + the struct
  of the same name (menu.h).
* **Plan 9 anonymous struct embedding** (`struct MenuEntry;` as a member,
  `-fplan9-extensions` of gcc): toaru/menu.h and everything using menus.
* **`restrict`** in the sources (memmove and friends), `new` as an identifier
  (a keyword of cmini - link.c), `L"..."` wide literals, `__sync_*` builtins
  (spinlock.h), compound literals `(char*[]){...}`.
* **String literals over 255 characters** (the `STR_SIZE` of the lexer) -
  help texts of the apps.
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
