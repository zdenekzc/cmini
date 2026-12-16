/* syscall.h of ToaruOS 2.3.2 (base/usr/include/syscall.h, NCSA license, K. Lange) with the
   definitions of the system calls for cmini - a shim found before the header of ToaruOS:
   cmini has no inline assembly of gcc
     __asm__ __volatile__ ("syscall" : "=a" (res) : "a" (res), "D" (p1), "S" (p2), "d" (p3), "r" (p4_ in r10), "r" (p5_ in r8) : "rcx", "r11", "memory")
   so the instruction and the moves of its operands are the functions of toaru-rt.asm
   (pasm -c toaru-rt.asm => toaru-rt.o, linked with the objects of cmini).  The declarations
   below (DECL_SYSCALL...) are the block of base/usr/include/syscall.h unchanged. */

#pragma once

#include "../toaru-cmini.h"         /* size_t, uintptr_t, ... */

long __cm_syscall0 (long num);
long __cm_syscall1 (long num, long p1);
long __cm_syscall2 (long num, long p1, long p2);
long __cm_syscall3 (long num, long p1, long p2, long p3);
long __cm_syscall4 (long num, long p1, long p2, long p3, long p4);
long __cm_syscall5 (long num, long p1, long p2, long p3, long p4, long p5);

#define DECL_SYSCALL0(fn)                long syscall_##fn()
#define DECL_SYSCALL1(fn,p1)             long syscall_##fn(p1)
#define DECL_SYSCALL2(fn,p1,p2)          long syscall_##fn(p1,p2)
#define DECL_SYSCALL3(fn,p1,p2,p3)       long syscall_##fn(p1,p2,p3)
#define DECL_SYSCALL4(fn,p1,p2,p3,p4)    long syscall_##fn(p1,p2,p3,p4)
#define DECL_SYSCALL5(fn,p1,p2,p3,p4,p5) long syscall_##fn(p1,p2,p3,p4,p5)

#define DEFN_SYSCALL0(fn, num) \
	long syscall_##fn() { return __cm_syscall0 (num); }
#define DEFN_SYSCALL1(fn, num, P1) \
	long syscall_##fn(P1 p1) { return __cm_syscall1 (num, (long)(p1)); }
#define DEFN_SYSCALL2(fn, num, P1, P2) \
	long syscall_##fn(P1 p1, P2 p2) { return __cm_syscall2 (num, (long)(p1), (long)(p2)); }
#define DEFN_SYSCALL3(fn, num, P1, P2, P3) \
	long syscall_##fn(P1 p1, P2 p2, P3 p3) { return __cm_syscall3 (num, (long)(p1), (long)(p2), (long)(p3)); }
#define DEFN_SYSCALL4(fn, num, P1, P2, P3, P4) \
	long syscall_##fn(P1 p1, P2 p2, P3 p3, P4 p4) { return __cm_syscall4 (num, (long)(p1), (long)(p2), (long)(p3), (long)(p4)); }
#define DEFN_SYSCALL5(fn, num, P1, P2, P3, P4, P5) \
	long syscall_##fn(P1 p1, P2 p2, P3 p3, P4 p4, P5 p5) { return __cm_syscall5 (num, (long)(p1), (long)(p2), (long)(p3), (long)(p4), (long)(p5)); }

DECL_SYSCALL1(exit, int);
DECL_SYSCALL0(geteuid);
DECL_SYSCALL3(open, const char *, int, int);
DECL_SYSCALL3(read, int, char *, size_t);
DECL_SYSCALL3(write, int, char *, size_t);
DECL_SYSCALL1(close, int);
DECL_SYSCALL2(gettimeofday, void *, void *);
DECL_SYSCALL3(execve, char *, char **, char **);
DECL_SYSCALL0(fork);
DECL_SYSCALL0(getpid);
DECL_SYSCALL1(sbrk, int);
DECL_SYSCALL3(socket, int, int, int);
DECL_SYSCALL1(uname, struct utsname*);
DECL_SYSCALL5(openpty, int *, int *, char *, void *, void *);
DECL_SYSCALL3(seek, int, long, int);
DECL_SYSCALL2(stat, int, void *);
DECL_SYSCALL5(setsockopt,int,int,int,const void*,size_t);
DECL_SYSCALL3(bind,int,const void*,size_t);
DECL_SYSCALL4(accept,int,void*,size_t*,int);
DECL_SYSCALL2(listen,int,int);
DECL_SYSCALL3(connect,int,const void*,size_t);
DECL_SYSCALL2(dup2, int, int);
DECL_SYSCALL0(getuid);
DECL_SYSCALL1(setuid, unsigned int);
DECL_SYSCALL5(getsockopt,int,int,int,void*,size_t*);
DECL_SYSCALL1(reboot,int);
DECL_SYSCALL3(readdir, int, int, void *);
DECL_SYSCALL1(chdir, char *);
DECL_SYSCALL2(getcwd, char *, size_t);
DECL_SYSCALL3(clone, uintptr_t, uintptr_t, void *);
DECL_SYSCALL2(sethostname, char *, size_t);
DECL_SYSCALL2(gethostname, char *, size_t);
DECL_SYSCALL2(mkdir, char *, unsigned int);
DECL_SYSCALL2(shm_obtain, const char *, size_t *);
DECL_SYSCALL1(shm_release, const char *);
DECL_SYSCALL2(kill, int, int);
DECL_SYSCALL2(signal, int, void *);
DECL_SYSCALL3(recv,int,void*,int);
DECL_SYSCALL3(send,int,const void*,int);
DECL_SYSCALL0(gettid);
DECL_SYSCALL0(yield);
DECL_SYSCALL2(sysfunc, int, char **);
DECL_SYSCALL2(shutdown, int, int);
DECL_SYSCALL2(sleepabs, unsigned long, unsigned long);
DECL_SYSCALL2(sleep, unsigned long, unsigned long);
DECL_SYSCALL3(ioctl, int, unsigned long, void *);
DECL_SYSCALL2(access, char *, int);
DECL_SYSCALL2(statf, char *, void *);
DECL_SYSCALL2(chmod, char *, int);
DECL_SYSCALL1(umask, int);
DECL_SYSCALL1(unlink, char *);
DECL_SYSCALL3(waitpid, int, int *, int);
DECL_SYSCALL1(pipe,  int *);
DECL_SYSCALL5(mount, char *, char *, char *, unsigned long, void *);
DECL_SYSCALL2(symlink, const char *, const char *);
DECL_SYSCALL3(readlink, char *, char *, int);
DECL_SYSCALL2(lstat, char *, void *);
DECL_SYSCALL2(fswait,int,int*);
DECL_SYSCALL3(fswait2,int,int*,int);
DECL_SYSCALL3(chown,char*,int,int);
DECL_SYSCALL0(setsid);
DECL_SYSCALL2(setpgid,int,int);
DECL_SYSCALL1(getpgid,int);
DECL_SYSCALL4(fswait3, int, int*, int, int*);
DECL_SYSCALL0(getgid);
DECL_SYSCALL0(getegid);
DECL_SYSCALL1(setgid, unsigned int);
DECL_SYSCALL2(getgroups, int, int*);
DECL_SYSCALL2(setgroups, int, const int*);
DECL_SYSCALL1(times, struct tms*);
DECL_SYSCALL4(ptrace, int, int, void*, void*);
DECL_SYSCALL2(settimeofday, void *, void *);
