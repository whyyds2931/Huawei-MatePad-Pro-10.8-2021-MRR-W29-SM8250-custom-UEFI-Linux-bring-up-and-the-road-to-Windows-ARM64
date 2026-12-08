/* SPDX-License-Identifier: GPL-2.0-only
 * Read ONLY the documented brightness registers of MRR/W29_VA backlight
 * alternatives. No address scan, GPIO, bias, enable, brightness or NVM write.
 * ACK + brightness values identify a candidate, not a definitive silicon ID.
 */
#define _XOPEN_SOURCE 700
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/i2c.h>
#include <linux/i2c-dev.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
struct chip { const char *name; unsigned char address, lsb, msb, mask; };
static const struct chip chips[] = {
    {"LP8556", 0x2c, 0x10, 0x11, 0x0f},
    {"SYH62758", 0x2e, 0x10, 0x11, 0x0f},
    {"MP3314", 0x28, 0x01, 0x00, 0xff},
    {"RT8555", 0x31, 0x04, 0x05, 0x03},
    {"RT4539", 0x3c, 0x05, 0x04, 0x0f},
};
static int read_reg(int fd, unsigned char addr, unsigned char reg, unsigned char *value)
{
    struct i2c_msg messages[] = {
        {.addr = addr, .len = 1, .buf = &reg},
        {.addr = addr, .flags = I2C_M_RD, .len = 1, .buf = value},
    };
    struct i2c_rdwr_ioctl_data request = {.msgs = messages, .nmsgs = 2};
    return ioctl(fd, I2C_RDWR, &request) == 2 ? 0 : -1;
}
int main(void)
{
    const int buses[] = {11, 2};
    const char *controllers[] = {"/a8c000.i2c/", "/988000.i2c/"};
    unsigned int matches = 0;
    for (unsigned int b = 0; b < 2; b++) {
        char path[128], resolved[PATH_MAX];
        snprintf(path, sizeof(path), "/sys/bus/i2c/devices/i2c-%d", buses[b]);
        if (!realpath(path, resolved) || !strstr(resolved, controllers[b])) {
            fprintf(stderr, "Bus %d physical controller mismatch\n", buses[b]); return 1;
        }
        snprintf(path, sizeof(path), "/dev/i2c-%d", buses[b]);
        int fd = open(path, O_RDWR | O_CLOEXEC);
        if (fd < 0) { perror(path); return 1; }
        for (unsigned int c = 0; c < sizeof(chips) / sizeof(chips[0]); c++) {
            const struct chip *chip = chips + c;
            unsigned char low = 0, high = 0;
            if (read_reg(fd, chip->address, chip->lsb, &low) ||
                read_reg(fd, chip->address, chip->msb, &high)) {
                printf("bus=%d address=0x%02x candidate=%s read_failed errno=%d\n",
                       buses[b], chip->address, chip->name, errno);
                continue;
            }
            matches++;
            printf("bus=%d address=0x%02x candidate=%s reg[0x%02x]=0x%02x reg[0x%02x]=0x%02x level=%u\n",
                   buses[b], chip->address, chip->name, chip->lsb, low, chip->msb, high,
                   ((high & chip->mask) << 8) | low);
        }
        close(fd);
    }
    printf("Responding candidates=%u (no configuration writes)\n", matches);
    return matches ? 0 : 1;
}
