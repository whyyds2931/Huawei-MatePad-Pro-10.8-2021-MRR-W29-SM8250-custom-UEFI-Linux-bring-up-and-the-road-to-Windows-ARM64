/* SPDX-License-Identifier: GPL-2.0-only
 * MRR-W29 dual RT8555 diagnostic. Default --check is read-only. --dim changes
 * ONLY 0x04/0x05 to half the saved level, then restores exact saved bytes.
 * --dim-series uses a single contiguous write and a 20 second interval.
 * Requires both documented buses, matching vendor control configuration and
 * equal nonzero brightness. Never toggles enables, bias, current or NVM.
 */
#define _XOPEN_SOURCE 700
#include <fcntl.h>
#include <limits.h>
#include <linux/i2c.h>
#include <linux/i2c-dev.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>
static volatile sig_atomic_t stopped;
static int series;
static void stop(int sig) { (void)sig; stopped = 1; }
static int read_reg(int fd, unsigned char reg, unsigned char *value)
{
    struct i2c_msg m[] = {{.addr=0x31,.len=1,.buf=&reg},
        {.addr=0x31,.flags=I2C_M_RD,.len=1,.buf=value}};
    struct i2c_rdwr_ioctl_data r = {.msgs=m,.nmsgs=2};
    return ioctl(fd,I2C_RDWR,&r) == 2 ? 0 : -1;
}
static int write_reg(int fd, unsigned char reg, unsigned char value)
{
    unsigned char bytes[] = {reg,value};
    struct i2c_msg m = {.addr=0x31,.len=2,.buf=bytes};
    struct i2c_rdwr_ioctl_data r = {.msgs=&m,.nmsgs=1};
    return ioctl(fd,I2C_RDWR,&r) == 1 ? 0 : -1;
}
static int set_level(int fd, unsigned char low, unsigned char high)
{
    /* DS8555-01 p15: 10-bit mode requires 04h/05h series write.
     * p7 documents auto-increment for a single multi-byte I2C transfer. */
    if (series) {
        unsigned char bytes[] = {4,low,high};
        struct i2c_msg m = {.addr=0x31,.len=sizeof(bytes),.buf=bytes};
        struct i2c_rdwr_ioctl_data r = {.msgs=&m,.nmsgs=1};
        return ioctl(fd,I2C_RDWR,&r) == 1 ? 0 : -1;
    }
    /* Vendor writes low before high. Always attempt both even if one fails. */
    int ret = write_reg(fd,4,low);
    if (write_reg(fd,5,high)) ret = -1;
    return ret;
}
int main(int argc,char **argv)
{
    series = argc == 2 && !strcmp(argv[1],"--dim-series");
    int dim = series || (argc == 2 && !strcmp(argv[1],"--dim"));
    if (argc != 2 || (!dim && strcmp(argv[1],"--check"))) return 2;
    const int bus[] = {11,2};
    const char *controller[] = {"/a8c000.i2c/","/988000.i2c/"};
    int fd[2] = {-1,-1}, result = 1;
    unsigned char saved[2][6] = {{0}};
    unsigned int level[2];
    setvbuf(stdout,NULL,_IOLBF,0);
    for (int i=0;i<2;i++) {
        char path[128], resolved[PATH_MAX];
        snprintf(path,sizeof(path),"/sys/bus/i2c/devices/i2c-%d",bus[i]);
        if (!realpath(path,resolved) || !strstr(resolved,controller[i])) goto out;
        snprintf(path,sizeof(path),"/sys/bus/i2c/devices/%d-0031",bus[i]);
        if (!access(path,F_OK)) { fprintf(stderr,"I2C client already claimed\n"); goto out; }
        snprintf(path,sizeof(path),"/dev/i2c-%d",bus[i]);
        fd[i] = open(path,O_RDWR|O_CLOEXEC);
        if (fd[i]<0) { perror(path); goto out; }
        for (int reg=0;reg<6;reg++)
            if (read_reg(fd[i],reg,&saved[i][reg])) { perror("read"); goto out; }
        level[i] = ((saved[i][5]&3)<<8)|saved[i][4];
        printf("bus=%d control=%02x protection=%02x current=%02x voltage=%02x low=%02x high=%02x level=%u\n",
            bus[i],saved[i][0],saved[i][1],saved[i][2],saved[i][3],saved[i][4],saved[i][5],level[i]);
        for (int reg=8;reg<=10;reg++) {
            unsigned char value;
            if (read_reg(fd[i],reg,&value)) goto out;
            printf("bus=%d reg=%02x value=%02x (read only)\n",bus[i],reg,value);
        }
        /* Exact MRR/W29_VA vendor init tuple; fail rather than guess. */
        if (saved[i][0]!=0xc3 || saved[i][1]!=0xc7 || saved[i][2]!=0x92 || saved[i][3]!=0 ||
            level[i]<8 || level[i]>910) {
            fprintf(stderr,"Unexpected RT8555 state; no writes\n"); goto out;
        }
    }
    if (level[0]!=level[1]) { fprintf(stderr,"Unequal backlights; no writes\n"); goto out; }
    if (!dim) { puts("CHECK passed; no writes"); result=0; goto out; }
    unsigned int target=level[0]/2;
    /* Match vendor workaround for RT8555 brightness flicker cases. */
    if (target && !(target&15)) target++;
    if ((target&255)==255) target--;
    if (!target || target>=level[0]) goto out;
    signal(SIGINT,stop); signal(SIGTERM,stop); signal(SIGHUP,stop);
    printf("DIM original=%u target=%u duration=%ds transfer=%s\n",level[0],target,
        series?20:8,series?"single-contiguous":"separate-bytes");
    for (int i=0;i<2;i++) {
        if (set_level(fd[i],target&255,(saved[i][5]&0xfc)|(target>>8))) goto restore;
        unsigned char lo,hi;
        if (read_reg(fd[i],4,&lo)||read_reg(fd[i],5,&hi)||(((hi&3)<<8)|lo)!=target)
            goto restore;
    }
    for (int tick=0;tick<(series?200:80) && !stopped;tick++) {
        struct timespec delay = {.tv_sec=0,.tv_nsec=100000000};
        nanosleep(&delay,NULL);
    }
    result=0;
restore:
    for (int i=0;i<2;i++) {
        if (set_level(fd[i],saved[i][4],saved[i][5])) result=1;
        for (int reg=0;reg<6;reg++) {
            unsigned char actual=0;
            if (read_reg(fd[i],reg,&actual)||actual!=saved[i][reg]) result=1;
        }
    }
    printf("RESTORE %s both original levels and control registers\n",result?"FAILED":"verified");
out:
    for (int i=0;i<2;i++) if (fd[i]>=0) close(fd[i]);
    return result;
}
