; toaru-rt.asm - the inline assembly of the header syscall.h of ToaruOS, written for pasm
; (toaru-compile/include/syscall.h). gcc: the number of the call in rax, the parameters in
; rdi, rsi, rdx, r10, r8, then the instruction syscall (it changes rcx and r11), result in rax.
; The functions get the number and the parameters as a function of C does
; (rdi, rsi, rdx, rcx, r8, r9).
;   pasm -c toaru-rt.asm

        .x64

        public  s0 '__cm_syscall0'
        public  s1 '__cm_syscall1'
        public  s2 '__cm_syscall2'
        public  s3 '__cm_syscall3'
        public  s4 '__cm_syscall4'
        public  s5 '__cm_syscall5'

code    segment use64 para
s0:
        mov     rax, rdi
        syscall
        ret
s1:
        mov     rax, rdi
        mov     rdi, rsi
        syscall
        ret
s2:
        mov     rax, rdi
        mov     rdi, rsi
        mov     rsi, rdx
        syscall
        ret
s3:
        mov     rax, rdi
        mov     rdi, rsi
        mov     rsi, rdx
        mov     rdx, rcx
        syscall
        ret
s4:
        mov     rax, rdi
        mov     rdi, rsi
        mov     rsi, rdx
        mov     rdx, rcx
        mov     r10, r8
        syscall
        ret
s5:
        mov     rax, rdi
        mov     rdi, rsi
        mov     rsi, rdx
        mov     rdx, rcx
        mov     r10, r8
        mov     r8, r9
        syscall
        ret
code    ends
        end
