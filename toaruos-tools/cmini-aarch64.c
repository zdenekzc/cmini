/* cmini-aarch64.c - /bin/cmini of the aarch64 ToaruOS image.
 *
 * cmini has only the x86-64 pasm back end; on aarch64 the same front-end is
 * used through cmini-translate.bin (C-- to C) and the ToaruOS TinyCC
 * (C to aarch64), with cminirt.o as the runtime library.  The command line of
 * cmini is kept for the options used by tiny-ide / the examples:
 *
 *   cmini -L /lib -I dir [-iquote dir] [-D name[=value]] -o prog source.cc
 *   cmini -L /lib -c obj.o source.c
 *
 * (cmini-translate.bin and TinyCC are in /extras/cmini-toaru and /extras/tcc.)
 */
#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/wait.h>

#define DEF_TRANSLATE   "/extras/cmini-toaru/bin/cmini-translate.bin"
#define DEF_INCLUDE     "/extras/cmini-toaru/include"
#define DEF_LIB         "/extras/cmini-toaru/lib"
#define TCC             "/extras/tcc/bin/tcc"

static void usage(FILE * f)
{
    fprintf(f,
        "usage: cmini.bin [options] source\n"
        "  aarch64 ToaruOS: cmini-translate.bin (C-- to C) + TinyCC (C to aarch64)\n"
        "  -L dir     ToaruOS libc directory (accepted for cmini compatibility)\n"
        "  -I dir     include directory of the source (e.g. ownheaders)\n"
        "  -iquote dir, -D name[=value], -n, -C   passed to cmini-translate\n"
        "  -o prog    program (translated C, cminirt.o + libc of ToaruOS)\n"
        "  -c obj.o   relocatable object\n"
        "  -h         this help; -v version\n");
}

/* cmini ownheaders are for cmini-translate only; TinyCC must see the ToaruOS headers */
static int is_ownheaders_dir(const char * dir)
{
    char path[600];
    snprintf(path, sizeof(path), "%s/iostream", dir);
    if (access(path, R_OK) != 0) return 0;
    snprintf(path, sizeof(path), "%s/containers.h", dir);
    return access(path, R_OK) == 0;
}

static int run_tool(char ** argv)
{
    pid_t pid = fork();
    if (pid < 0) {
        perror("fork");
        return 127;
    }
    if (pid == 0) {
        execvp(argv[0], argv);
        perror(argv[0]);
        _exit(127);
    }
    int status = 0;
    while (waitpid(pid, &status, 0) < 0) { }
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return 1;
}

