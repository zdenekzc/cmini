#!/usr/bin/env python3
"""gas2pasm.py - an experiment (2026-12-16): assembly of the GNU assembler (AT&T syntax, the
.S files of ToaruOS) rewritten to the syntax of pasm (../asm, Intel syntax like TASM).

    python3 gas2pasm.py IN.S OUT.asm

What is rewritten:
  - comments /* */, // and # (a line of the C preprocessor is left out), several
    instructions on a line (;)
  - .macro NAME params ... .endm with \\param, expanded here (pasm gets plain text)
  - .global / .globl NAME   => public NAME 'NAME'; names that are used and not defined => extrn
  - .section NAME, .text, .data, .bss => segments (NAME segment use64 ... NAME ends)
  - .align N, .byte / .word / .long / .quad, .ascii / .asciz / .string, .skip / .space, .set / =
  - instructions: operands in the other order, %reg => reg, $imm => imm, $name => offset name,
    disp(base,index,scale) => [base+index*scale+disp], *%rax => rax, the size letter of the
    mnemonic (movq, pushq, andl ...) left out or written as qword ptr
What is not: .type, .size, .code16 / .code32 (reported), expressions with the location
counter. A section is a segment of its name (.init segment: pasm writes the section .init).
Lines the script does not understand are written as comments starting with ;??? and counted.
"""
import re
import sys

REGS = set("""rax rbx rcx rdx rsi rdi rbp rsp r8 r9 r10 r11 r12 r13 r14 r15 eax ebx ecx edx esi
edi ebp esp ax bx cx dx si di bp sp al bl cl dl ah bh ch dh sil dil bpl spl cs ds es fs gs ss
cr0 cr2 cr3 cr4 cr8 rip""".split())
for i in range(8, 16):
    REGS.update({"r%dd" % i, "r%dw" % i, "r%db" % i})
for i in range(16):
    REGS.add("xmm%d" % i)

SIZES = {"b": "byte", "w": "word", "l": "dword", "q": "qword"}
# mnemonics that end with a size letter which is a part of the name
PLAIN = set("""call syscall sysretq iretq leaq cli sti hlt cld std nop ret retq leave rep jmp jb
jl jbe jle jnb jnl movsb movsw movsq stosb stosw stosq lodsb cmpsb scasb swapgs wrmsr rdmsr
cpuid pushfq popfq lgdt lidt ltr invlpg fxsave fxrstor mul imul div idiv shl sal bt setb setl
cmovb cmovl xchg pause int out in outb outw outl inb inw inl cltq cqto""".split())
RENAME = {"retq": "ret", "jmpq": "jmp", "callq": "call", "leaq": "lea", "cltq": "cdqe", "cqto": "cqo", "pushfq": "pushfq", "popfq": "popfq",
          "outb": "out", "outw": "out", "outl": "out", "inb": "in", "inw": "in", "inl": "in"}


def number(text):
    """0x1F => 1Fh (pasm), others as they are"""
    def hexa(m):
        h = m.group(1).upper()
        return ("0" if h[0] in "ABCDEF" else "") + h + "h"
    return re.sub(r"\b0[xX]([0-9a-fA-F]+)\b", hexa, text)


def split_operands(text):
    out, depth, cur = [], 0, ""
    for c in text:
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        if c == "," and depth == 0:
            out.append(cur.strip())
            cur = ""
        else:
            cur += c
    if cur.strip():
        out.append(cur.strip())
    return out


def operand(op, size):
    """one operand of AT&T => Intel; returns (text, is_memory)"""
    op = op.strip()
    if op.startswith("*"):
        op = op[1:].strip()
    if op.startswith("%"):
        seg = re.match(r"%(\w+):(.*)$", op)
        if seg:   # %fs:0
            inner, _ = operand(seg.group(2), "")
            inner = inner if inner.startswith("[") else "[" + inner + "]"
            return ((size + " ptr ") if size else "") + seg.group(1) + ":" + inner, True
        return op[1:], False
    if op.startswith("$"):
        v = op[1:]
        if re.match(r"^[A-Za-z_.]", v):
            return "offset " + v, False
        return number(v), False
    m = re.match(r"^(.*)\(([^()]*)\)$", op)   # the last parentheses: (name)(%rip)
    if m:
        disp, inner = m.group(1).strip(), [p.strip() for p in m.group(2).split(",")]
        if disp.startswith("(") and disp.endswith(")"):
            disp = disp[1:-1].strip()
        parts = []
        if inner and inner[0]:
            parts.append(inner[0].lstrip("%"))
        if len(inner) > 1 and inner[1]:
            idx = inner[1].lstrip("%")
            scale = inner[2] if len(inner) > 2 and inner[2] else "1"
            parts.append(idx + ("*" + scale if scale != "1" else ""))
        text = "+".join(parts)
        if disp:
            d = number(disp)
            text = text + (d if d.startswith("-") else "+" + d) if text else d
        if text.startswith("rip+"):
            text = text[4:]   # name(%rip): pasm addresses a name relative to rip itself
        return ((size + " ptr ") if size else "") + "[" + text + "]", True
    # a name or a number: memory at an address (jump targets are handled by the caller)
    return number(op), True


