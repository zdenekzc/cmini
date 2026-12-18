#!/usr/bin/env python3
"""gen-toaru.py - a flat header for cmini from the headers of ToaruOS (the experiment
toaru-compile/try-cmini.sh: whether cmini translates the C sources of ToaruOS).

    python3 gen-toaru.py [DIRS...]     default: libc lib apps linker
    KERNEL=1 python3 gen-toaru.py kernel       (kernel: -I the source root, _KERNEL_)

Adapted from mini-commander/cmini/gen_libc.py (cmini does not read the headers of a system:
they use GNU extensions it cannot handle).  For EVERY source of the given directories:
gcc -E -dD flattens the ToaruOS headers of _import/toaruos-src/base/usr/include that the
source includes, the generator keeps the declarations the source uses and what they depend
on and removes the words of gcc that cmini does not read.  The inline assembly of syscall.h
is replaced by toaru-compile/syscall.h (functions of toaru-rt.asm).

Writes into the output directory (default _build/toaru, environment OUT):
    w/<name>/toaru-cmini.h    the flat header of the source <dir>/<name>.c
    w/<name>/include/...     shims: every #include <...> of the source includes the flat
                             header (syscall.h, stdarg.h, ... have their own content)
    sources.txt              list of the sources with their output directories
"""
import hashlib, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(HERE)
SRC = os.environ.get("TOARU_SRC", os.path.join(TOP, "_import", "toaruos-src"))
TOARU_INC = os.path.join(SRC, "base", "usr", "include")
OUT = os.path.abspath(os.environ.get("OUT", os.path.join(TOP, "_build", "toaru")))
KERNEL = bool(os.environ.get("KERNEL"))
DIRS = sys.argv[1:] or (["kernel"] if KERNEL else ["libc", "lib", "apps", "linker"])

SPECIAL_SHIMS = {"syscall.h", "va_list.h", "_cheader.h", "stdarg.h"}
GCC_INC = subprocess.run(["gcc", "-print-file-name=include"], capture_output=True, text=True).stdout.strip()

# kernel/types.h of ToaruOS:  #define asm __asm__ / #define volatile __volatile__ -
# a macro whose name is a keyword makes every use of the word unreadable for cmini
KEYWORDS = {"asm", "volatile", "const", "signed", "unsigned", "inline", "register", "static",
            "extern", "struct", "union", "enum", "typedef", "sizeof", "return", "if", "else",
            "while", "for", "do", "switch", "case", "default", "break", "continue", "goto",
            "new", "delete", "class", "this", "true", "false", "restrict"}


def strip_comments(text):
    text = re.sub(r"//[^\n]*", "", text)
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def find_sources():
    """(output name, path, direct angle includes incl. those of local headers, local headers)
    The includes keep the order of their first occurrence in the source - a header of
    ToaruOS may use a type of another one without including it (button.h needs
    gfx_context_t of graphics.h, the caller includes graphics.h first)."""
    out = []
    for d in DIRS:
        base = os.path.join(SRC, d)
        for dirpath, _, files in os.walk(base):
            if "aarch64" in dirpath:
                continue
            for fn in sorted(files):
                if not fn.endswith(".c"):
                    continue
                p = os.path.join(dirpath, fn)
                rel = os.path.relpath(p, SRC)
                name = rel[:-2].replace("/", "_")
                includes, locals_ = [], []
                inc_seen, loc_seen = set(), set()
                queue = [p]
                seen = set()
                while queue:
                    cur = queue.pop(0)
                    if cur in seen:
                        continue
                    seen.add(cur)
                    try:
                        text = strip_comments(open(cur, encoding="utf-8", errors="replace").read())
                    except OSError:
                        continue
                    for h in re.findall(r"^\s*#include\s*<([^>]+)>", text, re.M):
                        if h not in inc_seen:
                            inc_seen.add(h)
                            includes.append(h)
                    for h in re.findall(r'^\s*#include\s*"([^"]+)"', text, re.M):
                        cand = os.path.normpath(os.path.join(os.path.dirname(cur), h))
                        if os.path.isfile(cand):
                            if cand not in loc_seen:
                                loc_seen.add(cand)
                                locals_.append(cand)
                                queue.append(cand)
                        elif os.path.isfile(os.path.join(TOARU_INC, h)):
                            # "toaru/text.h" in lib/text.c: a header of the system written
                            # as a quote include - a flat-header shim like the <...> ones
                            if h not in inc_seen:
                                inc_seen.add(h)
                                includes.append(h)
                out.append((name, p, includes, locals_))
    return out