int main(int argc, char ** argv)
{
    const char * out = NULL;
    const char * src = NULL;
    int objmode = 0;
    int have_default_include = 0;

    /* options forwarded to cmini-translate (in order), -I dirs and -D for TinyCC */
    const char * t_opts[256];
    int n_t = 0;
    const char * incs[64];
    int n_inc = 0;
    const char * defs[64];
    int n_def = 0;

    for (int i = 1; i < argc; ++i) {
        const char * a = argv[i];
        if (a[0] == '-' && a[1] != 0) {
            if (strcmp(a, "-h") == 0 || strcmp(a, "--help") == 0) { usage(stdout); return 0; }
            if (strcmp(a, "-v") == 0 || strcmp(a, "--version") == 0) {
                puts("cmini (aarch64, cmini-translate + TinyCC)");
                return 0;
            }
            if (strcmp(a, "-C") == 0 || strcmp(a, "-V") == 0) continue;
            if (strcmp(a, "-n") == 0) { t_opts[n_t++] = "-n"; continue; }
            if (strcmp(a, "-T") == 0) {
                fprintf(stderr, "cmini (aarch64): -T (own runtime) is not supported; use -L /lib\n");
                return 2;
            }
            if (strcmp(a, "-L") == 0) { if (i + 1 < argc) i++; continue; }
            if (strcmp(a, "-o") == 0) {
                if (i + 1 >= argc) { usage(stderr); return 2; }
                out = argv[++i];
                continue;
            }
            if (strcmp(a, "-c") == 0) {
                if (i + 1 >= argc) { usage(stderr); return 2; }
                objmode = 1;
                out = argv[++i];
                continue;
            }
            if (strcmp(a, "-I") == 0 || strncmp(a, "-I", 2) == 0) {
                const char * dir;
                if (a[2]) dir = a + 2;
                else {
                    if (i + 1 >= argc) { usage(stderr); return 2; }
                    dir = argv[++i];
                }
                if (is_ownheaders_dir(dir)) {
                    have_default_include = 1;
                } else {
                    t_opts[n_t++] = "-I";
                    t_opts[n_t++] = dir;
                    if (n_inc < 64) incs[n_inc++] = dir;
                }
                continue;
            }
            if (strcmp(a, "-iquote") == 0) {
                if (i + 1 >= argc) { usage(stderr); return 2; }
                t_opts[n_t++] = "-iquote";
                t_opts[n_t++] = argv[++i];
                continue;
            }
            if (strncmp(a, "-iquote", 7) == 0 && a[7]) {
                t_opts[n_t++] = "-iquote";
                t_opts[n_t++] = a + 7;
                continue;
            }
            if (strcmp(a, "-D") == 0) {
                if (i + 1 >= argc) { usage(stderr); return 2; }
                const char * def = argv[++i];
                t_opts[n_t++] = "-D";
                t_opts[n_t++] = def;
                if (n_def < 64) defs[n_def++] = def;
                continue;
            }
            if (strncmp(a, "-D", 2) == 0 && a[2]) {
                const char * def = a + 2;
                t_opts[n_t++] = "-D";
                t_opts[n_t++] = def;
                if (n_def < 64) defs[n_def++] = def;
                continue;
            }
            fprintf(stderr, "cmini.bin: unknown option %s\n", a);
            usage(stderr);
            return 2;
        }
        src = a;
    }

    if (!src || (!out && !objmode)) {
        usage(stderr);
        return 2;
    }
    (void)have_default_include; /* we always append CMINI_INCLUDE at the end */

    char tmpc[128];
    snprintf(tmpc, sizeof(tmpc), "/tmp/cmini-%d.c", (int)getpid());

    /* tools and headers next to this program: <dir>/cmini-translate.bin,
       <dir>/../include (ownheaders), <dir>/../lib (cminirt.h, cminirt.o) */
    char root[512] = "/extras/cmini-toaru";
    char translate[600], include[600], libdir[600], cminirt[600], calloc_obj[600], compat[600];
    {
        char self[512];
        ssize_t n = readlink("/proc/self/exe", self, sizeof(self) - 1);
        if (n > 0) {
            self[n] = 0;
            char * slash = strrchr(self, '/');
            if (slash && slash != self) {
                *slash = 0;
                /* self is <root>/bin */
                char * bin = strrchr(self, '/');
                if (bin && bin != self) {
                    *bin = 0;
                    snprintf(root, sizeof(root), "%s", self);
                }
            }
        }
    }
    snprintf(translate, sizeof(translate), "%s/bin/cmini-translate.bin", root);
    snprintf(include, sizeof(include), "%s/include", root);
    snprintf(libdir, sizeof(libdir), "%s/lib", root);
    snprintf(cminirt, sizeof(cminirt), "%s/lib/cminirt.o", root);
    snprintf(calloc_obj, sizeof(calloc_obj), "%s/lib/calloc_zero.o", root);
    snprintf(compat, sizeof(compat), "%s/include/cmini-compat.h", root);

    /* 1. cmini-translate.bin (C-- -> C) */
    char * ta[320];
    int tn = 0;
    ta[tn++] = translate;
    ta[tn++] = "-C";
    for (int i = 0; i < n_t; ++i) ta[tn++] = (char *)t_opts[i];
    ta[tn++] = "-I";
    ta[tn++] = include;
    ta[tn++] = "-o";
    ta[tn++] = tmpc;
    ta[tn++] = (char *)src;
    ta[tn] = NULL;

    int rc = run_tool(ta);
    if (rc != 0) return rc;

    /* 2. TinyCC: C -> aarch64 object or program (with cminirt.o) */
    char * ca[320];
    int cn = 0;
    ca[cn++] = (char *)TCC;
    ca[cn++] = "-w";
    /* The same ToaruOS declarations and aarch64 uintmax_t as the cross build. */
    ca[cn++] = "-include";
    ca[cn++] = compat;
    ca[cn++] = "-D__UINTMAX_TYPE__=long unsigned int";
    for (int i = 0; i < n_def; ++i) {
        ca[cn++] = "-D";
        ca[cn++] = (char *)defs[i];
    }
    for (int i = 0; i < n_inc; ++i) {
        ca[cn++] = "-I";
        ca[cn++] = (char *)incs[i];
    }
    ca[cn++] = "-I";
    ca[cn++] = libdir;          /* cminirt.h (not the ownheaders of cmini) */
    if (objmode) {
        ca[cn++] = "-c";
        ca[cn++] = "-o";
        ca[cn++] = (char *)out;
        ca[cn++] = tmpc;
    } else {
        ca[cn++] = "-o";
        ca[cn++] = (char *)out;
        ca[cn++] = tmpc;
        ca[cn++] = cminirt;
        ca[cn++] = calloc_obj;
    }
    ca[cn] = NULL;

    rc = run_tool(ca);
    unlink(tmpc);
    return rc;
}
