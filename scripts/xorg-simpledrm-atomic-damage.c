/*
 * MRR-W29 diagnostic workaround for partial simpledrm atomic updates.
 *
 * Xorg's modesetting driver normally attaches an FB_DAMAGE_CLIPS blob to
 * every atomic commit.  On this tablet the firmware framebuffer is exposed
 * by simpledrm and the partial copy path can leave the old window border on
 * screen.  Clearing only this property makes simpledrm copy the complete
 * shadow framebuffer while retaining GPU rendering in glamor.  The wrapper
 * is opt-in and only acts on a device whose DRM name is simpledrm.
 *
 * Enable with MRR_ATOMIC_FULL_DAMAGE=1 and preload into Xorg only.  It is a
 * fallback for diagnosis, not a generic libdrm change.
 */
#define _GNU_SOURCE

#include <dlfcn.h>
#include <errno.h>
#include <stdint.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <xf86drm.h>
#include <xf86drmMode.h>
#include <drm.h>

typedef int (*ioctl_fn)(int, int, ...);

static ioctl_fn real_ioctl;
static int checked_fd = -1;
static int is_simpledrm;
static unsigned forced_updates;
static int in_property_lookup;

static int
device_is_simpledrm(int fd)
{
   if (checked_fd == fd)
      return is_simpledrm;

   drmVersionPtr version = drmGetVersion(fd);
   is_simpledrm = version && version->name &&
                  !strcmp(version->name, "simpledrm");
   if (version)
      drmFreeVersion(version);
   checked_fd = fd;
   return is_simpledrm;
}

static int
atomic_property_is_damage(int fd, uint32_t property_id)
{
   drmModePropertyPtr property;
   int result;

   /* drmModeGetProperty itself uses ioctl; avoid recursing into the wrapper. */
   in_property_lookup = 1;
   property = drmModeGetProperty(fd, property_id);
   in_property_lookup = 0;
   result = property && property->name &&
            !strcmp(property->name, "FB_DAMAGE_CLIPS");
   if (property)
      drmModeFreeProperty(property);
   return result;
}

int
ioctl(int fd, int request, ...)
{
   va_list ap;
   void *argument;

   if (!real_ioctl)
      real_ioctl = (ioctl_fn)dlsym(RTLD_NEXT, "ioctl");
   if (!real_ioctl) {
      errno = ENOSYS;
      return -1;
   }

   va_start(ap, request);
   argument = va_arg(ap, void *);
   va_end(ap);

   if (!getenv("MRR_ATOMIC_FULL_DAMAGE") || in_property_lookup ||
       (unsigned)request != DRM_IOCTL_MODE_ATOMIC || !argument ||
       !device_is_simpledrm(fd))
      return real_ioctl(fd, request, argument);

   struct drm_mode_atomic *atomic = argument;
   uint32_t *counts = (uint32_t *)(uintptr_t)atomic->count_props_ptr;
   uint32_t *properties = (uint32_t *)(uintptr_t)atomic->props_ptr;
   uint64_t *values = (uint64_t *)(uintptr_t)atomic->prop_values_ptr;
   uint32_t total = 0;

   if (!counts || !properties || !values || atomic->count_objs > 64)
      return real_ioctl(fd, request, argument);

   for (uint32_t object = 0; object < atomic->count_objs; ++object) {
      if (counts[object] > 256 || total > 4096 - counts[object])
         return real_ioctl(fd, request, argument);
      total += counts[object];
   }

   uint32_t changed[4096];
   uint32_t changed_count = 0;
   for (uint32_t i = 0; i < total; ++i) {
      if (atomic_property_is_damage(fd, properties[i])) {
         changed[changed_count++] = i;
         values[i] = 0;
      }
   }
   if (changed_count) {
      forced_updates += changed_count;
      if (forced_updates <= changed_count || !(forced_updates % 1000))
         fprintf(stderr, "MRR simpledrm: full atomic damage update %u\n",
                 forced_updates);
   }

   int result = real_ioctl(fd, request, argument);
   for (uint32_t i = 0; i < changed_count; ++i)
      values[changed[i]] = 0; /* zero is the safe no-clips value */
   return result;
}
