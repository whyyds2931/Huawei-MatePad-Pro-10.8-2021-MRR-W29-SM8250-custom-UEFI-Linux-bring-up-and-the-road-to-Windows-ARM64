/* Open the msm render node and query GPU identity. No render stress test. */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <drm/msm_drm.h>
#include <unistd.h>
int main(void) {
    int fd = open("/dev/dri/renderD128", O_RDWR | O_CLOEXEC);
    if (fd < 0) { perror("open renderD128"); return 1; }
    struct drm_msm_param p = { .pipe = MSM_PIPE_3D0, .param = MSM_PARAM_GPU_ID };
    if (ioctl(fd, DRM_IOCTL_MSM_GET_PARAM, &p)) {
        perror("MSM_GET_PARAM GPU_ID"); close(fd); return 2;
    }
    printf("MSM GPU_ID=%llu (expected 650)\n", (unsigned long long)p.value);
    close(fd);
    return p.value == 650 ? 0 : 3;
}