_ECACHE = {}


def items_for(includes):
    """gcc -E -dD of the given header names (cached by the set); list of (kind, text)."""
    key = (tuple(includes), KERNEL)
    if key in _ECACHE:
        return _ECACHE[key]
    use = []
    roots = [TOARU_INC, SRC, os.path.join(SRC, "kernel")] if KERNEL else [TOARU_INC]
    for h in includes:
        if os.path.basename(h) in SPECIAL_SHIMS:
            continue
        if any(os.path.isfile(os.path.join(r, h)) for r in roots):
            use.append(h)
    src = "\n".join("#include <%s>" % h for h in use)
    tmp = os.path.join(OUT, "_gen_%d.c" % (abs(hash(key)) % 100000))
    with open(tmp, "w") as f:
        f.write(src)
    cmd = ["gcc", "-E", "-dD", "-nostdinc"]
    if KERNEL:
        cmd += ["-D_KERNEL_", "-DKERNEL_ARCH=x86_64", "-isystem", TOARU_INC, "-isystem", SRC,
                "-I", os.path.join(SRC, "kernel")]
    else:
        cmd += ["-isystem", TOARU_INC]
    cmd += ["-isystem", GCC_INC, tmp]      # GCC_INC: stddef.h of gcc itself
    r = subprocess.run(cmd, capture_output=True, text=True)
    os.remove(tmp)
    if r.returncode:
        sys.stderr.write(r.stderr[:2000] + "\n")
        raise SystemExit("gen-toaru.py: gcc -E failed for: %s" % ", ".join(use))
    items = items_from(r.stdout)
    _ECACHE[key] = (use, items)
    return _ECACHE[key]


def items_from(text):
    """Top-level items (defines and declarations) from gcc -E -dD output."""
    raw = _items_from(text)
    out = []
    for kind, t in raw:
        if kind == "decl":
            out += [(kind, p) for p in split_multi(t)]
        else:
            out.append((kind, t))
    return out


def _items_from(text):
    cur = None
    chunks, buf, depth = [], [], 0
    for ln in text.split("\n"):
        m = re.match(r'^# \d+ "([^"]+)"', ln)
        if m:
            cur = m.group(1)
            continue
        if cur is None or not cur.startswith((TOARU_INC + "/", SRC + "/")):
            continue
        if re.match(r"^#\s*define\s+\w+", ln):
            if not re.search(r"_Generic|__glibc_const_generic|__isctype|__ctype_|\b_IS[a-z]", ln):
                chunks.append(("define", ln.strip()))
            continue
        if ln.startswith("#"):
            continue
        for ch in ln + "\n":
            buf.append(ch)
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
            elif ch == ";" and depth == 0:
                chunks.append(("decl", "".join(buf).strip()))
                buf = []
        if depth == 0 and buf and not "".join(buf).strip():
            buf = []
        if depth == 0 and buf:
            cur_text = "".join(buf).rstrip()
            head = cur_text.split("{", 1)[0]
            if cur_text.endswith("}") and ")" in head:
                chunks.append(("decl", cur_text.strip()))
                buf = []
    return chunks


GNU_JUNK = [
    (r"__extension__\s*", ""),
    (r"__asm__\s*\(\s*\"[^\"]*\"(\s*\"[^\"]*\")*\s*\)", ""),
    (r"\b(__restrict|restrict|__inline|inline|_Noreturn|__wur|__volatile__|volatile__)\b", ""),
    (r"__attribute__\s*\(\(([^()]|\([^()]*\))*\)\)", ""),
    (r"\b__signed__\b", "signed"),
    (r"__typeof__\s*\(\s*\w+\s*\)\s*", ""),           # _cheader.h __redirect(...)
    (r"\b__typeof__\b", "long"),
    (r"\b__seg_gs\b", ""),                             # kernel/process.h this_core
    (r"\b__seg_fs\b", ""),
]


