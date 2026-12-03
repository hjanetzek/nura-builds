/* membench: memory bandwidth (read, write, copy; MB/s) and latency (random pointer chase; ns per
 * load) over block sizes from 16 KB to 64 MB, on one core. Static, no libc (ARM EABI syscalls, as
 * memdump), so it runs on any armv7 phone. Usage: membench [MAX_MB] (default 64). */
typedef unsigned int u32;
typedef unsigned long long u64;

static long sc(long n, long a, long b, long c, long d, long e, long f)
{
	register long r0 __asm__("r0") = a, r1 __asm__("r1") = b, r2 __asm__("r2") = c;
	register long r3 __asm__("r3") = d, r4 __asm__("r4") = e, r5 __asm__("r5") = f, r7 __asm__("r7") = n;
	__asm__ volatile("svc #0" : "+r"(r0) : "r"(r1), "r"(r2), "r"(r3), "r"(r4), "r"(r5), "r"(r7) : "memory");
	return r0;
}
#define SYS_exit 1
#define SYS_write 4
#define SYS_mmap2 192
#define SYS_clock_gettime 263

/* 64-bit division without libgcc (shift and subtract) */
static u64 udiv(u64 n, u64 d)
{
	u64 q = 0, r = 0;
	for (int i = 63; i >= 0; i--) {
		r = (r << 1) | ((n >> i) & 1);
		if (r >= d) { r -= d; q |= 1ull << i; }
	}
	return q;
}
static u64 umod(u64 n, u64 d) { return n - udiv(n, d) * d; }

static void out(const char *s) { long n = 0; while (s[n]) n++; sc(SYS_write, 1, (long)s, n, 0, 0, 0); }
static void outu(u64 v)
{
	char b[24]; int i = 23; b[i] = 0;
	do { b[--i] = '0' + (char)umod(v, 10); v = udiv(v, 10); } while (v);
	out(b + i);
}
static void outpad(u64 v, int w)
{
	u64 t = v; int n = 1;
	while (t >= 10) { t = udiv(t, 10); n++; }
	while (n++ < w) out(" ");
	outu(v);
}
static u64 now_ns(void)
{
	struct { long s, ns; } ts;
	sc(SYS_clock_gettime, 1 /* CLOCK_MONOTONIC */, (long)&ts, 0, 0, 0, 0);
	return (u64)ts.s * 1000000000ull + ts.ns;
}

static volatile u32 sink;

/* 8 words per step, as ldm/stm would: keeps the loop overhead small */
static void rd(const u32 *p, u32 n)
{
	u32 a = 0, b = 0, c = 0, d = 0;
	for (u32 i = 0; i < n; i += 8) {
		a += p[i] + p[i + 4]; b += p[i + 1] + p[i + 5];
		c += p[i + 2] + p[i + 6]; d += p[i + 3] + p[i + 7];
	}
	sink = a + b + c + d;
}
static void wr(u32 *p, u32 n)
{
	for (u32 i = 0; i < n; i += 8) {
		p[i] = i; p[i + 1] = i; p[i + 2] = i; p[i + 3] = i;
		p[i + 4] = i; p[i + 5] = i; p[i + 6] = i; p[i + 7] = i;
	}
}
static void cp(u32 *d, const u32 *s, u32 n)
{
	for (u32 i = 0; i < n; i += 8) {
		d[i] = s[i]; d[i + 1] = s[i + 1]; d[i + 2] = s[i + 2]; d[i + 3] = s[i + 3];
		d[i + 4] = s[i + 4]; d[i + 5] = s[i + 5]; d[i + 6] = s[i + 6]; d[i + 7] = s[i + 7];
	}
}

static u32 rnd = 12345;
static u32 xr(void) { rnd ^= rnd << 13; rnd ^= rnd >> 17; rnd ^= rnd << 5; return rnd; }

static u32 *map(u32 bytes)
{
	long m = sc(SYS_mmap2, 0, bytes, 3, 0x22 /* MAP_PRIVATE|MAP_ANONYMOUS */, -1, 0);
	if ((unsigned long)m >= (unsigned long)-4095) { out("mmap failed\n"); sc(SYS_exit, 1, 0, 0, 0, 0, 0); }
	return (u32 *)m;
}

static int run(int argc, char **argv)
{
	u32 maxmb = 64;
	if (argc > 1) { maxmb = 0; for (char *c = argv[1]; *c; c++) maxmb = maxmb * 10 + (*c - '0'); }
	u32 maxb = maxmb << 20;
	u32 *a = map(maxb), *b = map(maxb);
	wr(a, maxb / 4); wr(b, maxb / 4);	/* faulted in */

	out("    size   read MB/s  write MB/s   copy MB/s   latency ns\n");
	for (u32 sz = 16 << 10; sz <= maxb; sz <<= 1) {
		u32 n = sz / 4;
		/* enough repetitions for ~256 MB of traffic per test (at least 2) */
		u32 reps = (256u << 20) / sz; if (reps < 2) reps = 2;
		u64 t, best;

		best = ~0ull;
		for (int k = 0; k < 3; k++) { t = now_ns(); for (u32 r = 0; r < reps; r++) rd(a, n); t = now_ns() - t; if (t < best) best = t; }
		u64 r_mbs = udiv((u64)sz * reps * 1000, best);
		best = ~0ull;
		for (int k = 0; k < 3; k++) { t = now_ns(); for (u32 r = 0; r < reps; r++) wr(a, n); t = now_ns() - t; if (t < best) best = t; }
		u64 w_mbs = udiv((u64)sz * reps * 1000, best);
		best = ~0ull;
		for (int k = 0; k < 3; k++) { t = now_ns(); for (u32 r = 0; r < reps / 2 + 1; r++) cp(b, a, n); t = now_ns() - t; if (t < best) best = t; }
		u64 c_mbs = udiv((u64)sz * (reps / 2 + 1) * 1000, best);	/* bytes copied (read + write = 2x traffic) */

		/* latency: a random cycle through the block, one pointer per 64-byte line */
		u32 lines = sz / 64, *perm = b;	/* b as scratch for the permutation */
		for (u32 i = 0; i < lines; i++) perm[i] = i;
		for (u32 i = lines - 1; i > 0; i--) { u32 j = xr() % (i + 1), x = perm[i]; perm[i] = perm[j]; perm[j] = x; }
		for (u32 i = 0; i < lines; i++) a[perm[i] * 16] = (u32)&a[perm[(i + 1) % lines] * 16];
		u32 steps = 4u << 20;
		volatile u32 *p = (volatile u32 *)&a[perm[0] * 16];
		t = now_ns();
		for (u32 i = 0; i < steps; i++) p = (volatile u32 *)*p;
		t = now_ns() - t;
		sink = (u32)p;
		u64 lat10 = udiv(t * 10, steps);	/* tenths of a ns */
		wr(a, n);

		if (sz < (1 << 20)) { outpad(sz >> 10, 5); out(" KB"); } else { outpad(sz >> 20, 5); out(" MB"); }
		outpad(r_mbs, 12); outpad(w_mbs, 12); outpad(c_mbs, 12);
		outpad(udiv(lat10, 10), 10); out("."); outu(umod(lat10, 10)); out("\n");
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
