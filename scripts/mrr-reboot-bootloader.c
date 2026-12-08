/* Minimal static aarch64 helper for reboot(RESTART2, "bootloader"). */
#define SYS_reboot 142

static long sc4(long n, long a, long b, long c, long d)
{
	register long x0 __asm__("x0") = a;
	register long x1 __asm__("x1") = b;
	register long x2 __asm__("x2") = c;
	register long x3 __asm__("x3") = d;
	register long x8 __asm__("x8") = n;
	__asm__ volatile("svc #0"
			 : "+r"(x0)
			 : "r"(x1), "r"(x2), "r"(x3), "r"(x8)
			 : "memory");
	return x0;
}

void _start(void)
{
	sc4(SYS_reboot, 0xfee1deadL, 672274793L, 0xa1b2c3d4L,
	    (long)"bootloader");
	for (;;)
		;
}
