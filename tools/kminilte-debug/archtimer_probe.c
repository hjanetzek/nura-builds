// archtimer_probe: CNTFRQ and the physical/virtual counter twice, 10 ms apart, and CNTKCTL, on
// each CPU: is the ARM architected timer usable on this Exynos (is the counter running)?
#include <linux/module.h>
#include <linux/delay.h>
#include <linux/smp.h>

static void probe(void *unused)
{
	u32 frq, kctl;
	u64 p0, p1, v0, v1;

	asm volatile("mrc p15, 0, %0, c14, c0, 0" : "=r"(frq));
	asm volatile("mrc p15, 0, %0, c14, c1, 0" : "=r"(kctl));
	asm volatile("isb; mrrc p15, 0, %Q0, %R0, c14" : "=r"(p0));
	asm volatile("isb; mrrc p15, 1, %Q0, %R0, c14" : "=r"(v0));
	mdelay(10);
	asm volatile("isb; mrrc p15, 0, %Q0, %R0, c14" : "=r"(p1));
	asm volatile("isb; mrrc p15, 1, %Q0, %R0, c14" : "=r"(v1));
	pr_info("archtimer_probe cpu%d: CNTFRQ %u, CNTKCTL 0x%x, CNTPCT %llu -> %llu (+%llu in 10 ms), CNTVCT %llu (+%llu), PCT-VCT %lld\n",
		smp_processor_id(), frq, kctl, p0, p1, p1 - p0, v0, v1 - v0, (long long)(p0 - v0));
}

static int __init archtimer_probe_init(void)
{
	on_each_cpu(probe, NULL, 1);
	return -EAGAIN;	/* nothing to keep loaded */
}
module_init(archtimer_probe_init);
MODULE_LICENSE("GPL");
