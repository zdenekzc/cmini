; bootstrap.pasm - the entry of the ToaruOS kernel from the bootloader, ported from
; kernel/arch/x86_64/bootstrap.S (AT&T syntax, .code32 / .code64) into pasm.
; The experiment "tcc + cmini, first the kernel" (toaru-compile/README.md).
;   pasm -c bootstrap.pasm => bootstrap.o
; The 32 bit part must be a USE32 segment (pasm encodes lgdt, lea [ecx+...] natively);
; the 64 bit part is a section of its own (.bootstrap64, the linker script of the
; experiment adds it behind .bootstrap).  The far jump is written in bytes (EA + dd + dw)
; and patched at runtime like with gcc (the delta of the load address is in ECX).

        .x64

        extrn   kmain: near              ; kernel/arch/x86_64/main.c
        extrn   init_page_region: qword  ; kernel/arch/x86_64/mmu.c
        extrn   phys: qword              ; link.ld (the physical load address 1M)
        extrn   BS_END: qword 'end'       ; link.ld (END is a keyword of pasm)
        extrn   bss_start: qword         ; link.ld (.bss)

        public  bs0 'start'
        public  bs1 'start_mbi2'
        public  bs2 'stack_top'

MB_MAGIC        equ 1BADB002h
MB_FLAG_PAGE    equ 1 SHL 0
MB_FLAG_MEMINFO equ 1 SHL 1
MB_FLAG_GRAPHICS equ 1 SHL 2
MB_FLAG_AOUT    equ 1 SHL 16
MB_FLAGS        equ (MB_FLAG_PAGE or MB_FLAG_MEMINFO or MB_FLAG_GRAPHICS or MB_FLAG_AOUT)
MB_CHECKSUM     equ (0 - (MB_MAGIC + MB_FLAGS))
MB2_MAGIC       equ 0E85250D6h
MB2_ARCH        equ 0

; ---- the multiboot headers (.multiboot goes first in .text by link.ld) ----
.multiboot segment use32 para
mb1h:
        dd      MB_MAGIC
        dd      MB_FLAGS
        dd      MB_CHECKSUM
        dd      mb1h                    ; header_addr
        dd      phys                    ; load_addr
        dd      bss_start               ; load_end_addr
        dd      BS_END                  ; bss_end_addr
        dd      bs0                     ; entry_addr
        dd      0                       ; mode_type (linear graphics)
        dd      1024                    ; width
        dd      768                     ; height
        dd      32                      ; depth

mb2h:
        dd      MB2_MAGIC
        dd      MB2_ARCH
        dd      136                     ; length (mb2h_end - mb2h; pasm has no label difference)
        dd      (0 - MB2_MAGIC - MB2_ARCH - 136)   ; checksum
        align   qword
mb2_addr:
        dw      2, 0                    ; address tag
        dd      24
        dd      mb2h
        dd      phys
        dd      bss_start
        dd      BS_END
mb2_entry:
        dw      3, 0                    ; entry tag
        dd      12
        dd      bs1
mb2_fb:
        dw      5, 0                    ; framebuffer tag
        dd      20
        dd      1024, 768, 32
        dw      4, 1                    ; EGA text is supported
        dd      12
        dd      2
        dw      6, 0                    ; modules must be aligned
        dd      8
        dw      10, 0                   ; relocatable tag
        dd      24
        dd      100000h, 1000000h
        dd      4096
        dd      1
        dw      0, 0                    ; end tag
        dd      8
mb2h_end:
.multiboot ends

; ---- the stack of the boot (.bootstack goes into .bss by link.ld - STACK is a
; ---- keyword of pasm, the section .stack of the original cannot be named directly) ----
.bootstack segment use32 para
stack_bottom:
        db      16384 dup (0)
bs2:                                    ; stack_top
.bootstack ends

; ---- the 32 bit entry ----
.bootstrap segment use32 para
bs1:                                    ; start_mbi2:
        mov     ecx, ebx
        add     ecx, 8                  ; the eip of the boot information
        jmp     short good_to_go
bs0:                                    ; start:
        mov     ecx, ebx
        add     ecx, 16
good_to_go:
        mov     esp, ecx
        call    near ptr forward
forward:
        pop     ecx
        sub     ecx, offset forward      ; ECX = the delta of the load address
        mov     esp, offset bs2         ; the stack
        add     esp, ecx
        and     esp, -16                   ; 16 byte aligned (0FFFFFFF0h)
        push    0
        push    esp
        push    0
        push    eax                     ; the multiboot magic
        push    0
        push    ebx                     ; the multiboot pointer
        jmp     jmp_to_long