def instruction(text):
    m = re.match(r"^(\S+)\s*(.*)$", text)
    mn, rest = m.group(1).lower(), m.group(2).strip()
    prefix = ""
    if mn in ("rep", "repe", "repne", "repz", "repnz", "lock") and rest:
        prefix = mn + " "
        m = re.match(r"^(\S+)\s*(.*)$", rest)
        mn, rest = m.group(1).lower(), m.group(2).strip()
    ops = split_operands(rest)
    size = ""
    if mn not in PLAIN and len(mn) > 2 and mn[-1] in SIZES and not mn.startswith("j") and mn[:-1] not in ("ca", "mu", "se"):
        # movq => mov; the size is written only when no register gives it
        if all(not o.strip().lstrip("*").startswith("%") or "(" in o for o in ops):
            size = SIZES[mn[-1]]
        mn = mn[:-1]
    mn = RENAME.get(mn, mn)
    if mn in ("push", "pop") and not size:
        size = "qword"   # push %gs:0x78: 64 bits without a size letter
    branch = mn.startswith("j") or mn in ("call", "loop")
    conv = []
    for o in ops:
        if branch and not o.strip().startswith(("*", "%")) and "(" not in o:
            conv.append(o.strip())          # a label
        elif branch and "(" in o:
            conv.append(operand(o, "qword")[0])   # jmp *16(%rdi): the address is in memory
        else:
            conv.append(operand(o, size)[0])
    conv.reverse()
    return "        " + prefix + mn + ("     " + ", ".join(conv) if conv else "")


def strip_comments(text):
    text = re.sub(r"/\*.*?\*/", lambda m: "\n" * m.group(0).count("\n"), text, flags=re.S)
    lines = []
    for line in text.split("\n"):
        line = re.sub(r"//.*$", "", line)
        if line.lstrip().startswith("#"):
            line = ""
        lines.append(line.rstrip())
    return lines


def expand_macros(lines):
    macros, out, i = {}, [], 0
    while i < len(lines):
        m = re.match(r"^\s*\.macro\s+(\w+)\s*(.*)$", lines[i])
        if m:
            params = [p for p in re.split(r"[\s,]+", m.group(2).strip()) if p]
            body = []
            i += 1
            while i < len(lines) and not re.match(r"^\s*\.endm\b", lines[i]):
                body.append(lines[i])
                i += 1
            macros[m.group(1)] = (params, body)
            i += 1
            continue
        out.append(lines[i])
        i += 1
    changed, guard = True, 0
    while changed and guard < 20:
        changed, guard, res = False, guard + 1, []
        for line in out:
            m = re.match(r"^\s*(\w+)\b\s*(.*)$", line)
            if m and m.group(1) in macros:
                params, body = macros[m.group(1)]
                args = [a for a in re.split(r"[\s,]+", m.group(2).strip()) if a]
                for b in body:
                    for p, a in sorted(zip(params, args), key=lambda x: -len(x[0])):
                        b = b.replace("\\" + p, a)
                    res.append(b)
                changed = True
            else:
                res.append(line)
        out = res
    return out


def local_labels(lines):
    """1: ... jmp 1b / je 1f  =>  names of their own (L_1_3)"""
    count, places = {}, []
    for i, line in enumerate(lines):
        m = re.match(r"^\s*(\d+):", line)
        if m:
            n = m.group(1)
            count[n] = count.get(n, 0) + 1
            places.append((i, n, count[n]))
            lines[i] = re.sub(r"^(\s*)\d+:", r"\1L_%s_%d:" % (n, count[n]), line)
    def ref(i):
        def one(m):
            n, way = m.group(1), m.group(2)
            if way == "b":
                c = [k for (j, nn, k) in places if nn == n and j <= i]
                return "L_%s_%d" % (n, c[-1]) if c else m.group(0)
            c = [k for (j, nn, k) in places if nn == n and j > i]
            return "L_%s_%d" % (n, c[0]) if c else m.group(0)
        return one
    return [re.sub(r"(?<![\w.$])(\d+)([bf])\b", ref(i), line) if not re.match(r"^\s*\.(byte|word|long|quad)", line) else line
            for i, line in enumerate(lines)]


