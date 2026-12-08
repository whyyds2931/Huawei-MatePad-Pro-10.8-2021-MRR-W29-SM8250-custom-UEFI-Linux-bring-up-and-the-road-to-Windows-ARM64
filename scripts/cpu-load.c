/* SPDX-License-Identifier: GPL-2.0-only
 * Short CPU-only workload with affinity and a hard duration bound.
 * No device, clock, voltage, memory mapping or filesystem writes. */
#define _GNU_SOURCE
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
static volatile sig_atomic_t stopped;
static void stop(int sig) { (void)sig; stopped = 1; }
int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    int cpu = atoi(argv[1]), seconds = atoi(argv[2]);
    if (cpu < 0 || cpu > 7 || seconds < 1 || seconds > 10) return 2;
    cpu_set_t mask;
    CPU_ZERO(&mask); CPU_SET(cpu, &mask);
    if (sched_setaffinity(0, sizeof(mask), &mask)) { perror("affinity"); return 1; }
    signal(SIGTERM, stop); signal(SIGINT, stop);
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now)) return 1;
    time_t end = now.tv_sec + seconds;
    uint64_t value = 1, iterations = 0;
    do {
        for (int i = 0; i < 4096; i++) {
            value ^= value << 13; value ^= value >> 7; value ^= value << 17;
        }
        iterations += 4096;
        if (clock_gettime(CLOCK_MONOTONIC, &now)) return 1;
    } while (!stopped && now.tv_sec < end);
    printf("cpu=%d iterations=%llu value=%llu stopped=%d\n", cpu,
           (unsigned long long)iterations, (unsigned long long)value, (int)stopped);
    return 0;
}
