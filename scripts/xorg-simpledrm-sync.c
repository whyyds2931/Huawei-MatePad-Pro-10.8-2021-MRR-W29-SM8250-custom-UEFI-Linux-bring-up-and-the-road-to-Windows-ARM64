/* Diagnostic Xorg-only shim: finish the current glamor context before
 * simpledrm's CPU copy triggered by drmModeDirtyFB. No device writes outside
 * the normal display ioctl. Do not preload into applications or other drivers.
 * gcc -shared -fPIC -O2 -Wall -Wextra -Werror -I/usr/include/libdrm 
 *     xorg-simpledrm-sync.c -o mrr-simpledrm-sync.so -ldrm -ldl
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <xf86drm.h>
#include <xf86drmMode.h>

int drmModeDirtyFB(int fd, uint32_t fb, drmModeClipPtr clips, uint32_t nclips)
{
    typedef int (*dirty_fn)(int, uint32_t, drmModeClipPtr, uint32_t);
    static dirty_fn real_dirty;
    static int checked_fd = -1, is_simple;
    static unsigned synced, no_context;
    if (!real_dirty) real_dirty = (dirty_fn)dlsym(RTLD_NEXT, "drmModeDirtyFB");
    if (!real_dirty) { errno = ENOSYS; return -ENOSYS; }
    if (checked_fd != fd) {
        drmVersionPtr v = drmGetVersion(fd);
        is_simple = v && v->name && !strcmp(v->name, "simpledrm");
        if (v) drmFreeVersion(v);
        checked_fd = fd;
    }
    if (is_simple) {
        /* libepoxy exposes dispatch function pointers rather than GL symbols. */
        void *(**current)(void) = dlsym(RTLD_DEFAULT, "epoxy_eglGetCurrentContext");
        void (**finish)(void) = dlsym(RTLD_DEFAULT, "epoxy_glFinish");
        if (current && finish && (*current)()) {
            (*finish)();
            if (++synced == 1 || synced % 1000 == 0)
                fprintf(stderr, "MRR simpledrm: synchronized %u dirty updates\n", synced);
        } else if (++no_context == 1) {
            fprintf(stderr, "MRR simpledrm: dirty update without current EGL context\n");
        }
    }
    /* Opt-in experiment to distinguish missed damage from synchronization. */
    if (is_simple && getenv("MRR_FULL_DAMAGE"))
        return real_dirty(fd, fb, NULL, 0);
    return real_dirty(fd, fb, clips, nclips);
}
