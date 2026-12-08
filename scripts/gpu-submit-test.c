/* Exercise A650 command submission with a single CP_NOP and a bounded fence.
 * Packet encoding follows adreno_gpu.h PKT7 and adreno_pm4.xml CP_NOP.
 * This checks execution/synchronization, not rendered pixels or performance.
 */
#include <drm/msm_drm.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

int main(void) {
    int fd = open("/dev/dri/renderD128", O_RDWR | O_CLOEXEC);
    if (fd < 0) { perror("open"); return 1; }
    struct drm_msm_param p = { .pipe=MSM_PIPE_3D0, .param=MSM_PARAM_GPU_ID };
    if (ioctl(fd, DRM_IOCTL_MSM_GET_PARAM, &p) || p.value != 650) {
        perror("GPU ID"); return 2;
    }
    struct drm_msm_gem_new n = { .size=4096, .flags=MSM_BO_WC };
    if (ioctl(fd, DRM_IOCTL_MSM_GEM_NEW, &n)) { perror("GEM_NEW"); return 3; }
    struct drm_msm_gem_info i = { .handle=n.handle, .info=MSM_INFO_GET_OFFSET };
    if (ioctl(fd, DRM_IOCTL_MSM_GEM_INFO, &i)) { perror("GEM_INFO"); return 4; }
    uint32_t *map = mmap(NULL, 4096, PROT_READ|PROT_WRITE, MAP_SHARED, fd, i.value);
    if (map == MAP_FAILED) { perror("mmap"); return 5; }
    map[0] = 0x70100001; /* type 7, CP_NOP (0x10), count 1, odd parity bits 0 */
    map[1] = 0;
    __sync_synchronize();
    struct drm_msm_gem_submit_bo bo = { .flags=MSM_SUBMIT_BO_READ, .handle=n.handle };
    struct drm_msm_gem_submit_cmd cmd = { .type=MSM_SUBMIT_CMD_BUF, .size=8 };
    for (int iteration=0; iteration<8; ++iteration) {
        struct drm_msm_gem_submit s = { .flags=MSM_PIPE_3D0, .nr_bos=1, .nr_cmds=1,
            .bos=(uintptr_t)&bo, .cmds=(uintptr_t)&cmd };
        if (ioctl(fd, DRM_IOCTL_MSM_GEM_SUBMIT, &s)) { perror("SUBMIT"); return 6; }
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        struct drm_msm_wait_fence w = { .fence=s.fence,
            .timeout={ .tv_sec=now.tv_sec+3, .tv_nsec=now.tv_nsec } };
        if (ioctl(fd, DRM_IOCTL_MSM_WAIT_FENCE, &w)) { perror("WAIT_FENCE"); return 7; }
        printf("A650 CP_NOP %d/8 fence=%u completed\n", iteration+1, s.fence);
        fflush(stdout);
        usleep(500000);
    }
    munmap(map,4096);
    close(fd);
    return 0;
}
