#!/bin/sh
# test-system.sh - the system instructions and the instructions of the coprocessor in the
# 64 bit mode (added for the kernel and the libc of ToaruOS, 2026-12-16): every line is
# assembled by pasm and by the GNU assembler (as, Intel syntax) and the bytes are compared.
#   sh asm/test-system.sh        exit code 0 = all the same (or no GNU as: nothing is tested)
#   V=1 sh asm/test-system.sh    every line with its bytes
cd "$(dirname "$0")" || exit 2
PASM=$PWD/../pasm.bin
T=${TMPDIR:-/tmp}/pasm-system.$$
command -v as > /dev/null && command -v objcopy > /dev/null || { echo "  test-system: no GNU as / objcopy, not run"; exit 0; }
mkdir -p $T || exit 2
bytes () { [ -f $1 ] && objcopy -O binary -j .text $1 /dev/stdout | od -An -v -tx1 | tr -d ' \n'; }

run ()
{
   while IFS= read -r ins
   do
      [ -n "$ins" ] || continue
      printf "        .x64\ncode    segment use64 para\n        %s\ncode    ends\n        end\n" "$ins" > $T/p.asm
      # (0FFh of pasm is 0xFF of as)
      g=$(echo "$ins" | sed -E 's/\b0([0-9A-Fa-f]+)h\b/0x\1/g; s/\b([0-9A-Fa-f]+)h\b/0x\1/g')
      printf ".intel_syntax noprefix\n%s\n" "$g" > $T/g.s
      rm -f $T/p.o $T/g.o
      $PASM -c $T/p.asm > $T/p.out 2>&1
      as $T/g.s -o $T/g.o 2> $T/g.out
      pb=$(bytes $T/p.o); gb=$(bytes $T/g.o)
      if [ -n "$gb" ] && [ "$pb" = "$gb" ]; then ok=$((ok+1)); [ -z "$V" ] || echo "  ok    $ins  $pb"
      else bad=$((bad+1)); echo "  DIFF  $ins : pasm '${pb:-$(head -1 $T/p.out | sed 's/.*Error: //')}'  as '${gb:-error}'"; fi
   done
}
ok=0; bad=0
run <<'LIST'
wrmsr
rdmsr
rdtsc
rdtscp
cpuid
ud2
wbinvd
pause
swapgs
iretq
syscall
sysretq
pushfq
popfq
hlt
cli
sti
clts
lidt [rax]
lgdt [rax]
ltr ax
invlpg [rax]
invlpg [rdi+r9*8+10h]
fxsave [rax]
fxrstor [rax]
fxsave [r12+40h]
ldmxcsr [rax]
stmxcsr [rsp+8]
rdfsbase rax
rdgsbase rax
wrfsbase rax
wrgsbase rdi
wrfsbase r12
rdgsbase r9
wrfsbase eax
mov rax, cr0
mov rax, cr2
mov rax, cr3
mov rax, cr4
mov cr0, rax
mov cr3, rax
mov cr4, rax
mov r12, cr3
mov cr3, r12
mov cr3, r8
mov r15, cr2
mov rax, cr8
mov cr8, rax
mov cr8, r9
mov r10, cr8
mov rax, dr7
mov dr7, rax
mov dr0, r11
fninit
finit
fnstsw ax
fstsw ax
fnclex
fclex
frndint
fsqrt
fld1
fldz
fldpi
fchs
fabs
fxch
fyl2x
fscale
fptan
fpatan
f2xm1
fsin
fcos
faddp
fmulp
fsubp
fdivp
fld qword ptr [rsp]
fstp qword ptr [rsp]
fld dword ptr [rax+8]
fld st(1)
fstp st(1)
fsub st, st(1)
fadd st(2), st
fnstcw [rsp]
fldcw [rsp]
fstcw [rsp]
LIST
echo "  test-system: $ok the same as GNU as, $bad different"
rm -rf $T
[ $bad = 0 ]