def clean(s):
    for pat, rep in GNU_JUNK:
        s = re.sub(pat, rep, s)
    s = s.replace("typedef void _IO_lock_t;", "typedef char _IO_lock_t;")
    s = re.sub(r",(\s*\})", r"\1", s)      # trailing comma of an enum: C99, not cmini
    return s


def split_multi(text):
    """extern int optind, opterr, optopt;  =>  three declarations (cmini needs each name
    as its own key: only the last name of a multi-declarator would be kept otherwise)"""
    if not re.match(r"\s*extern\b", text) or "(" in text or "=" in text or "{" in text:
        return [text]
    # split the declarators on top-level commas
    parts, depth, cur = [], 0, ""
    for ch in text:
        if ch in "([":
            depth += 1
        elif ch in ")]":
            depth -= 1
        if ch == "," and depth == 0:
            parts.append(cur)
            cur = ""
        else:
            cur += ch
    parts.append(cur)
    if len(parts) == 1:
        return [text]
    m = re.match(r"(\s*extern\s+[\w\s]+?)\s*([\w\*]+)\s*;?\s*$", parts[0])
    if not m:
        return [text]
    base = m.group(1)
    out = [parts[0].rstrip() + ";"]
    for p in parts[1:]:
        m2 = re.match(r"\s*([\w\*]+)\s*;?\s*$", p)
        if not m2:
            return [text]
        out.append("%s %s;" % (base, m2.group(1)))
    return out


def key_and_refs(kind, text):
    """(key, set-of-referenced-names) for one item."""
    if kind == "define":
        m = re.match(r"#\s*define\s+(\w+)", text)
        name = m.group(1)
        if name in KEYWORDS:
            return None, set()          # #define asm __asm__ (kernel/types.h): unreadable
        body = text[m.end():]
        return name, set(re.findall(r"\b[A-Za-z_]\w*\b", body)) - {name}
    text = clean(text)
    if re.fullmatch(r"\w+\s*;", text):
        return None, set()          # only a name remained after cleaning (no type): junk
    if "__builtin" in text:
        return None, set()          # gcc builtins (va_list.h, alloca): cmini has none of them
    if "{" in text:
        m = re.match(r"\s*(typedef\s+)?(struct|union|enum)\s+(\w+)\s*\{", text)
        if m and not m.group(1):
            key = "%s %s" % (m.group(2), m.group(3))
        else:
            m2 = re.search(r"\}\s*\*?\s*(\w+)\s*;\s*$", text)      # typedef struct {...} X;
            mf = re.match(r"\s*(?:static\s+)?[\w\s\*]+?\b(\w+)\s*\([^;{]*\)\s*\{", text)
            if not m2 and mf:                                       # a function with a body
                key = mf.group(1)                                   # (static inline of a header)
            elif m2:
                key = m2.group(1)
            else:
                return None, set()
    else:
        if re.match(r"\s*typedef", text):
            fp = re.search(r"\(\s*\*\s*(\w+)\s*\)", text)
            m2 = re.search(r"(\w+)\s*((?:\[[^\]]*\])+)?\s*;\s*$", text)
            key = fp.group(1) if fp else (m2.group(1) if m2 else None)
            if key is None:
                return None, set()
        else:
            m = re.search(r"\b(\w+)\s*\(", text)
            if m:
                key = m.group(1)
            else:
                m3 = re.search(r"(\w+)\s*(\[[^\]]*\])?\s*(=\s*[^;]*)?;\s*$", text)
                if not m3:
                    return None, set()
                key = m3.group(1)
    refs = set(re.findall(r"\b(struct|union|enum)\s+(\w+)", text))
    refs = {"%s %s" % r for r in refs}
    refs |= set(re.findall(r"\b[A-Za-z_]\w*\b", text))
    refs.discard(key)
    return key, refs


