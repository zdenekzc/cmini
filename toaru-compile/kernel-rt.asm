; kernel-rt.asm - the inline assembly of the x86-64 kernel of ToaruOS, written for pasm
; (toaru-compile, the experiment "tcc + cmini, first the kernel").  The C sources call
; these functions where they had  asm volatile ("wrmsr" : : "c"(msr), "d"(hi), "a"(lo)),
; lgdt with the reload of the segment registers, cli/sti, ... - neither tcc nor cmini
; reads the AT&T inline assembly of gcc.
;   pasm -c kernel-rt.asm => kernel-rt.o, linked into the kernel
; The functions get the arguments as C does (rdi, rsi, rdx, rcx, r8, r9), the result in rax.

        .x64

        public  k0 '__arch_cli'
        public  k1 '__arch_sti'
        public  k2 '__arch_hlt'
        public  k3 '__arch_pause'
        public  k4 '__arch_clts'
        public  k5 '__arch_swapgs'
        public  k6 '__arch_get_gs'
        public  k7 '__arch_set_gs'
        public  k8 '__arch_set_fs'
        public  k9 '__arch_wrmsr'
        public  ka '__arch_rdmsr'
        public  kb '__arch_rdtsc'
        public  kc '__arch_cpuid'
        public  kd '__arch_lgdt'
        public  ke '__arch_lidt'
        public  kf '__arch_invlpg'
        public  k10 '__arch_read_cr0'
        public  k11 '__arch_read_cr2'
        public  k12 '__arch_read_cr3'
        public  k13 '__arch_write_cr0'
        public  k14 '__arch_write_cr3'
        public  k15 '__arch_fxsave'
        public  k16 '__arch_fxrstor'
        public  k17 '__arch_bar'
        public  k18 '__arch_outb'
        public  k19 '__arch_iret_to_user'
        public  k1a '__arch_resume_user'
        public  k1ai 'arch_resume_user'
        public  k1b '__arch_sti_hlt_cli'
        public  k1c '__arch_halt_forever'
        public  k1d '__arch_pat_setup'
        public  k1e '__arch_fpu_init'
        public  k1f 'abort'
        public  k20 'stdout'
        public  k21 'write'
        public  k22 'fflush'
        public  k23 '__sync_lock_test_and_set'
        public  k24 '__sync_lock_release'
        public  k26 '__sync_or_and_fetch'
        public  k27 '__sync_and_and_fetch'
        public  k28 '__sync_fetch_and_add'
        public  k25 'atexit'

MSR_FSBASE       equ 0C0000100h
MSR_GSBASE       equ 0C0000101h
MSR_KGSBASE      equ 0C0000102h

code    segment use64 para
k0:                                     ; void __arch_cli (void)
        cli
        ret
k1:                                     ; void __arch_sti (void)
        sti
        ret
k2:                                     ; void __arch_hlt (void)
        hlt
        ret
k3:                                     ; void __arch_pause (void)
        pause
        ret
k4:                                     ; void __arch_clts (void)
        clts
        ret
k5:                                     ; void __arch_swapgs (void)
        swapgs
        ret

k6:                                     ; unsigned long __arch_get_gs (void)
        mov     ecx, MSR_GSBASE         ; the base of GS = &ProcessorLocal (arch_set_core_base)
        rdmsr
        shl     rdx, 32
        or      rax, rdx
        ret

k7:                                     ; void __arch_set_gs (unsigned long base)
        mov     ecx, MSR_GSBASE
        mov     rax, rdi
        mov     rdx, rdi
        shr     rdx, 32
        wrmsr
        mov     ecx, MSR_KGSBASE         ; the pair of swapgs: the kernel base also as the user one
        wrmsr
        swapgs                          ; like arch_set_core_base of main.c
        ret

k8:                                     ; void __arch_set_fs (unsigned long base)
        mov     ecx, MSR_FSBASE
        mov     rax, rdi
        mov     rdx, rdi
        shr     rdx, 32
        wrmsr
        ret

k9:                                     ; void __arch_wrmsr (unsigned msr, unsigned long val)
        mov     ecx, edi
        mov     rax, rsi
        mov     rdx, rsi
        shr     rdx, 32
        wrmsr
        ret

ka:                                     ; unsigned long __arch_rdmsr (unsigned msr)
        mov     ecx, edi
        rdmsr
        shl     rdx, 32
        or      rax, rdx
        ret

kb:                                     ; unsigned long __arch_rdtsc (void)
        rdtsc
        shl     rdx, 32
        or      rax, rdx
        ret

kc:                                     ; void __arch_cpuid (unsigned in, unsigned * out)
        push    rbx
        mov     eax, edi
        xor     ecx, ecx
        cpuid
        mov     [rsi], eax              ; out[0] = a, out[1] = b, out[2] = c, out[3] = d
        mov     [rsi+4], ebx
        mov     [rsi+8], ecx
        mov     [rsi+12], edx
        pop     rbx
        ret

kd:                                     ; void __arch_lgdt (void * descriptor)
        lgdt    [rdi]
        mov     ax, 10h                 ; the data segment of the kernel, reload ds/es/ss
        mov     ds, ax
        mov     es, ax
        mov     ss, ax
        mov     eax, 33h                ; the TSS of the boot CPU (LTR ax: 0F 00 D8)
        db      0Fh, 00h, 0D8h
        ret

