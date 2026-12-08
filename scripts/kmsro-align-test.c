/* Diagnostic workaround for Mesa 25.1 A6xx KMSRO missing bottom padding.
 * Preload only into this tablet's GPU Xorg/test clients. No modesetting here.
 * gcc -shared -fPIC -O2 -Wall -Wextra -Werror -I/usr/include/libdrm
 *     kmsro-align-test.c -o mrr-kmsro-align.so -ldrm -ldl
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdint.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <xf86drm.h>
#include <drm_mode.h>

int ioctl(int fd, int request, ...)
{
    va_list args;
    va_start(args, request);
    void *arg = va_arg(args, void *);
    va_end(args);
    typedef int (*ioctl_fn)(int, int, ...);
    static ioctl_fn next;
    if (!next) next = (ioctl_fn)dlsym(RTLD_NEXT, "ioctl");
    if (!next) { errno = ENOSYS; return -1; }
    if ((unsigned)request != DRM_IOCTL_MODE_CREATE_DUMB || !arg)
        return next(fd, request, arg);
    drmVersionPtr v = drmGetVersion(fd);
    int simple = v && v->name && !strcmp(v->name, "simpledrm");
    if (v) drmFreeVersion(v);
    if (!simple) return next(fd, request, arg);
    struct drm_mode_create_dumb *d = arg;
    uint32_t height = d->height;
    if (height > UINT32_MAX - 3) { errno = EOVERFLOW; return -1; }
    d->height = (height + 3) & ~3u;
    int ret = next(fd, request, arg);
    if (!ret && d->height != height)
        fprintf(stderr, "MRR KMSRO padding: %ux%u -> %u rows, pitch=%u size=%llu\n",
            d->width, height, d->height, d->pitch, (unsigned long long)d->size);
    d->height = height;
    return ret;
}
