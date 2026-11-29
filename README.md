# CMini - a small C compiler with classes

CMini is a compiler for a subset of C++:

- classes
- single inheritance
- references
- predefined types `Sequence<T>`, `Dictionary<K,V>` and `std::string`

- Generates x86-64 code.
- Translates the source text to plain C (`cmini-translate.bin -C`).

- ToaruOS: CMini and PAsm run inside the ToaruOS hobby operating system. `toaruos-tools/selfhost.sh`
  cross-compiles them with CMini itself, with no TinyCC and no `-C` translation.
- The ToaruOS ramdisk contains mini-commander (a two-panel file manager, 8-bit ncurses port) and
  tiny-ide (a small IDE). Both are built by CMini (`build-toaru-cmini.sh`) and placed in `/extras`,
  with the links `/bin/mc`, `/bin/tiny-ide` and `/bin/cmini`.
- `tests/run-toaru.sh` starts ToaruOS in a QEMU window with these tools (needs a graphical display).
  Its build steps run only when the output is missing.
- CMini compiles itself inside ToaruOS: `/extras/build-new-cmini.sh` builds `/extras/new-cmini`
  with the installed CMini (no gcc), and that compiler reproduces itself byte for byte.
  (The former crash "`TextAdd` after `realloc`" was a code generator bug: a local initializer
  `{ ... }` stored `int` members as 8 bytes and cleared the neighbouring variable.)

The code generator `instr.c` produces the x86-64 code (`cmini.bin`), and `translate.c` translates the source to plain C (`cmini-translate.bin`). Both files were written by AI.

It is written in C and compiles itself (self-hosting).

PAsm is the assembler it uses. It reads the assembler text and writes ELF64,
Windows PE or COFF object files and runnable programs.

The development history is in [CHANGELOG.txt](CHANGELOG.txt).

## What CMini can translate

The sources in `tests/examples/*.cc` show the supported language. Most of them
are compiled, run and their output is compared with `tests/examples/expected/`
(`tests/build-test.sh`).

A short example, classes from `tests/examples/dyncast.cc` (abridged):

```cpp
class Shape                              /* abstraktni */
{
   public:
      int id;
      Shape () { id = 0; }
      virtual double area () = 0;
      virtual const char * name () { return "shape"; }
      virtual ~Shape () { }
};

class Circle : public Shape
{
   public:
      double r;
      Circle () { r = 1; }
      double area () { return 3 * r * r; }
      const char * name () { return "circle"; }
};
```

CMini does not support general templates. It supports the built-in types
`string`, `Sequence<T>` and `Dictionary<K,V>`, which need no header and no
template declaration. A small example:

```cpp
#include <stdio.h>
#include <string>
using namespace std;

int main ()
{
    Sequence <string> words;
    words.add ("alpha");
    words.add ("beta");
    words.add ("alpha");

    Dictionary <string, int> count;
    for (string w : words)
        count [w] ++;

    printf ("%d words, %d distinct\n", (int) words.size (), (int) count.size ());
    printf ("alpha: %d\n", count.get ("alpha"));
    printf ("second: %s\n", words [1].c_str ());
    return 0;
}
```

Output with `cout` and `cerr` is translated to `printf` and `dprintf` (see
`tests/examples/cout.cc`). The rest of the C++ library is not available: from
`namespace std` only `string` is supported, so `fstream` and general iostream
streams are rejected by the compiler.

Compile and run the whole `dyncast.cc` (`cmini.bin` runs the program at once and
prints `main returned N`). Its output is compared with `tests/examples/expected/dyncast.txt`:

```sh
./cmini/cmini.bin tests/examples/dyncast.cc
```

| Source | Shows |
|---|---|
| `quicksort.cc`, `heapsort.cc` | arrays, references, recursion, `inline` |
| `dama.cc`, `jezdec.cc`, `avl.cc`, `btree.cc`, `veze.cc` | structs, pointers, `new`, constructors |
| `classes.cc`, `dyncast.cc` | inheritance, virtual methods, `dynamic_cast` |
| `dtors.cc` | destructors, objects by value |
| `floats.cc` | `float`, `double` (SSE2) |
| `pointers.cc` | pointers and function pointers |
| `strings.cc` | `std::string` |
| `sequence.cc`, `dictionary.cc` | `Sequence<T>`, `Dictionary<K,V>` |
| `cout.cc` | `cout << a << b << endl;` |
| `preproc.cc` | `#include`, `#define` (with `LEXER=lexer`) |
| `intmodel.cc`, `chars.cc` | integer and character types |
| `objcopy.cc`, `multi/` | several source files (object files, linking) |

## Build and tests

Build everything (creates `asm/pasm.bin`, `asm/libpasm.a`, `cmini/cmini.bin`, ...):

```sh
python3 cmini-makefiles.py      # generates Makefile (once, or after adding files)
make
```

Quick test set (about 1 minute):

```sh
make test-quick
```

Complete set without ToaruOS in QEMU:

```sh
make test-all
```

ToaruOS in QEMU (needs qemu and the ToaruOS image):

```sh
make test-toaru-all
```

Variants of the build (system asmjit, lexer with preprocessor) and the details
of each script are in chapter 0 of [CHANGELOG.txt](CHANGELOG.txt).

## Compiling a single file

Full list of switches: `./cmini/cmini.bin -h`.

```sh
./cmini/cmini.bin -o prog prog.cc      # executable prog, assembler text prog.asm, listing prog.lst
./cmini/cmini.bin -V -o prog prog.cc   # -V: also print the listing prog.lst to stdout (same as -v)
./cmini/cmini.bin -c prog.o prog.cc    # ELF64 object file (for gcc / glibc)
./cmini/cmini.bin -n -o prog prog.cc   # -n: no forward use of class members (also for cmini-translate.bin)
make -C cmini cmini-translate.bin      # the translator is not part of "make all"
./cmini/cmini-translate.bin -C prog.cc # translate CMini to C (output to stdout, -o out.c)
./asm/pasm.bin -e prog.asm             # assemble an assembler file to an executable
```

## Directories

| Directory | Contents |
|---|---|
| `cmini/` | the compiler: lexer, parser (`decl.c`, `expr.c`, `sem.c`), generator `instr.c` (`cmini.bin`), translator to C (`translate.c`, `cmini-translate.bin`), runtime (`cminirt.c`) |
| `asm/` | the assembler PAsm and its library `libpasm.a`, tests in `asm/tests` |
| `tests/` | test scripts (`01-06`, `build-*.sh`, `output.sh`), `tests/examples/*.cc` with expected outputs in `tests/examples/expected/` |
| `toaruos-tools/` | CMini and PAsm for the ToaruOS operating system (guest sources, `check.sh`) |
| `_output/` | files for students, created by `make vystup` (not in backups) |
| `_build/` | object files and test outputs (created by `make`, removed by `make clean`) |

## More

- [ZASADY.md](ZASADY.md) - project rules: generated vs hand-written Makefiles, `_import` / `_build` / `_output`, tests, ISO and fakeroot
- [CHANGELOG.txt](CHANGELOG.txt) - history of changes, chapter by chapter
- [asm/README.txt](asm/README.txt) - the assembler PAsm (16/32/64 bit, PE, COFF, ELF)
- [toaruos-tools/README.md](toaruos-tools/README.md) - the ToaruOS version
