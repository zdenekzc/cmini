# cstencils2 (c-stencils)

Generator for stencil code, the newer version of `../cstencils` (taken from the
c-stencils project, HEAD `d62ae7b`). An input file in the `.t` language (for
example `example/list.t`) is translated into a C++ header `.hpp` and
implementation `.cpp`. Like `../cstencils` it is written in CMini: cmini compiles
it (`tests/compile-cstencils2.sh`) and the output is the same as from the g++
build.

## Files shared with cstencils

Only the files changed by the new version are kept here: `code.cc`, `code.h`,
`code-impl.cc`, `code-input.cc`, `stencil.cc` and the new `template.cc`,
`template.h`. The other sources, `utils/` and `example/list-hardcoded.t` are
symbolic links into `../cstencils`. The links are in this directory on purpose:
a quoted `#include "code.h"` is looked up first in the directory of the
including file, so `field.cc` or `stencil.h` reached through a link here get the
new `code.h` (with `-I ../cstencils` they would get the old one).

## Structure

- the translator (`code*.cc`, `elem*.cc`, `fact.cc`, `field.cc`, `template.cc`,
  ...) and `main-code.cc`, the command-line driver (`list.t` => `list.hpp`,
  `list.cpp`)
- `utils/` - support library (strings, text input/output, error handling)
- `win/` - Qt GUI: each opened source file gets its own tab (`openSource`);
  the Run action translates the text of the current tab into
  `_output/cstencils/<name>.hpp` and `<name>.cpp`; compiler messages are shown
  in the info panel (not compiled by cmini)
- `example/` - `list.t` (generated from templates, opened at start),
  `stencil.t` (the stencil file with the templates), `list-hardcoded.t` (the
  same classes without the `stencil` statement: hardcoded stencils)

## Templates

A `.t` file with the `stencil "stencil.t";` statement is generated from the
templates of the stencil file (see `example/stencil.t`): substitution
variables (`$Name`), loops over attributes, lists and enum values
(`@attr`, `@list`, `@listof`, `@value`) and type templates inserted at
`@call <section>` points. The templates drive the linked list machinery,
the text read/write functions, the call functions and the browse
methods (`properties`, `subitems`). Without the statement
the hardcoded stencils are used (including JSON and XML IO).

## Changes for cmini

`template.cc` and `template.h` use the containers built into cmini
(`Sequence <T>`, `Dictionary <K, V>`; for g++ `utils/containers.h`) instead of
`vector` and `map`. Their values are 8-byte slots only, so the sections and
template bodies are kept by pointer (`Dictionary <string, TemplateSection *>`,
`Dictionary <string, TemplateBody *>`). Also no `std::min`, no
`string (n, c)` and no default argument of a class type. The other files of the
new version needed no change.

## Build

cmini (the command-line translator, see `tests/compile-cstencils2.sh`):

    cmini.bin -I . -I utils -I ../cmini/ownheaders -c x.o x.cc   # every unit
    gcc -no-pie *.o cminirt.o -o code-cmini

The units are `main-code elem fact field flexible stencil template code` and
`utils/conv envio inf str textio`; the other `.cc` files are fragments included
by `code.cc` and `elem.cc`.

g++ and Qt 5 (qmake): the GUI `c-stencils.bin`

    qmake-qt5 c-stencils.pro
    make

and the command-line translator `cstencil-cli.bin`
(`cstencil-cli.bin [--output-dir DIR] [-h header] [-c code] input.t`):

    qmake-qt5 stencils-cli.pro
    make

## Run

Start the GUI from this directory (paths such as `example/list.t` and
`_output/cstencils` are relative to it). Open a `.t` file (File > Open), press Run.