ke:                                     ; void __arch_lidt (void * descriptor)
        lidt    [rdi]
        ret

kf:                                     ; void __arch_invlpg (void * address)
        invlpg  [rdi]
        ret

k10:                                    ; unsigned long __arch_read_cr0 (void)
        mov     rax, cr0
        ret
k11:                                    ; unsigned long __arch_read_cr2 (void)
        mov     rax, cr2
        ret
k12:                                    ; unsigned long __arch_read_cr3 (void)
        mov     rax, cr3
        ret
k13:                                    ; void __arch_write_cr0 (unsigned long v)
        mov     cr0, rdi
        ret
k14:                                    ; void __arch_write_cr3 (unsigned long v)
        mov     cr3, rdi
        ret

k15:                                    ; void __arch_fxsave (void * buffer)
        fxsave   [rdi]
        ret
k16:                                    ; void __arch_fxrstor (void * buffer)
        fxrstor  [rdi]
        ret

k17:                                    ; void __arch_bar (void) - barrier of the memory
        lock
        add     dword ptr [rsp-4], 0
        ret

k18:                                    ; void __arch_outb (unsigned short port, unsigned char v)
        mov     eax, esi
        mov     dx, di
        out     dx, al
        ret
k19:
        mov     r9, rdi                 ; ret
        mov     rdi, rsi                ; a -> rdi
        mov     rsi, rdx                ; b -> rsi
        mov     rdx, rcx                ; c -> rdx
        push    qword ptr [r9+168]      ; ss    (struct regs: 15 regs + int_no + err_code)
        push    qword ptr [r9+160]      ; rsp
        push    qword ptr [r9+152]      ; rflags
        push    qword ptr [r9+144]      ; cs
        push    qword ptr [r9+136]      ; rip
        swapgs
        iretq

; ---- user.c: arch_resume_user - the address is stored in the context of a new thread,
; ---- it is never called: it pops 15 registers, skips int_no and err_code, iretq
k1a:
k1ai:                                  ; arch_resume_user (the name of process.c)
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     r11
        pop     r10
        pop     r9
        pop     r8
        pop     rbp
        pop     rdi
        pop     rsi
        pop     rdx
        pop     rcx
        pop     rbx
        pop     rax
        add     rsp, 16
        swapgs
        iretq

; ---- user.c: arch_pause - sti, hlt, cli;  arch_fatal - cli + hlt forever ----
k1b:
        sti
        hlt
        cli
        ret
k1c:
        cli
hlt2:   hlt
        jmp     hlt2

; ---- main.c: IA32_MSR_PAT (0x277) - set bit 56, unset bits 57, 58 ----
k1d:
        mov     ecx, 277h
        rdmsr
        or      edx, 1000000h
        and     edx, 0F9FFFFFFh
        wrmsr
        ret


; ---- main.c: fpu_initialize - CR0/CR4 for the SSE, fninit, MXCSR 0x1F80 ----
k1e:
        clts
        mov     rax, cr0
        and     ax, 0FFFDh              ; EM off
        or      ax, 10h                 ; MP on
        mov     cr0, rax
        fninit
        mov     rax, cr0
        and     ax, 0FFFBh              ; ET
        or      ax, 2                   ; PE
        mov     cr0, rax
        mov     rax, cr4
        or      rax, 600h               ; OSFXSR | OSXMMEXCPT
        mov     cr4, rax
        push    1F80h
        ldmxcsr [rsp]
        add     rsp, 8
        ret

; ---- the runtime of cmini (RT_ASSERT of its library functions) in the freestanding kernel:
; ---- write/abort/fflush/stdout - the kernel has no libc, the stubs only
k1f:
        cli
k1fh:   hlt
        jmp     k1fh
k20:    dq      0                       ; the "FILE *" stdout of cmini (never dereferenced)

k21:                                     ; long write (int fd, const void * buf, unsigned long n)
        xor     eax, eax                ; the kernel does not print - 0 written
        ret
k22:                                     ; int fflush (void * f)
        xor     eax, eax
        ret



; ---- the atomic builtins of gcc (spinlock.h; libtcc1.a has only __atomic_*, not __sync_*) ----
k23:                                    ; int __sync_lock_test_and_set (int * p, int v)
        mov     eax, esi
        xchg    [rdi], eax              ; returns the old value, stores v
        ret
k24:                                    ; void __sync_lock_release (int * p)
        mov     dword ptr [rdi], 0
        ret
k26:                                    ; unsigned long __sync_or_and_fetch (unsigned long * p, unsigned long v)
        lock
        or      [rdi], rsi
        mov     rax, [rdi]
        ret
k27:                                    ; unsigned long __sync_and_and_fetch (unsigned long * p, unsigned long v)
        lock
        and     [rdi], rsi
        mov     rax, [rdi]
        ret
k28:                                    ; unsigned long __sync_fetch_and_add (unsigned long * p, unsigned long v)
        mov     rax, [rdi]
        lock
        add     [rdi], rsi
        ret
; ---- atexit of the cmini runtime (the destructors of the globals) - nothing in the kernel ----
k25:
        xor     eax, eax
        ret


; ---- __sync_fetch_and_add (the pid counter of process.c) ----

; ---- DEBUG: a fixed character on COM1, no arguments ----
        public  k1g '__arch_debug_tick'
k1g:
        mov     dx, 3F8h
        mov     al, '!'
        out     dx, al
        ret
code    ends
        end
