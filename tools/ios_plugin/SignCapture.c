/*
 * SignCapture.c -- pure-C SecurityGuard sign capturer for 升仕智行 (com.tayo.msbox 1.67)
 *
 * No Foundation, no SDK, no libobjc link: every objc entry point is resolved
 * with dlsym(RTLD_DEFAULT, ...) so the only dependency is libSystem.
 *
 * Built with:  zig cc -target aarch64-ios.15.0 -dynamiclib -L tools/ios_plugin/sdk
 *
 * Hooks:
 *   -[MPSignatureService signByAlgorithmType:signKey:autoCode:content:]
 *   -[MPSignatureService signBySignKey:autoCode:content:]
 *   -[MPSignatureService signBySecurityGuardWithType:signKey:autoCode:content:]
 *   -[SecurityGuardOpenSecureSignature signRequest:authCode:]
 *
 * Output: $HOME/Documents/sign_capture.log
 */

typedef void *id;
typedef void *SEL;
typedef void *Class;
typedef void *Method;
typedef void *IMP;

extern char *getenv(const char *name);
extern int open(const char *path, int flags, int mode);
extern long write(int fd, const void *buf, unsigned long n);
extern int close(int fd);
extern int snprintf(char *buf, unsigned long n, const char *fmt, ...);
extern unsigned long strlen(const char *s);
extern void *dlsym(void *handle, const char *symbol);

#define RTLD_DEFAULT ((void *)-2)

#define O_WRONLY 0x0001
#define O_CREAT 0x0200
#define O_APPEND 0x0008

static Class (*p_objc_getClass)(const char *);
static SEL (*p_sel_registerName)(const char *);
static Method (*p_class_getInstanceMethod)(Class, SEL);
static IMP (*p_method_getImplementation)(Method);
static IMP (*p_method_setImplementation)(Method, IMP);
static id (*p_objc_msgSend)(id, SEL, ...);
static void *(*p_dyld_get_image_header)(unsigned);
static long (*p_dyld_get_image_slide)(unsigned);

static char g_path[1024];
static char g_log_path[1024];
static char g_dump_path[1024];
static int g_ready = 0;
static SEL g_sel_utf8 = 0;

static void resolve(void) {
    p_objc_getClass = (Class (*)(const char *))dlsym(RTLD_DEFAULT, "objc_getClass");
    p_sel_registerName = (SEL (*)(const char *))dlsym(RTLD_DEFAULT, "sel_registerName");
    p_class_getInstanceMethod = (Method (*)(Class, SEL))dlsym(RTLD_DEFAULT, "class_getInstanceMethod");
    p_method_getImplementation = (IMP (*)(Method))dlsym(RTLD_DEFAULT, "method_getImplementation");
    p_method_setImplementation = (IMP (*)(Method, IMP))dlsym(RTLD_DEFAULT, "method_setImplementation");
    p_objc_msgSend = (id (*)(id, SEL, ...))dlsym(RTLD_DEFAULT, "objc_msgSend");
    p_dyld_get_image_header = (void *(*)(unsigned))dlsym(RTLD_DEFAULT, "_dyld_get_image_header");
    p_dyld_get_image_slide = (long (*)(unsigned))dlsym(RTLD_DEFAULT, "_dyld_get_image_vmaddr_slide");
    if (p_sel_registerName) g_sel_utf8 = p_sel_registerName("UTF8String");
}

static const char *ustr(id o) {
    if (!o || !p_objc_msgSend || !g_sel_utf8) return "(nil)";
    const char *p = (const char *)p_objc_msgSend(o, g_sel_utf8);
    return p ? p : "(null)";
}