def convert(text):
    lines = local_labels(expand_macros(strip_comments(text)))
    body, publics, defined, used, unknown = [], [], set(), set(), 0
    data_used = set()   # names used as data (not by a jump or a call): extrn NAME: qword
    seg = None

    def open_seg(name):
        nonlocal seg
        if seg == name:
            return
        if seg is not None:
            body.append("%-7s ends" % seg)
        seg = name
        body.append("%-7s segment use64 para" % seg)

    for raw in lines:
        for line in [p.strip() for p in raw.split(";")]:
            if not line:
                continue
            m = re.match(r"^([A-Za-z_.$][\w.$]*):\s*(.*)$", line)
            if m:
                if seg is None:
                    open_seg("code")
                defined.add(m.group(1))
                body.append(m.group(1) + ":")
                line = m.group(2).strip()
                if not line:
                    continue
            if line.startswith("."):
                d = re.match(r"^(\.\w+)\s*(.*)$", line)
                name, arg = d.group(1), d.group(2).strip()
                if name in (".global", ".globl"):
                    publics.extend(a.strip() for a in arg.split(","))
                elif name == ".extern":
                    used.update(a.strip() for a in arg.split(","))
                elif name in (".text", ".data", ".bss"):
                    open_seg({".text": "code", ".data": "data", ".bss": "bss"}[name])
                elif name == ".section":
                    s = arg.split(",")[0].strip().strip('"')
                    open_seg({".text": "code", ".data": "data", ".bss": "bss"}.get(s, s))
                elif name in (".align", ".balign", ".p2align"):
                    n = int(arg.split(",")[0], 0)
                    if name == ".p2align":
                        n = 1 << n
                    words = {1: "byte", 2: "word", 4: "dword", 8: "qword", 16: "para"}
                    body.append("        align   " + words.get(n, str(n)))
                elif name in (".byte", ".word", ".short", ".long", ".int", ".quad"):
                    kind = {".byte": "db", ".word": "dw", ".short": "dw", ".long": "dd", ".int": "dd", ".quad": "dq"}[name]
                    vals = [number(v.strip()) for v in arg.split(",")]
                    vals = [("offset " + v) if re.match(r"^[A-Za-z_.]", v) else v for v in vals]
                    used.update(v[7:] for v in vals if v.startswith("offset "))
                    body.append("        %s      %s" % (kind, ", ".join(vals)))
                elif name in (".ascii", ".asciz", ".string"):
                    s = arg.strip()[1:-1].replace("'", "', 39, '")
                    body.append("        db      '%s'%s" % (s, "" if name == ".ascii" else ", 0"))
                elif name in (".skip", ".space", ".zero"):
                    body.append("        db      %s dup (0)" % number(arg.split(",")[0]))
                elif name == ".set":
                    n, v = arg.split(",", 1)
                    defined.add(n.strip())
                    body.append("%s equ %s" % (n.strip(), number(v.strip())))
                elif name in (".type", ".size", ".file", ".ident", ".cfi_startproc", ".cfi_endproc"):
                    pass
                else:
                    body.append(";??? " + line)
                    unknown += 1
                continue
            if seg is None:
                open_seg("code")
            try:
                text_line = instruction(line)
            except Exception:
                text_line = ";??? " + line
                unknown += 1
            words = text_line.split(";")[0].split()
            if words and words[0] == "db":
                words = []
            if words and words[0] in ("rep", "repe", "repne", "repz", "repnz", "lock"):
                words = words[1:]
            is_branch = bool(words) and (words[0].startswith("j") or words[0] in ("call", "loop"))
            rest_text = " ".join(words[1:])
            for w in re.findall(r"[A-Za-z_.][\w.]*", rest_text):
                if w not in REGS and w not in ("offset", "ptr", "byte", "word", "dword", "qword") and not re.match(r"^[0-9A-Fa-f]+h$", w):
                    used.add(w)
                    if not is_branch and ("offset " + w) not in rest_text:
                        data_used.add(w)
            body.append(text_line)
    if seg is not None:
        body.append("%-7s ends" % seg)
    head = ["; rewritten from the syntax of the GNU assembler by toaru-compile/gas2pasm.py", "", "        .x64", ""]
    for p in publics:
        head.append("        public  %s '%s'" % (p, p))
    for u in sorted(used - defined):
        head.append("        extrn   %s: %s '%s'" % (u, "qword" if u in data_used else "near", u))
    head.append("")
    return "\n".join(head + body + ["        end", ""]), unknown


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    result, bad = convert(open(sys.argv[1]).read())
    open(sys.argv[2], "w").write(result)
    if bad:
        print("%s: %d lines not rewritten (;???)" % (sys.argv[1], bad))
