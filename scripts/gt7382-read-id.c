/* Read only documented GT7382 ID registers. Optional board-checked GPIO reset;
 * no I2C configuration writes, scanning, firmware update, or flash access. */
#include <fcntl.h>
#include <linux/gpio.h>
#include <linux/i2c.h>
#include <linux/i2c-dev.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int reset_touch(void)
{
    for (int n = 0; n < 32; n++) {
        char path[32];
        snprintf(path, sizeof(path), "/dev/gpiochip%d", n);
        int fd = open(path, O_RDWR | O_CLOEXEC);
        if (fd < 0) continue;
        struct gpiochip_info chip = {0};
        if (ioctl(fd, GPIO_GET_CHIPINFO_IOCTL, &chip) ||
            strcmp(chip.label, "f100000.pinctrl") || chip.lines != 181) {
            close(fd); continue;
        }
        struct gpio_v2_line_request request = {0};
        request.offsets[0] = 38;
        request.num_lines = 1;
        request.config.flags = GPIO_V2_LINE_FLAG_OUTPUT;
        snprintf(request.consumer, sizeof(request.consumer), "mrr-touch-id");
        if (ioctl(fd, GPIO_V2_GET_LINE_IOCTL, &request)) {
            perror("request touch reset GPIO38"); close(fd); return -1;
        }
        close(fd);
        usleep(10000);
        struct gpio_v2_line_values value = {.bits = 1, .mask = 1};
        if (ioctl(request.fd, GPIO_V2_LINE_SET_VALUES_IOCTL, &value)) {
            perror("release touch reset"); close(request.fd); return -1;
        }
        usleep(440000); /* Huawei GT73X_QCOM_AFTER_RESET_DELAY */
        return request.fd;
    }
    fprintf(stderr, "expected SM8250 GPIO controller not found\n");
    return -1;
}

int main(int argc, char **argv)
{
    unsigned char reg[] = {0x82, 0x40}, data[8] = {0};
    struct i2c_msg messages[] = {
        {.addr = 0x5d, .len = sizeof(reg), .buf = reg},
        {.addr = 0x5d, .flags = I2C_M_RD, .len = sizeof(data), .buf = data},
    };
    struct i2c_rdwr_ioctl_data transfer = {.msgs = messages, .nmsgs = 2};
    if (argc < 2 || argc > 3 || (argc == 3 && strcmp(argv[2], "--reset"))) {
        fprintf(stderr, "usage: gt7382-read-id /dev/i2c-N [--reset]\n"); return 2;
    }
    int resetfd = -1;
    int fd = open(argv[1], O_RDWR | O_CLOEXEC);
    if (fd < 0) { perror("open I2C"); return 1; }
    if (argc == 3 && (resetfd = reset_touch()) < 0) { close(fd); return 1; }
    int ret = ioctl(fd, I2C_RDWR, &transfer);
    if (ret != 2) perror("GT7382 ID read");
    close(fd);
    if (resetfd >= 0) close(resetfd);
    if (ret != 2) return 1;
    printf("0x5d register 0x8240:");
    for (unsigned int i = 0; i < sizeof(data); i++) printf(" %02x", data[i]);
    printf("\nPID ASCII: %.4s\n", data);
    return 0;
}
