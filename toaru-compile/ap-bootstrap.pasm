; ap-bootstrap.pasm - the startup code of the application processors (AP) of the ToaruOS
; kernel, taken out of the inline assembly of kernel/arch/x86_64/smp.c (gcc .code16 inside
; .section .shit; the experiment "tcc + cmini, first the kernel").  The bytes are the ones
; of the gcc build (checked in the kernel of the release ISO), the two places patched at
; runtime by smp.c are labels (_ap_pml4_imm, _ap_jmp_imm) instead of the magic offsets
; 0xb and 0x37 of the original.
;   pasm -c ap-bootstrap.pasm => ap-bootstrap.o
; The AP starts in real mode at 0x10000? no - at physical 0x1000 (SIPI vector 1), the
; trampoline is copied there by smp_initialize.

        .x64

        public  ap0 '_ap_bootstrap_start'
        public  ap1 '_ap_pml4_imm'
        public  ap2 '_ap_jmp_imm'
        public  ap3 '_ap_bootstrap_gdtp'
        public  ap4 '_ap_bootstrap_end'
        public  ap5 '_ap_premain'

        extrn   ap_main: near              ; kernel/arch/x86_64/smp.c
        extrn   _ap_stack_base: qword      ; the stack prepared by smp_initialize

; ---- the landing in the 64 bit mode (a normal code segment => .text) ----
code    segment use64 para
ap5:                                    ; _ap_premain:
        mov     ax, 10h
        mov     ds, ax
        mov     ss, ax
        mov     eax, 33h                ; the TSS of this CPU
        db      0Fh, 00h, 0D8h          ; ltr ax
        mov     rsp, qword ptr [_ap_stack_base]
        call    near ptr ap_main
ap5end:  jmp     ap5end                  ; ap_main does not return
code    ends

; ---- the real-mode part (.shit goes into .text by link.ld, like with gcc) ----
.shit   segment use16 para
ap0:                                    ; _ap_bootstrap_start:
        db      66h, 0B8h, 0A0h, 00h, 00h, 00h      ; mov eax, 0A0h - PAE
        db      0Fh, 22h, 0E0h                       ; mov cr4, eax
        db      66h, 0BAh                            ; mov edx, imm32 - the base PML4
ap1:    dd      77777777h                           ; _ap_pml4_imm (patched by smp.c)
        db      0Fh, 22h, 0DAh                       ; mov cr3, edx
        db      66h, 0B9h, 80h, 00h, 00h, 0C0h       ; mov ecx, 0C0000080 (EFER)
        db      0Fh, 32h                             ; rdmsr
        db      66h, 0Dh, 00h, 01h, 00h, 00h         ; or ax, 100h - LME
        db      0Fh, 30h                             ; wrmsr
        db      66h, 0BBh, 11h, 00h, 00h, 80h       ; mov ebx, 80000011h
        db      0Fh, 22h, 0C3h                       ; mov cr0, ebx - long mode
        db      2Eh, 67h, 66h, 0Fh, 01h, 15h         ; cs lgdtl [disp32]
        dd      40h                                  ; the GDT pointer at 0x40 of the page
        db      66h, 0EAh                            ; data32 ljmp 08h:imm32
ap2:    dd      5A5A5A5Ah                           ; _ap_jmp_imm (patched by smp.c)
        dw      0008h
        db      0, 0, 0                ; padding: _ap_bootstrap_gdtp at 0x40
ap3:                                    ; _ap_bootstrap_gdtp (filled by gdt_copy_to_trampoline)
        dw      0
        dq      0
ap4:                                    ; _ap_bootstrap_end:
.shit   ends
        end
