/* Read the board boost ID with the USB output switch held OFF throughout.
 * GPIO numbering is local to the verified SM8250 TLMM chip, not sysfs IDs.
 * No output voltage register is written. Never run concurrently with an OTG driver.
 */
#include <errno.h>
#include <fcntl.h>
#include <linux/gpio.h>
#include <linux/i2c-dev.h>
#include <linux/i2c.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static int read_reg(int fd, unsigned char reg)
{
    unsigned char val = 0;
    struct i2c_msg msgs[2] = {
        {.addr=0x75, .len=1, .buf=&reg},
        {.addr=0x75, .flags=I2C_M_RD, .len=1, .buf=&val},
    };
    struct i2c_rdwr_ioctl_data xfer = {.msgs=msgs, .nmsgs=2};
    if (ioctl(fd, I2C_RDWR, &xfer) != 2) return -1;
    return val;
}

int main(void)
{
    int chip = -1, bus = -1, ret = 1, owned = 0;
    struct gpiochip_info ci = {0};
    struct gpio_v2_line_request req = {0};
    struct gpio_v2_line_values values = {.mask=3, .bits=0};
    chip = open("/dev/gpiochip3", O_RDONLY | O_CLOEXEC);
    bus = open("/dev/i2c-1", O_RDWR | O_CLOEXEC);
    if (chip < 0 || bus < 0 || ioctl(chip, GPIO_GET_CHIPINFO_IOCTL, &ci)) goto out;
    if (strcmp(ci.label, "f100000.pinctrl") || ci.lines != 181) {
        fprintf(stderr, "Unexpected GPIO controller; abort\n"); goto out;
    }
    req.offsets[0] = 100; req.offsets[1] = 162;
    req.num_lines = 2;
    req.config.flags = GPIO_V2_LINE_FLAG_OUTPUT;
    strcpy(req.consumer, "mrr-boost-id-only");
    for (int i = 0; i < 2; i++) {
        struct gpio_v2_line_info li = {.offset=req.offsets[i]};
        if (ioctl(chip, GPIO_V2_GET_LINEINFO_IOCTL, &li)) goto out;
        if (li.flags & GPIO_V2_LINE_FLAG_USED) {
            fprintf(stderr, "GPIO %u owned by %s; abort\n", li.offset, li.consumer);
            goto out;
        }
    }
    /* Both GPIOs requested atomically, with initial output values LOW. */
    if (ioctl(chip, GPIO_V2_GET_LINE_IOCTL, &req)) goto out;
    owned = 1;
    if (ioctl(req.fd, GPIO_V2_LINE_SET_VALUES_IOCTL, &values)) goto out;
    usleep(100000);
    values.bits = 2; /* boost on, USB output gate still off */
    if (ioctl(req.fd, GPIO_V2_LINE_SET_VALUES_IOCTL, &values)) goto out;
    usleep(100000);
    int id = read_reg(bus, 3);
    if (id < 0) goto out;
    printf("BOOST_ID=0x%02x\n", id);
    if (id != 4 && id != 0xa8 && id != 0xd0) goto out;
    for (int reg = 1; reg <= 5; reg++) {
        int v = read_reg(bus, reg);
        if (v < 0) goto out;
        printf("reg%02x=0x%02x\n", reg, v);
    }
    ret = 0;
out:
    if (ret) perror("probe");
    if (owned) {
        values.bits = 0;
        if (ioctl(req.fd, GPIO_V2_LINE_SET_VALUES_IOCTL, &values)) {
            perror("FAILED TO TURN BOOST OFF"); ret = 2;
        } else puts("BOOST_AND_USB_OUTPUT_OFF");
        close(req.fd);
    }
    if (bus >= 0) close(bus);
    if (chip >= 0) close(chip);
    return ret;
}