; ---- set up the initial page tables (identity of the low 64 MiB) ----
jmp_to_long:
        mov     edi, offset init_page_region
        add     edi, ecx
        push    ecx
        mov     eax, 1007h              ; PML4[0] = &PDP[0] | PRESENT|WRITABLE|USER
        add     eax, edi
        mov     [edi], eax
        add     edi, 1000h
        mov     eax, 1003h              ; PDP[0] = &PD[0]
        add     eax, edi
        mov     [edi], eax
        add     edi, 1000h              ; 32 pages of 2 MiB
        mov     ebx, 87h
        mov     ecx, 32
set_entry:
        mov     [edi], ebx
        add     ebx, 200000h
        add     edi, 8
        loop    set_entry
        mov     edi, offset init_page_region
        pop     ecx
        add     edi, ecx
        push    ecx
        mov     cr3, edi                ; the page directory
        mov     eax, cr4                ; PAE
        or      eax, 32
        mov     cr4, eax
        mov     ecx, 0C0000080h         ; EFER
        rdmsr
        or      eax, 100h               ; LME
        wrmsr
        mov     eax, cr0                ; paging already on (EFI)?
        test    eax, 80000000h
        jnz     continue_boot
        or      eax, 80000000h           ; enable paging
        mov     cr0, eax
continue_boot:
        pop     ecx

        ; patch the three absolute addresses (lgdt disp, gdtr base, ljmp offset)
        mov     eax, offset _lgdt_instr + 3     ; lea [ecx+label] does not exist in
        add     eax, ecx                        ; use32 of pasm - offset + add
        mov     ebx, [eax]
        add     ebx, ecx
        mov     [eax], ebx
        mov     eax, offset gdtr + 2
        add     eax, ecx
        mov     ebx, [eax]
        add     ebx, ecx
        mov     [eax], ebx
        mov     eax, offset _ljmp_instr + 1
        add     eax, ecx
        mov     ebx, [eax]
        add     ebx, ecx
        mov     [eax], ebx

        push    0
        push    ecx

_lgdt_instr:
        db      0Fh, 01h, 15h           ; lgdt [disp32] (pasm has no [label] in use32)
        dd      gdtr                    ; patched above (the delta in ECX)

_ljmp_instr:
        db      0EAh                    ; ljmp $0x08,$realm64 (the offset patched)
        dd      realm64
        dw      0008h

        align   qword
gdtr:
        dw      24                      ; gdt_end - gdt_base (24 bytes)
        dq      gdt_base
gdt_base:                               ; the GDT of the bootstrap
        dq      0
        dw      0, 0
        db      0, 9Ah, 20h, 0          ; the code
        dw      0FFFFh, 0
        db      0, 92h, 0, 0            ; the data
gdt_end:
.bootstrap ends

; ---- in the long mode ----
.bootstrap64 segment use64 para
realm64:
        cli
        mov     ax, 10h
        mov     ds, ax
        mov     es, ax
        mov     fs, ax
        mov     gs, ax
        mov     ss, ax
continue2:
        cli
        cld
        mov     eax, 0F00000h            ; toaru-compile DEBUG: X to the debug memory
        mov     byte ptr [eax], 'X'
        mov     dx, 3F8h                ; ... and to COM1
        mov     al, 'X'
        out     dx, al
                             ; DF=0: tcc copies the va_list by movsq, gcc code
                                        ; never relies on the direction flag of the BIOS
        mov     rax, cr0
        and     ax, 0FFFDh               ; EM off - 16 BIT like gcc (and $0xFFFD, %ax):
        or      ax, 10h                  ; MP on - 32-bit AND would clear PG (bit 31)!
        mov     cr0, rax
        mov     rax, cr4
        or      rax, 600h               ; OSFXSR | OSXMMEXCPT
        mov     cr4, rax
        push    1F80h
        ldmxcsr qword ptr [rsp]
        add     rsp, 8
        mov     eax, 0F00001h            ; toaru-compile DEBUG: Z after the whole SSE setup
        mov     byte ptr [eax], 'Z'
        mov     dx, 3F8h
        mov     al, 'Z'
        out     dx, al
        pop     rcx
        pop     rdi
        pop     rsi
        pop     rdx
        call    near ptr kmain
bs_halt:
        cli
        hlt
        jmp     bs_halt
.bootstrap64 ends
        end
