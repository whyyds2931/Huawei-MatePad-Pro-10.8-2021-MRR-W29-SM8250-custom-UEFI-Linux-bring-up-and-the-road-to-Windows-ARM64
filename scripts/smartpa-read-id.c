/* MRR W29_VA documented SmartPA identity reads. No codec register writes.
 * Optional GPIO109 high tests the active-low-reset alternative. Always
 * restore the original input direction; never run with an audio card active.
 */
#include <errno.h>
#include <fcntl.h>
#include <linux/gpio.h>
#include <linux/i2c.h>
#include <linux/i2c-dev.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int resetfd = -1;
static void restore(void)
{
    if (resetfd < 0) return;
    struct gpio_v2_line_config cfg = {.flags = GPIO_V2_LINE_FLAG_INPUT};
    if (ioctl(resetfd, GPIO_V2_LINE_SET_CONFIG_IOCTL, &cfg))
        perror("RESTORE GPIO109 INPUT FAILED");
    else
        puts("GPIO109 restored to input");
    close(resetfd);
    resetfd = -1;
}
static volatile sig_atomic_t interrupted;
static void on_signal(int sig) { interrupted = sig; }

static int release_reset(void)
{
    for (int n = 0; n < 32; n++) {
        char path[40];
        snprintf(path, sizeof(path), "/dev/gpiochip%d", n);
        int fd = open(path, O_RDWR | O_CLOEXEC);
        if (fd < 0) continue;
        struct gpiochip_info chip = {0};
        if (ioctl(fd, GPIO_GET_CHIPINFO_IOCTL, &chip) ||
            strcmp(chip.label, "f100000.pinctrl") || chip.lines != 181) {
            close(fd); continue;
        }
        struct gpio_v2_line_info info = {.offset = 109};
        if (ioctl(fd, GPIO_V2_GET_LINEINFO_IOCTL, &info) ||
            !(info.flags & GPIO_V2_LINE_FLAG_INPUT) ||
            (info.flags & GPIO_V2_LINE_FLAG_USED)) {
            fprintf(stderr, "GPIO109 must be unused and input; refusing\n");
            close(fd); return -1;
        }
        struct gpio_v2_line_request req = {0};
        req.offsets[0] = 109;
        req.num_lines = 1;
        req.config.flags = GPIO_V2_LINE_FLAG_OUTPUT;
        req.config.num_attrs = 1;
        req.config.attrs[0].attr.id = GPIO_V2_LINE_ATTR_ID_OUTPUT_VALUES;
        req.config.attrs[0].attr.values = 1;
        req.config.attrs[0].mask = 1;
        strcpy(req.consumer, "mrr-smartpa-id-only");
        int rc = ioctl(fd, GPIO_V2_GET_LINE_IOCTL, &req);
        close(fd);
        if (rc) { perror("request GPIO109 high"); return -1; }
        resetfd = req.fd;
        usleep(200000);
        puts("GPIO109 high for identity reads only");
        return 0;
    }
    fprintf(stderr, "Expected TLMM controller not found\n");
    return -1;
}

int main(int argc, char **argv)
{
    int high = argc == 2 && !strcmp(argv[1], "--reset-high");
    if (argc != 1 && !high) return 2;
    char path[512] = {0};
    ssize_t len = readlink("/sys/bus/i2c/devices/i2c-3", path, sizeof(path)-1);
    if (len < 0 || !strstr(path, "/98c000.i2c/i2c-3")) {
        fprintf(stderr, "Expected MRR I2C3 path missing\n"); return 1;
    }
    if (access("/proc/asound/card0", F_OK) == 0) {
        fprintf(stderr, "Audio card active; refusing reset test\n"); return 1;
    }
    int fd = open("/dev/i2c-3", O_RDWR | O_CLOEXEC);
    if (fd < 0) { perror("I2C3"); return 1; }
    atexit(restore);
    signal(SIGINT, on_signal); signal(SIGTERM, on_signal); signal(SIGALRM, on_signal);
    alarm(5);
    if (high && release_reset()) { close(fd); return 1; }
    int found = 0;
    for (int group = 0; group < 3 && !interrupted; group++) {
        int base = group == 0 ? 0x30 : group == 1 ? 0x34 : 0x50;
        for (int addr = base; addr < base+4 && !interrupted; addr++) {
            unsigned char reg[4] = {group == 1 ? 3 : 0}, data[4] = {0};
            struct i2c_msg msgs[] = {
                {.addr=addr, .len=group == 2 ? 4 : 1, .buf=reg},
                {.addr=addr, .flags=I2C_M_RD, .len=group == 2 ? 4 : 2, .buf=data},
            };
            struct i2c_rdwr_ioctl_data xfer = {.msgs=msgs, .nmsgs=2};
            int rc = ioctl(fd, I2C_RDWR, &xfer);
            if (rc != 2) printf("0x%02x: %s\n", addr, strerror(errno));
            else {
                found++;
                printf("0x%02x ID:", addr);
                for (int b = 0; b < msgs[1].len; b++) printf(" %02x", data[b]);
                puts("");
            }
        }
    }
    restore();
    alarm(0);
    close(fd);
    printf("Responding candidates: %d\n", found);
    return interrupted ? 1 : 0;
}
