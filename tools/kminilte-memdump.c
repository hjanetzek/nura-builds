/* Samsung Galaxy S5 mini (docs/samsung-kminilte.md): register dumps on the phone (TWRP or Nura on the
 * downstream kernel with CONFIG_DEVMEM). Build on any machine with clang and lld:
 *   clang --target=armv7a-linux-gnueabihf -march=armv7-a -marm -Os -static -nostdlib -ffreestanding \
 *         -fno-stack-protector -fuse-ld=lld -o memdump tools/kminilte-memdump.c
 * Careful: some blocks hang the bus instead of failing (a page in 0x10040000-0x1004ffff other than
 * 0x10044000, the CPU clocks, froze the phone; 0x10040000 itself gives a bus error); read only known
 * register pages.
 *
 * memdump ADDR LEN: LEN bytes of physical memory from ADDR (hex, page aligned) to stdout (memdump w
 * ADDR VALUE: one 32-bit write), through
 * mmap of /dev/mem (read() refuses I/O memory on ARM), 32-bit reads. Static, no libc: ARM EABI syscalls. */
static long sc(long n, long a, long b, long c, long d, long e, long f)
{
	register long r0 __asm__("r0") = a, r1 __asm__("r1") = b, r2 __asm__("r2") = c;
	register long r3 __asm__("r3") = d, r4 __asm__("r4") = e, r5 __asm__("r5") = f, r7 __asm__("r7") = n;
	__asm__ volatile("svc #0" : "+r"(r0) : "r"(r1), "r"(r2), "r"(r3), "r"(r4), "r"(r5), "r"(r7) : "memory");
	return r0;
}
#define SYS_exit 1
#define SYS_write 4
#define SYS_open 5
#define SYS_mmap2 192
static void out(int fd, const void *p, unsigned long n) { sc(SYS_write, fd, (long)p, n, 0, 0, 0); }
static unsigned long hex(const char *s)
{
	unsigned long v = 0;
	if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) s += 2;
	for (; *s; s++) v = v * 16 + (*s <= '9' ? *s - '0' : (*s | 0x20) - 'a' + 10);
	return v;
}
static unsigned int buf[1024];
static int run(int argc, char **argv)
{
	if (argc == 4 && argv[1][0] == 'w' && argv[1][1] == 0) {
		/* memdump w ADDR VALUE: one 32-bit write (page offset kept) */
		unsigned long addr = hex(argv[2]), val = hex(argv[3]);
		long fd = sc(SYS_open, (long)"/dev/mem", 0x101002 /* O_RDWR|O_SYNC */, 0, 0, 0, 0);
		if (fd < 0) { out(2, "open /dev/mem failed\n", 21); return 1; }
		long m = sc(SYS_mmap2, 0, 4096, 3 /* PROT_READ|PROT_WRITE */, 1, fd, addr >> 12);
		if ((unsigned long)m >= (unsigned long)-4095) { out(2, "mmap failed\n", 12); return 1; }
		*(volatile unsigned int *)(m + (addr & 0xfff)) = val;
		return 0;
	}
	if (argc != 3) { out(2, "usage: memdump ADDR LEN | memdump w ADDR VALUE\n", 47); return 2; }
	unsigned long addr = hex(argv[1]), len = hex(argv[2]);
	long fd = sc(SYS_open, (long)"/dev/mem", 0x101000 /* O_RDONLY|O_SYNC */, 0, 0, 0, 0);
	if (fd < 0) { out(2, "open /dev/mem failed\n", 21); return 1; }
	long m = sc(SYS_mmap2, 0, len, 1 /* PROT_READ */, 1 /* MAP_SHARED */, fd, addr >> 12);
	if ((unsigned long)m >= (unsigned long)-4095) { out(2, "mmap failed\n", 12); return 1; }
	volatile unsigned int *p = (volatile unsigned int *)m;
	for (unsigned long o = 0; o < len / 4; ) {
		unsigned long n = 0;
		for (; n < 1024 && o < len / 4; n++, o++) buf[n] = p[o];
		out(1, buf, n * 4);
	}
	return 0;
}
__attribute__((naked, noreturn)) void _start(void)
{
	__asm__ volatile("ldr r0, [sp]\n add r1, sp, #4\n bl cstart\n");
}
__attribute__((noreturn, used)) void cstart(int argc, char **argv)
{
	sc(SYS_exit, run(argc, argv), 0, 0, 0, 0, 0);
	for (;;) ;
}