def seeds(path, locals_):
    """identifiers used by the source and its local headers (cmini reads them directly)"""
    out = set()
    for p in [path] + list(locals_):
        s = strip_comments(open(p, encoding="utf-8", errors="replace").read())
        out |= set(re.findall(r"\b[A-Za-z_]\w*\b", s))
        out |= {"%s %s" % m for m in re.findall(r"\b(struct|union|enum)\s+(\w+)", s)}
    return out


def toaru_redirects():
    """(name, target) of every __redirect(name, target) in the ToaruOS headers."""
    found = []
    for dirpath, _, files in os.walk(TOARU_INC):
        for fn in files:
            if not fn.endswith(".h"):
                continue
            text = open(os.path.join(dirpath, fn), encoding="utf-8", errors="replace").read()
            for m in re.finditer(r"__redirect\s*\(\s*(\w+)\s*,\s*(\w+)\s*\)", text):
                pair = (m.group(1), m.group(2))
                if pair not in found:
                    found.append(pair)
    return sorted(found)


REDIRECTS = None


def main():
    os.makedirs(OUT, exist_ok=True)
    sources = find_sources()
    builtins = builtin_macros()
    with open(os.path.join(OUT, "sources.txt"), "w") as lst:
        for name, path, includes, locals_ in sources:
            use, chunks = items_for(includes)
            index, parsed = {}, []
            for i, (kind, text) in enumerate(chunks):
                key, refs = key_and_refs(kind, text)
                parsed.append((kind, text, key, refs))
                if key:
                    index.setdefault(key, []).append(i)
            wanted = seeds(path, locals_)
            queue = [k for k in wanted if k in index]
            # names that the source builds by token pasting (IFF_ ## f with FLAG(UP),
            # B ## x with D(50)): a header key counts as used when it splits into two
            # words (also numbers) of the source
            src_text = ""
            for p in [path] + list(locals_):
                src_text += open(p, encoding="utf-8", errors="replace").read()
            toks = set(re.findall(r"\b\w+\b", strip_comments(src_text)))
            for k in index:
                for cut in range(1, len(k)):
                    if k[:cut] in toks and k[cut:] in toks:
                        queue.append(k)
                        break
            chosen, seen, extra = set(), set(queue), []
            while queue:
                k = queue.pop()
                for i in index.get(k, []):
                    if i in chosen:
                        continue
                    chosen.add(i)
                    for r in parsed[i][3]:
                        if r in index and r not in seen:
                            seen.add(r)
                            queue.append(r)
                        elif r in builtins and r not in extra:
                            extra.append(r)
            head = ["/* toaru-cmini.h of %s - generated by toaru-compile/gen-toaru.py from the" % name,
                    "   ToaruOS %s.  Do not edit by hand. */"
                    % ("kernel + user headers" if KERNEL else "headers (base/usr/include)"),
                    "#ifndef TOARU_CMINI_H", "#define TOARU_CMINI_H", "",
                    "/* compiler-provided types (the gcc stddef.h is not used) */",
                    "typedef unsigned long size_t;",
                    "typedef long ptrdiff_t;",
                    "typedef char * va_list;        /* cmini: no __builtin_va_list, no va_arg */",
                    "typedef int wchar_t;           /* a builtin type of gcc (as on Linux x86_64) */",
                    "#define NULL 0", ""]
            # __redirect(old, new) of _cheader.h publishes the symbol under a new name with
            # the layout of the old one: for the compiler of the sources it is nothing.
            # The libc sources define the old names themselves - no #define old new here.
            head += ["#define __redirect(a,b)"]
            # predefined identifiers of gcc that cmini does not have: empty replacements
            # (assert of ToaruOS prints __FUNCTION__, here always "?")
            head += ["#define __func__ \"?\"", "#define __FUNCTION__ \"?\"",
                     "#define __DATE__ \"?\"", "#define __TIME__ \"?\""]
            head += ["", "/* limits (the limits.h of ToaruOS is a dummy) */",
                     "#define CHAR_BIT 8", "#define SCHAR_MIN (-128)", "#define SCHAR_MAX 127",
                     "#define UCHAR_MAX 255", "#define SHRT_MIN (-32768)", "#define SHRT_MAX 32767",
                     "#define USHRT_MAX 65535", "#define INT_MIN (-2147483647-1)",
                     "#define INT_MAX 2147483647", "#define UINT_MAX 4294967295U",
                     "#define LONG_MAX 9223372036854775807L", "#define ULONG_MAX 18446744073709551615UL",
                     "#define LLONG_MIN (-9223372036854775807LL-1)", "#define LLONG_MAX 9223372036854775807LL",
                     "#define ULLONG_MAX 18446744073709551615ULL",
                     "#define PATH_MAX 4096", "#define NAME_MAX 255", ""]
            # cmini keeps struct tags and functions in ONE namespace: a function whose name is
            # also a struct tag (stat, sigaction) cannot be declared next to it - the function
            # is left out (a source that calls it fails on its own line, not the whole header)
            tag_names = set()
            for i in sorted(chosen):
                kind, text, key, _ = parsed[i]
                if kind == "decl" and key and " " in key:
                    m = re.match(r"\s*(typedef\s+)?(struct|union|enum)\s+\w+\s*\{", clean(text))
                    if m and not m.group(1):
                        tag_names.add(key.split(" ", 1)[1])
            body = [builtins[r] for r in extra]
            seen_text = set()
            for i in sorted(chosen):
                kind, text, key, _ = parsed[i]
                st = text if kind == "define" else clean(text)
                if st in seen_text:
                    continue           # the same item from two headers: once is enough
                seen_text.add(st)
                if kind == "decl" and key and " " not in key and key in tag_names:
                    continue           # struct tag wins over the function of the same name
                body.append(st)
            # fixed-width types of stdint.h: the syscall.h shim needs uintptr_t even when
            # the source itself does not use it - add those the header does not define
            stdint = {"int8_t": "signed char", "uint8_t": "unsigned char",
                      "int16_t": "short", "uint16_t": "unsigned short",
                      "int32_t": "int", "uint32_t": "unsigned int",
                      "int64_t": "long", "uint64_t": "unsigned long",
                      "intptr_t": "long", "uintptr_t": "unsigned long"}
            whole = "\n".join(body)
            for t, b in stdint.items():
                if not re.search(r"typedef\s+(?:\w+\s+)*%s\s*;" % t, whole):
                    body.insert(0, "typedef %s %s;" % (b, t))
            wdir = os.path.join(OUT, "w", name)
            incdir = os.path.join(wdir, "include")
            os.makedirs(incdir, exist_ok=True)
            with open(os.path.join(wdir, "toaru-cmini.h"), "w") as f:
                f.write("\n".join(head + body) + "\n\n#endif\n")
            for h in includes:
                dest = os.path.join(incdir, h)
                os.makedirs(os.path.dirname(dest), exist_ok=True)
                with open(dest, "w") as f:
                    f.write('#include "../toaru-cmini.h"\n')
            import shutil
            if "syscall.h" in includes:
                shutil.copyfile(os.path.join(HERE, "syscall.h"), os.path.join(incdir, "syscall.h"))
            for h in ("va_list.h", "stdarg.h"):
                if h in includes:
                    with open(os.path.join(incdir, h), "w") as f:
                        f.write("/* cmini: va_list is in toaru-cmini.h */\n")
            if "_cheader.h" in includes:
                with open(os.path.join(incdir, "_cheader.h"), "w") as f:
                    f.write("/* cmini: the flat header toaru-cmini.h is used instead */\n")
            lst.write("%s\t%s\t%s\n" % (name, path, os.path.join("w", name, "include")))
    print("gen-toaru.py: %d sources, %d gcc -E runs; %s" % (len(sources), len(_ECACHE), OUT))


def builtin_macros():
    out = subprocess.run(["gcc", "-dM", "-E", "-x", "c", "/dev/null"],
                         capture_output=True, text=True, check=True).stdout
    d = {}
    for ln in out.split("\n"):
        m = re.match(r"#define\s+(\w+)\s+(.*)", ln)
        if m and m.group(1).startswith("__"):
            d[m.group(1)] = "#define %s %s" % (m.group(1), m.group(2))
    return d


if __name__ == "__main__":
    main()
