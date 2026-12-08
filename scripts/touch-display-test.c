/* SPDX-License-Identifier: GPL-2.0-only
 * Reversible framebuffer/evdev diagnostic. Saves/restores framebuffer + VT
 * mode. Writes only visible pixels and RAM logs, never block devices. */
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <linux/fb.h>
#include <linux/input.h>
#include <linux/kd.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
static volatile sig_atomic_t stop;
static unsigned char *pixels;
static struct fb_var_screeninfo v;
static struct fb_fix_screeninfo f;
static void end_test(int sig) { (void)sig; stop = 1; }
static uint32_t color(unsigned int r, unsigned int g, unsigned int b)
{
    return (r << v.red.offset) | (g << v.green.offset) | (b << v.blue.offset);
}
static void box(int x, int y, int half, uint32_t c)
{
    for (int row = y - half; row <= y + half; row++) {
        if (row < 0 || row >= (int)v.yres) continue;
        for (int col = x - half; col <= x + half; col++) {
            if (col < 0 || col >= (int)v.xres) continue;
            *(uint32_t *)(pixels + (row + v.yoffset) * f.line_length +
                           (col + v.xoffset) * 4) = c;
        }
    }
}
int main(int argc, char **argv)
{
    struct { int id, x, y; } slots[10];
    struct input_event ev;
    char name[128] = {0};
    int slot = 0, oldmode = KD_TEXT, frames = 0;
    if (argc != 3) { fprintf(stderr, "usage: touch-display-test /dev/input/eventN seconds\n"); return 2; }
    int seconds = atoi(argv[2]);
    if (seconds < 1 || seconds > 1800) return 2;
    int input = open(argv[1], O_RDONLY | O_NONBLOCK);
    int fb = open("/dev/fb0", O_RDWR);
    int tty = open("/dev/tty1", O_RDWR);
    if (input < 0 || fb < 0 || tty < 0) { perror("open"); return 1; }
    if (ioctl(input, EVIOCGNAME(sizeof(name)), name) < 0 ||
        strcmp(name, "MRR-W29 GT7382 diagnostic touch")) {
        fprintf(stderr, "Unexpected input device\n"); return 1;
    }
    if (ioctl(fb, FBIOGET_VSCREENINFO, &v) || ioctl(fb, FBIOGET_FSCREENINFO, &f)) {
        perror("framebuffer info"); return 1;
    }
    if (v.xres != 1600 || v.yres != 2560 || v.bits_per_pixel != 32 ||
        v.red.length != 8 || v.green.length != 8 || v.blue.length != 8 ||
        v.red.offset > 24 || v.green.offset > 24 || v.blue.offset > 24 ||
        v.xoffset || v.yoffset || f.line_length < 1600 * 4 ||
        (uint64_t)f.line_length * v.yres > f.smem_len || f.smem_len > 64 * 1024 * 1024) {
        fprintf(stderr, "Unexpected framebuffer geometry\n"); return 1;
    }
    pixels = mmap(NULL, f.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, fb, 0);
    void *backup = malloc(f.smem_len);
    if (pixels == MAP_FAILED || !backup) { perror("framebuffer mapping"); return 1; }
    if (ioctl(tty, KDGETMODE, &oldmode) || ioctl(tty, KDSETMODE, KD_GRAPHICS)) {
        perror("VT graphics mode"); return 1;
    }
    memcpy(backup, pixels, f.smem_len);
    signal(SIGTERM, end_test); signal(SIGINT, end_test); signal(SIGHUP, end_test);
    for (unsigned int y = 0; y < v.yres; y++)
        for (unsigned int x = 0; x < v.xres; x++)
            *(uint32_t *)(pixels + y * f.line_length + 4 * x) = color(12, 20, 35);
    box(120, 120, 70, color(240, 70, 70));
    box(1479, 120, 70, color(70, 240, 70));
    box(120, 2439, 70, color(70, 130, 240));
    box(1479, 2439, 70, color(240, 220, 70));
    box(800, 1280, 70, color(230, 230, 230));
    for (int i = 0; i < 10; i++) { slots[i].id = -1; slots[i].x = slots[i].y = 0; }
    setvbuf(stdout, NULL, _IOLBF, 0);
    printf("READY %s %ux%u stride=%u RGB offsets=%u,%u,%u duration=%d\n",
           name, v.xres, v.yres, f.line_length, v.red.offset, v.green.offset, v.blue.offset, seconds);
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    time_t deadline = now.tv_sec + seconds;
    while (!stop) {
        clock_gettime(CLOCK_MONOTONIC, &now);
        if (now.tv_sec >= deadline) break;
        struct pollfd p = {.fd = input, .events = POLLIN};
        int ret = poll(&p, 1, 200);
        if (ret < 0 && errno != EINTR) { perror("poll"); break; }
        if (ret <= 0) continue;
        ssize_t got = read(input, &ev, sizeof(ev));
        if (got != sizeof(ev)) { if (got < 0 && errno == EAGAIN) continue; break; }
        if (ev.type == EV_SYN && ev.code == SYN_DROPPED) {
            fprintf(stderr, "Input overflow: end test to avoid stale slot state\n"); break;
        }
        if (ev.type == EV_ABS) {
            if (ev.code == ABS_MT_SLOT) slot = ev.value;
            if (slot < 0 || slot >= 10) { fprintf(stderr, "Bad slot\n"); break; }
            if (ev.code == ABS_MT_TRACKING_ID) slots[slot].id = ev.value;
            if (ev.code == ABS_MT_POSITION_X) slots[slot].x = ev.value;
            if (ev.code == ABS_MT_POSITION_Y) slots[slot].y = ev.value;
        }
        if (ev.type == EV_SYN && ev.code == SYN_REPORT) {
            int count = 0;
            printf("frame %d", ++frames);
            for (int i = 0; i < 10; i++) if (slots[i].id >= 0) {
                count++;
                printf(" slot=%d id=%d x=%d y=%d", i, slots[i].id, slots[i].x, slots[i].y);
                box(slots[i].x, slots[i].y, 9, color(50, 230, 220));
            }
            printf(" contacts=%d\n", count);
        }
    }
    memcpy(pixels, backup, f.smem_len);
    if (ioctl(tty, KDSETMODE, oldmode)) perror("restore VT");
    munmap(pixels, f.smem_len); free(backup);
    close(tty); close(fb); close(input);
    printf("DONE frames=%d; restored framebuffer and VT\n", frames);
    return 0;
}
