/* Bounded 512-byte-sector view of the identified permanent ESP on 4K UFS.
 * The shell caller additionally verifies GPT name, start and partition size.
 * No filesystem write occurs here. Caller must detach after unmounting.
 */
#define _GNU_SOURCE
#include <fcntl.h>
#include <linux/fs.h>
#include <linux/loop.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

/* Permanent dual-boot layout v3: 160 MiB FAT ESP carrying stockboot.img. */
#define ESP_BYTES (160ULL * 1024 * 1024)
#define PATCH_BYTES (256ULL * 1024 * 1024)

static int matches(int fd, off_t off, const void *expected, size_t size)
{
    unsigned char buf[32];
    return size <= sizeof(buf) && pread(fd, buf, size, off) == (ssize_t)size &&
           memcmp(buf, expected, size) == 0;
}

int main(int argc, char **argv)
{
    int fd = -1, ctl = -1, loop = -1, result = 1, attached = 0;
    struct stat st;
    uint64_t size = 0;
    char path[64];
    struct loop_config config = {0};
    struct loop_info64 info = {0};
    int logical = 0;
    uint64_t offset = 0;
    uint64_t limit = ESP_BYTES;
    if (argc != 2) {
        fprintf(stderr, "usage: mrr-diag-loop /dev/identified-test-patch\n");
        return 2;
    }
    fd = open(argv[1], O_RDWR | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0 || fstat(fd, &st) || !S_ISBLK(st.st_mode) ||
        ioctl(fd, BLKGETSIZE64, &size) || size != PATCH_BYTES ||
        !matches(fd, 11, "\x00\x02", 2) ||
        !matches(fd, 19, "\x00\x00", 2) ||
        /* BPB total sectors (32-bit LE): 327680 = 160 MiB v3 ESP. */
        !matches(fd, 32, "\x00\x00\x05\x00", 4) ||
        !matches(fd, 71, "MRR_ESP    ", 11) ||
        !matches(fd, 82, "FAT32   ", 8)) {
        fprintf(stderr, "refusing unrecognized permanent patch device\n");
        goto done;
    }
    ctl = open("/dev/loop-control", O_RDWR | O_CLOEXEC);
    if (ctl < 0) { perror("loop-control"); goto done; }
    int number = ioctl(ctl, LOOP_CTL_GET_FREE);
    if (number < 0) { perror("LOOP_CTL_GET_FREE"); goto done; }
    snprintf(path, sizeof(path), "/dev/loop%d", number);
    loop = open(path, O_RDWR | O_CLOEXEC);
    if (loop < 0) { perror("open loop"); goto done; }
    config.fd = fd;
    config.block_size = 512;
    config.info.lo_offset = offset;
    config.info.lo_sizelimit = limit;
    /* Explicit detach by the caller: AUTOCLEAR would detach before mount. */
    if (ioctl(loop, LOOP_CONFIGURE, &config)) {
        perror("LOOP_CONFIGURE"); goto done;
    }
    attached = 1;
    if (ioctl(loop, LOOP_GET_STATUS64, &info) || info.lo_offset != offset ||
        info.lo_sizelimit != limit || ioctl(loop, BLKGETSIZE64, &size) ||
        size != limit || ioctl(loop, BLKSSZGET, &logical) || logical != 512) {
        fprintf(stderr, "loop geometry verification failed\n"); goto done;
    }
    if (printf("%s\n", path) < 0 || fflush(stdout)) goto done;
    result = 0;
done:
    if (result && attached && ioctl(loop, LOOP_CLR_FD)) perror("loop cleanup");
    if (loop >= 0) close(loop);
    if (ctl >= 0) close(ctl);
    if (fd >= 0) close(fd);
    return result;
}