static void logline(const char *s) {
    if (!g_ready) return;
    int fd = open(g_path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;
    write(fd, s, strlen(s));
    close(fd);
}

static IMP orig_algo = 0;
static IMP orig_signkey = 0;
static IMP orig_sg = 0;
static IMP orig_req = 0;

/* ------------------------------------------------------------------ */
/* SG runtime dump: pull the live module table + the embedded LVM data  */
/* out of the running process so it can be analysed offline on a PC.    */
/* ------------------------------------------------------------------ */

#define IMAGE_VM_BASE 0x100000000UL
#define TABLE_VM 0x10e7a6a48UL /* global holding the LVM module vector */

static int g_dumped = 0;

static unsigned long u64_at(unsigned long addr) {
    return *(volatile unsigned long *)addr;
}

static void write_mem_block(const char *path, unsigned long addr, unsigned long len) {
    int fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;
    char hdr[128];
    int n = snprintf(hdr, sizeof hdr, "BLOCK addr=%#lx len=%#lx\n", addr, len);
    write(fd, hdr, n);
    unsigned long done = 0;
    while (done < len) {
        unsigned long chunk = len - done;
        if (chunk > 65536) chunk = 65536;
        long w = write(fd, (const void *)(addr + done), chunk);
        if (w <= 0) break;
        done += (unsigned long)w;
    }
    close(fd);
}

static void dump_segment(const char *path, const char *logpath,
                         unsigned long base, const char *segname) {
    unsigned int ncmds = *(unsigned int *)(base + 16);
    unsigned long off = 32;
    for (unsigned int i = 0; i < ncmds; i++) {
        unsigned int cmd = *(unsigned int *)(base + off);
        unsigned int cmdsize = *(unsigned int *)(base + off + 4);
        if (cmd == 0x19) {
            char *sn = (char *)(base + off + 8);
            int match = 1;
            for (int k = 0; k < 16; k++) {
                if (sn[k] != segname[k]) { match = 0; break; }
                if (!segname[k]) break;
            }
            if (match) {
                unsigned long vmaddr = *(unsigned long *)(base + off + 24);
                unsigned long vmsize = *(unsigned long *)(base + off + 32);
                unsigned long filesize = *(unsigned long *)(base + off + 40);
                /* vmaddr in the load command is unslid; the live address is
                 * base + (vmaddr - IMAGE_VM_BASE).  Reading vmaddr directly
                 * dereferences unmapped memory and kills the process. */
                unsigned long live = base + (vmaddr - IMAGE_VM_BASE);
                unsigned long len = filesize ? filesize : vmsize;
                if (len > (64UL << 20)) len = 64UL << 20;
                char buf[256];
                snprintf(buf, sizeof buf,
                         "[dump] seg %s vmaddr=%#lx live=%#lx len=%#lx\n",
                         segname, vmaddr, live, len);
                logline(buf);
                if (len) write_mem_block(path, live, len);
                return;
            }
        }
        off += cmdsize;
    }
}

static void dump_sg(void) {
    if (g_dumped) return;
    g_dumped = 1;
    if (!p_dyld_get_image_header) return;
    unsigned long base = (unsigned long)p_dyld_get_image_header(0);
    if (!base) return;
    long slide = p_dyld_get_image_slide ? p_dyld_get_image_slide(0) : 0;
    char buf[256];
    snprintf(buf, sizeof buf, "[dump] image base=%#lx slide=%#lx\n", base, slide);
    logline(buf);

    const char *dpath = g_dump_path;
    write_mem_block(dpath, base + (TABLE_VM - IMAGE_VM_BASE), 0x400);
    unsigned long vec = u64_at(base + (TABLE_VM - IMAGE_VM_BASE));
    snprintf(buf, sizeof buf, "[dump] table_global=%#lx value=%#lx\n",
             base + (TABLE_VM - IMAGE_VM_BASE), vec);
    logline(buf);
    if (vec > 0x100000000UL && vec < 0x200000000UL) {
        write_mem_block(dpath, vec, 0x400);
    }
    dump_segment(dpath, g_log_path, base, "__DATA_CONST");
    dump_segment(dpath, g_log_path, base, "__DATA");
    logline("[dump] done\n");
}

static SEL g_sel_str_utf8 = 0;
static SEL g_sel_algo = 0;
static int g_probing = 0;
static int g_probes_done = 0;

/* Build an NSString from a C string without linking Foundation. */
static id mkstr(const char *s) {
    if (!p_objc_msgSend) return 0;
    Class nsstr = p_objc_getClass("NSString");
    if (!nsstr) return 0;
    if (!g_sel_str_utf8) g_sel_str_utf8 = p_sel_registerName("stringWithUTF8String:");
    return p_objc_msgSend((id)nsstr, g_sel_str_utf8, s);
}

/* Sign a fixed set of probe strings with the very same key/autoCode the app
 * used, so the log contains (content, sign) pairs for content we control.
 * "ts=Q91R9cK" is the known-answer probe: ebb920bed14526d9bfef31d062411ed9. */
static void run_probes(id self, id signKey, id autoCode) {
    static const char *probes[] = {
        "ts=Q91R9cK", "", "A", "AA", "AAA", "abc",
        "0123456789abcdef0123456789abcdef",
        "Operation-Type=com.tayo.msbox.login&Request-Data=&Ts=Q91R9cK",
    };
    if (g_probing || g_probes_done) return;
    g_probing = 1;
    int ok = 0;
    for (unsigned i = 0; i < sizeof(probes) / sizeof(probes[0]); i++) {
        id cs = mkstr(probes[i]);
        if (!cs) break;
        id r = ((id (*)(id, SEL, long, id, id, id))orig_algo)(self, g_sel_algo, 0, signKey, autoCode, cs);
        char buf[1024];
        snprintf(buf, sizeof buf, "[probe] content=%s\n  sign=%s\n", probes[i], ustr(r));
        logline(buf);
        if (r) ok++;
    }
    g_probes_done = ok >= 4;
    g_probing = 0;
}

static id hook_algo(id self, SEL _cmd, long type, id signKey, id autoCode, id content) {
    id r = ((id (*)(id, SEL, long, id, id, id))orig_algo)(self, _cmd, type, signKey, autoCode, content);
    char buf[8192];
    snprintf(buf, sizeof buf,
             "[algo] type=%ld key=%s autoCode=%s\n  content=%s\n  sign=%s\n",
             type, ustr(signKey), ustr(autoCode), ustr(content), ustr(r));
    logline(buf);
    {
        /* Only touch SG again / dump memory on a real business sign
         * (login or API call).  SG also signs short blobs while the app is
         * still launching; calling back into it there risks a deadlock or a
         * watchdog kill. */
        const char *cs = ustr(content);
        unsigned long clen = cs ? strlen(cs) : 0;
        if (clen > 64) {
            run_probes(self, signKey, autoCode);
            dump_sg();
        }
    }
    return r;
}

static id hook_signkey(id self, SEL _cmd, id signKey, id autoCode, id content) {
    id r = ((id (*)(id, SEL, id, id, id))orig_signkey)(self, _cmd, signKey, autoCode, content);
    char buf[8192];
    snprintf(buf, sizeof buf,
             "[signKey] key=%s autoCode=%s\n  content=%s\n  sign=%s\n",
             ustr(signKey), ustr(autoCode), ustr(content), ustr(r));
    logline(buf);
    return r;
}

static id hook_sg(id self, SEL _cmd, long type, id signKey, id autoCode, id content) {
    id r = ((id (*)(id, SEL, long, id, id, id))orig_sg)(self, _cmd, type, signKey, autoCode, content);
    char buf[8192];
    snprintf(buf, sizeof buf,
             "[sg] type=%ld key=%s autoCode=%s\n  content=%s\n  sign=%s\n",
             type, ustr(signKey), ustr(autoCode), ustr(content), ustr(r));
    logline(buf);
    return r;
}

static id hook_req(id self, SEL _cmd, id ctx, id authCode) {
    id r = ((id (*)(id, SEL, id, id))orig_req)(self, _cmd, ctx, authCode);
    char buf[4096];
    snprintf(buf, sizeof buf, "[signRequest] authCode=%s sign=%s\n", ustr(authCode), ustr(r));
    logline(buf);
    return r;
}

static void swizzle(const char *cls, const char *sel, IMP newimp, IMP *out) {
    if (!p_objc_getClass) return;
    Class c = p_objc_getClass(cls);
    if (!c) return;
    Method m = p_class_getInstanceMethod(c, p_sel_registerName(sel));
    if (!m) return;
    *out = p_method_getImplementation(m);
    p_method_setImplementation(m, newimp);
}

__attribute__((constructor)) static void signcapture_init(void) {
    const char *home = getenv("HOME");
    if (!home) return;
    snprintf(g_path, sizeof g_path, "%s/Documents/sign_capture.log", home);
    snprintf(g_log_path, sizeof g_log_path, "%s/Documents/sign_capture.log", home);
    snprintf(g_dump_path, sizeof g_dump_path, "%s/Documents/sg_dump.bin", home);
    g_ready = 1;
    resolve();
    logline("[SignCapture] dylib loaded\n");
    if (!p_objc_msgSend) {
        logline("[SignCapture] FATAL: objc runtime symbols not resolved\n");
        return;
    }

    swizzle("MPSignatureService", "signByAlgorithmType:signKey:autoCode:content:",
            (IMP)hook_algo, &orig_algo);
    g_sel_algo = p_sel_registerName("signByAlgorithmType:signKey:autoCode:content:");
    swizzle("MPSignatureService", "signBySignKey:autoCode:content:",
            (IMP)hook_signkey, &orig_signkey);
    swizzle("MPSignatureService", "signBySecurityGuardWithType:signKey:autoCode:content:",
            (IMP)hook_sg, &orig_sg);
    swizzle("SecurityGuardOpenSecureSignature", "signRequest:authCode:",
            (IMP)hook_req, &orig_req);

    char buf[256];
    snprintf(buf, sizeof buf, "[SignCapture] hooks: algo=%d signkey=%d sg=%d req=%d\n",
             orig_algo != 0, orig_signkey != 0, orig_sg != 0, orig_req != 0);
    logline(buf);
}
