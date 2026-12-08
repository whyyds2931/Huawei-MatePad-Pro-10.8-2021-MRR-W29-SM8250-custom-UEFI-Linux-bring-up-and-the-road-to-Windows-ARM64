savedcmd_mrr_rt8555.o := aarch64-linux-gnu-gcc -Wp,-MMD,./.mrr_rt8555.o.d -nostdinc -I/mnt/h/matepad-linux/linux/arch/arm64/include -I/mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated -I/mnt/h/matepad-linux/linux/include -I/mnt/h/matepad-linux/out/kernel-v90-primary/include -I/mnt/h/matepad-linux/linux/arch/arm64/include/uapi -I/mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi -I/mnt/h/matepad-linux/linux/include/uapi -I/mnt/h/matepad-linux/out/kernel-v90-primary/include/generated/uapi -include /mnt/h/matepad-linux/linux/include/linux/compiler-version.h -include /mnt/h/matepad-linux/linux/include/linux/kconfig.h -include /mnt/h/matepad-linux/linux/include/linux/compiler_types.h -D__KERNEL__ -mlittle-endian -DKASAN_SHADOW_SCALE_SHIFT= -Wundef -DKBUILD_EXTRA_WARN1 -fshort-wchar -funsigned-char -fno-common -fno-PIE -fno-strict-aliasing -std=gnu11 -fms-extensions -mgeneral-regs-only -DCONFIG_CC_HAS_K_CONSTRAINT=1 -Wno-psabi -mabi=lp64 -fno-asynchronous-unwind-tables -fno-unwind-tables -mbranch-protection=pac-ret -Wa,-march=armv8.5-a -DARM64_ASM_ARCH='"armv8.5-a"' -DKASAN_SHADOW_SCALE_SHIFT= -fno-delete-null-pointer-checks -O2 -fno-allow-store-data-races -fstack-protector-strong -fno-omit-frame-pointer -fno-optimize-sibling-calls -fno-stack-clash-protection -falign-functions=4 -fno-strict-overflow -fno-stack-check -fconserve-stack -fno-builtin-wcslen -Wall -Wextra -Wundef -Werror=implicit-function-declaration -Werror=implicit-int -Werror=return-type -Werror=strict-prototypes -Wno-format-security -Wno-trigraphs -Wno-frame-address -Wno-address-of-packed-member -Wmissing-declarations -Wmissing-prototypes -Wframe-larger-than=2048 -Wno-main -Wno-type-limits -Wvla-larger-than=1 -Wno-pointer-sign -Wcast-function-type -Wno-array-bounds -Wno-stringop-overflow -Wno-alloc-size-larger-than -Wimplicit-fallthrough=5 -Werror=date-time -Werror=incompatible-pointer-types -Werror=designated-init -Wenum-conversion -Wunused -Wmissing-format-attribute -Wmissing-include-dirs -Wunused-const-variable -Wno-missing-field-initializers -Wno-shift-negative-value -Wno-maybe-uninitialized -Wno-sign-compare -Wno-unused-parameter -g -fno-var-tracking -femit-struct-debug-baseonly -mstack-protector-guard=sysreg -mstack-protector-guard-reg=sp_el0 -mstack-protector-guard-offset=1272  -DMODULE  -DKBUILD_BASENAME='"mrr_rt8555"' -DKBUILD_MODNAME='"mrr_rt8555"' -D__KBUILD_MODNAME=mrr_rt8555 -c -o mrr_rt8555.o mrr_rt8555.c  

source_mrr_rt8555.o := mrr_rt8555.c

deps_mrr_rt8555.o := \
  /mnt/h/matepad-linux/linux/include/linux/compiler-version.h \
    $(wildcard include/config/CC_VERSION_TEXT) \
  /mnt/h/matepad-linux/linux/include/linux/kconfig.h \
    $(wildcard include/config/CPU_BIG_ENDIAN) \
    $(wildcard include/config/BOOGER) \
    $(wildcard include/config/FOO) \
  /mnt/h/matepad-linux/linux/include/linux/compiler_types.h \
    $(wildcard include/config/DEBUG_INFO_BTF) \
    $(wildcard include/config/PAHOLE_HAS_BTF_TAG) \
    $(wildcard include/config/FUNCTION_ALIGNMENT) \
    $(wildcard include/config/CC_HAS_SANE_FUNCTION_ALIGNMENT) \
    $(wildcard include/config/X86_64) \
    $(wildcard include/config/ARM64) \
    $(wildcard include/config/LD_DEAD_CODE_DATA_ELIMINATION) \
    $(wildcard include/config/LTO_CLANG) \
    $(wildcard include/config/HAVE_ARCH_COMPILER_H) \
    $(wildcard include/config/KCSAN) \
    $(wildcard include/config/CC_HAS_ASSUME) \
    $(wildcard include/config/CC_HAS_COUNTED_BY) \
    $(wildcard include/config/FORTIFY_SOURCE) \
    $(wildcard include/config/UBSAN_BOUNDS) \
    $(wildcard include/config/CC_HAS_COUNTED_BY_PTR) \
    $(wildcard include/config/CC_HAS_MULTIDIMENSIONAL_NONSTRING) \
    $(wildcard include/config/CFI) \
    $(wildcard include/config/ARCH_USES_CFI_GENERIC_LLVM_PASS) \
    $(wildcard include/config/CC_HAS_BROKEN_COUNTED_BY_REF) \
    $(wildcard include/config/CC_HAS_ASM_INLINE) \
  /mnt/h/matepad-linux/linux/include/linux/compiler-context-analysis.h \
  /mnt/h/matepad-linux/linux/include/linux/compiler_attributes.h \
  /mnt/h/matepad-linux/linux/include/linux/compiler-gcc.h \
    $(wildcard include/config/ARCH_USE_BUILTIN_BSWAP) \
    $(wildcard include/config/SHADOW_CALL_STACK) \
    $(wildcard include/config/KCOV) \
    $(wildcard include/config/CC_HAS_TYPEOF_UNQUAL) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/compiler.h \
    $(wildcard include/config/ARM64_PTR_AUTH_KERNEL) \
    $(wildcard include/config/ARM64_PTR_AUTH) \
    $(wildcard include/config/BUILTIN_RETURN_ADDRESS_STRIPS_PAC) \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/percpu_types.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/percpu_types.h \
  /mnt/h/matepad-linux/linux/include/linux/backlight.h \
    $(wildcard include/config/BACKLIGHT_CLASS_DEVICE) \
    $(wildcard include/config/OF) \
  /mnt/h/matepad-linux/linux/include/linux/device.h \
    $(wildcard include/config/DEBUG_LOCK_ALLOC) \
    $(wildcard include/config/GENERIC_MSI_IRQ) \
    $(wildcard include/config/ENERGY_MODEL) \
    $(wildcard include/config/PINCTRL) \
    $(wildcard include/config/ARCH_HAS_DMA_OPS) \
    $(wildcard include/config/DMA_DECLARE_COHERENT) \
    $(wildcard include/config/DMA_CMA) \
    $(wildcard include/config/SWIOTLB) \
    $(wildcard include/config/SWIOTLB_DYNAMIC) \
    $(wildcard include/config/NUMA) \
    $(wildcard include/config/PM) \
    $(wildcard include/config/PM_SLEEP) \
    $(wildcard include/config/LOCKDEP) \
    $(wildcard include/config/DEVTMPFS) \
  /mnt/h/matepad-linux/linux/include/linux/dev_printk.h \
    $(wildcard include/config/PRINTK) \
    $(wildcard include/config/DYNAMIC_DEBUG) \
    $(wildcard include/config/DYNAMIC_DEBUG_CORE) \
  /mnt/h/matepad-linux/linux/include/linux/compiler.h \
    $(wildcard include/config/TRACE_BRANCH_PROFILING) \
    $(wildcard include/config/PROFILE_ALL_BRANCHES) \
    $(wildcard include/config/OBJTOOL) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/rwonce.h \
    $(wildcard include/config/LTO) \
  /mnt/h/matepad-linux/linux/include/asm-generic/rwonce.h \
  /mnt/h/matepad-linux/linux/include/linux/kasan-checks.h \
    $(wildcard include/config/KASAN_GENERIC) \
    $(wildcard include/config/KASAN_SW_TAGS) \
  /mnt/h/matepad-linux/linux/include/linux/types.h \
    $(wildcard include/config/HAVE_UID16) \
    $(wildcard include/config/UID16) \
    $(wildcard include/config/ARCH_DMA_ADDR_T_64BIT) \
    $(wildcard include/config/PHYS_ADDR_T_64BIT) \
    $(wildcard include/config/64BIT) \
    $(wildcard include/config/ARCH_32BIT_USTAT_F_TINODE) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/types.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/types.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/types.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/int-ll64.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/int-ll64.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/bitsperlong.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitsperlong.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/bitsperlong.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/posix_types.h \
  /mnt/h/matepad-linux/linux/include/linux/stddef.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/stddef.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/posix_types.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/posix_types.h \
  /mnt/h/matepad-linux/linux/include/linux/kcsan-checks.h \
    $(wildcard include/config/KCSAN_WEAK_MEMORY) \
    $(wildcard include/config/KCSAN_IGNORE_ATOMICS) \
  /mnt/h/matepad-linux/linux/include/linux/ratelimit.h \
  /mnt/h/matepad-linux/linux/include/linux/ratelimit_types.h \
  /mnt/h/matepad-linux/linux/include/linux/bits.h \
  /mnt/h/matepad-linux/linux/include/vdso/bits.h \
  /mnt/h/matepad-linux/linux/include/vdso/const.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/const.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/bits.h \
  /mnt/h/matepad-linux/linux/include/linux/build_bug.h \
  /mnt/h/matepad-linux/linux/include/linux/overflow.h \
  /mnt/h/matepad-linux/linux/include/linux/limits.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/limits.h \
  /mnt/h/matepad-linux/linux/include/vdso/limits.h \
  /mnt/h/matepad-linux/linux/include/linux/const.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/param.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/param.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/param.h \
    $(wildcard include/config/HZ) \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/param.h \
  /mnt/h/matepad-linux/linux/include/linux/spinlock_types_raw.h \
    $(wildcard include/config/SMP) \
    $(wildcard include/config/DEBUG_SPINLOCK) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/spinlock_types.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/qspinlock_types.h \
    $(wildcard include/config/NR_CPUS) \
  /mnt/h/matepad-linux/linux/include/asm-generic/qrwlock_types.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/byteorder.h \
  /mnt/h/matepad-linux/linux/include/linux/byteorder/little_endian.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/byteorder/little_endian.h \
  /mnt/h/matepad-linux/linux/include/linux/swab.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/swab.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/swab.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/swab.h \
  /mnt/h/matepad-linux/linux/include/linux/byteorder/generic.h \
  /mnt/h/matepad-linux/linux/include/linux/lockdep_types.h \
    $(wildcard include/config/PROVE_RAW_LOCK_NESTING) \
    $(wildcard include/config/LOCK_STAT) \
  /mnt/h/matepad-linux/linux/include/linux/sched.h \
    $(wildcard include/config/DEBUG_ATOMIC_SLEEP) \
    $(wildcard include/config/PREEMPT_RT) \
    $(wildcard include/config/VIRT_CPU_ACCOUNTING_NATIVE) \
    $(wildcard include/config/SCHED_INFO) \
    $(wildcard include/config/SCHEDSTATS) \
    $(wildcard include/config/SCHED_CORE) \
    $(wildcard include/config/FAIR_GROUP_SCHED) \
    $(wildcard include/config/RT_GROUP_SCHED) \
    $(wildcard include/config/RT_MUTEXES) \
    $(wildcard include/config/UCLAMP_TASK) \
    $(wildcard include/config/UCLAMP_BUCKETS_COUNT) \
    $(wildcard include/config/KMAP_LOCAL) \
    $(wildcard include/config/THREAD_INFO_IN_TASK) \
    $(wildcard include/config/MEM_ALLOC_PROFILING) \
    $(wildcard include/config/SCHED_CLASS_EXT) \
    $(wildcard include/config/CGROUP_SCHED) \
    $(wildcard include/config/CFS_BANDWIDTH) \
    $(wildcard include/config/PREEMPT_NOTIFIERS) \
    $(wildcard include/config/BLK_DEV_IO_TRACE) \
    $(wildcard include/config/PREEMPT_RCU) \
    $(wildcard include/config/TASKS_RCU) \
    $(wildcard include/config/TASKS_TRACE_RCU) \
    $(wildcard include/config/TRIVIAL_PREEMPT_RCU) \
    $(wildcard include/config/MEMCG_V1) \
    $(wildcard include/config/LRU_GEN) \
    $(wildcard include/config/COMPAT_BRK) \
    $(wildcard include/config/CGROUPS) \
    $(wildcard include/config/BLK_CGROUP) \
    $(wildcard include/config/PSI) \
    $(wildcard include/config/PAGE_OWNER) \
    $(wildcard include/config/EVENTFD) \
    $(wildcard include/config/ARCH_HAS_CPU_PASID) \
    $(wildcard include/config/X86_BUS_LOCK_DETECT) \
    $(wildcard include/config/TASK_DELAY_ACCT) \
    $(wildcard include/config/STACKPROTECTOR) \
    $(wildcard include/config/ARCH_HAS_SCALED_CPUTIME) \
    $(wildcard include/config/VIRT_CPU_ACCOUNTING_GEN) \
    $(wildcard include/config/NO_HZ_FULL) \
    $(wildcard include/config/POSIX_CPUTIMERS) \
    $(wildcard include/config/POSIX_CPU_TIMERS_TASK_WORK) \
    $(wildcard include/config/KEYS) \
    $(wildcard include/config/SYSVIPC) \
    $(wildcard include/config/DETECT_HUNG_TASK) \
    $(wildcard include/config/IO_URING) \
    $(wildcard include/config/AUDIT) \
    $(wildcard include/config/AUDITSYSCALL) \
    $(wildcard include/config/DETECT_HUNG_TASK_BLOCKER) \
    $(wildcard include/config/TRACE_IRQFLAGS) \
    $(wildcard include/config/UBSAN) \
    $(wildcard include/config/UBSAN_TRAP) \
    $(wildcard include/config/COMPACTION) \
    $(wildcard include/config/TASK_XACCT) \
    $(wildcard include/config/CPUSETS) \
    $(wildcard include/config/X86_CPU_RESCTRL) \
    $(wildcard include/config/PERF_EVENTS) \
    $(wildcard include/config/DEBUG_PREEMPT) \
    $(wildcard include/config/NUMA_BALANCING) \
    $(wildcard include/config/SCHED_CACHE) \
    $(wildcard include/config/ARCH_HAS_LAZY_MMU_MODE) \
    $(wildcard include/config/FAULT_INJECTION) \
    $(wildcard include/config/LATENCYTOP) \
    $(wildcard include/config/KMSAN) \
    $(wildcard include/config/KUNIT) \
    $(wildcard include/config/FUNCTION_GRAPH_TRACER) \
    $(wildcard include/config/TRACING) \
    $(wildcard include/config/MEMCG) \
    $(wildcard include/config/UPROBES) \
    $(wildcard include/config/BCACHE) \
    $(wildcard include/config/MMU) \
    $(wildcard include/config/VMAP_STACK) \
    $(wildcard include/config/LIVEPATCH) \
    $(wildcard include/config/SECURITY) \
    $(wildcard include/config/BPF_SYSCALL) \
    $(wildcard include/config/KSTACK_ERASE) \
    $(wildcard include/config/KSTACK_ERASE_METRICS) \
    $(wildcard include/config/X86_MCE) \
    $(wildcard include/config/KRETPROBES) \
    $(wildcard include/config/RETHOOK) \
    $(wildcard include/config/ARCH_HAS_PARANOID_L1D_FLUSH) \
    $(wildcard include/config/RV) \
    $(wildcard include/config/RV_PER_TASK_MONITORS) \
    $(wildcard include/config/USER_EVENTS) \
    $(wildcard include/config/UNWIND_USER) \
    $(wildcard include/config/SCHED_PROXY_EXEC) \
    $(wildcard include/config/PREEMPTION) \
    $(wildcard include/config/PREEMPT_DYNAMIC) \
    $(wildcard include/config/HAVE_PREEMPT_DYNAMIC_CALL) \
    $(wildcard include/config/HAVE_PREEMPT_DYNAMIC_KEY) \
    $(wildcard include/config/MEM_ALLOC_PROFILING_DEBUG) \
    $(wildcard include/config/SCHED_MM_CID) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/sched.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/current.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/processor.h \
    $(wildcard include/config/COMPAT) \
    $(wildcard include/config/ARM64_64K_PAGES) \
    $(wildcard include/config/KUSER_HELPERS) \
    $(wildcard include/config/ARM64_FORCE_52BIT) \
    $(wildcard include/config/HAVE_HW_BREAKPOINT) \
    $(wildcard include/config/ARM64_MTE) \
    $(wildcard include/config/ARM64_GCS) \
    $(wildcard include/config/ARM64_TAGGED_ADDR_ABI) \
  /mnt/h/matepad-linux/linux/include/linux/cache.h \
    $(wildcard include/config/ARCH_HAS_CACHE_LINE_SIZE) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/kernel.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/sysinfo.h \
  /mnt/h/matepad-linux/linux/include/vdso/cache.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/cache.h \
    $(wildcard include/config/KASAN_HW_TAGS) \
  /mnt/h/matepad-linux/linux/include/linux/bitops.h \
  /mnt/h/matepad-linux/linux/include/linux/typecheck.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/generic-non-atomic.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/barrier.h \
    $(wildcard include/config/ARM64_PSEUDO_NMI) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/alternative-macros.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/cpucaps.h \
    $(wildcard include/config/ARM64_EPAN) \
    $(wildcard include/config/ARM64_SVE) \
    $(wildcard include/config/ARM64_SME) \
    $(wildcard include/config/ARM64_CNP) \
    $(wildcard include/config/ARM64_BTI) \
    $(wildcard include/config/ARM64_TLB_RANGE) \
    $(wildcard include/config/ARM64_POE) \
    $(wildcard include/config/ARM64_HAFT) \
    $(wildcard include/config/UNMAP_KERNEL_AT_EL0) \
    $(wildcard include/config/ARM64_ERRATUM_843419) \
    $(wildcard include/config/ARM64_ERRATUM_1742098) \
    $(wildcard include/config/ARM64_ERRATUM_2645198) \
    $(wildcard include/config/ARM64_ERRATUM_2658417) \
    $(wildcard include/config/CAVIUM_ERRATUM_23154) \
    $(wildcard include/config/ARM64_WORKAROUND_DISABLE_CNP) \
    $(wildcard include/config/ARM64_WORKAROUND_REPEAT_TLBI) \
    $(wildcard include/config/ARM64_ERRATUM_3194386) \
    $(wildcard include/config/ARM64_ERRATUM_4193714) \
    $(wildcard include/config/HW_PERF_EVENTS) \
    $(wildcard include/config/ARM64_LSUI) \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/cpucap-defs.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/insn-def.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/brk-imm.h \
  /mnt/h/matepad-linux/linux/include/linux/stringify.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/barrier.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/bitops.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/builtin-__ffs.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/builtin-ffs.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/builtin-__fls.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/builtin-fls.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/ffz.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/fls64.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/sched.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/hweight.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/arch_hweight.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/const_hweight.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/atomic.h \
  /mnt/h/matepad-linux/linux/include/linux/atomic.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/atomic.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/cmpxchg.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/lse.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/atomic_ll_sc.h \
    $(wildcard include/config/CC_HAS_K_CONSTRAINT) \
  /mnt/h/matepad-linux/linux/include/linux/export.h \
    $(wildcard include/config/MODVERSIONS) \
    $(wildcard include/config/GENDWARFKSYMS) \
  /mnt/h/matepad-linux/linux/include/linux/linkage.h \
    $(wildcard include/config/ARCH_USE_SYM_ANNOTATIONS) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/linkage.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/alternative.h \
    $(wildcard include/config/MODULES) \
  /mnt/h/matepad-linux/linux/include/linux/init.h \
    $(wildcard include/config/MEMORY_HOTPLUG) \
    $(wildcard include/config/HAVE_ARCH_PREL32_RELOCATIONS) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/atomic_lse.h \
  /mnt/h/matepad-linux/linux/include/linux/atomic/atomic-arch-fallback.h \
    $(wildcard include/config/GENERIC_ATOMIC64) \
  /mnt/h/matepad-linux/linux/include/linux/atomic/atomic-long.h \
  /mnt/h/matepad-linux/linux/include/linux/atomic/atomic-instrumented.h \
  /mnt/h/matepad-linux/linux/include/linux/instrumented.h \
    $(wildcard include/config/DEBUG_ATOMIC) \
    $(wildcard include/config/DEBUG_ATOMIC_LARGEST_ALIGN) \
  /mnt/h/matepad-linux/linux/include/linux/bug.h \
    $(wildcard include/config/GENERIC_BUG) \
    $(wildcard include/config/BUG_ON_DATA_CORRUPTION) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/bug.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/asm-bug.h \
    $(wildcard include/config/DEBUG_BUGVERBOSE) \
  /mnt/h/matepad-linux/linux/include/asm-generic/bug.h \
    $(wildcard include/config/DEBUG_BUGVERBOSE_DETAILED) \
    $(wildcard include/config/BUG) \
    $(wildcard include/config/GENERIC_BUG_RELATIVE_POINTERS) \
  /mnt/h/matepad-linux/linux/include/linux/instrumentation.h \
    $(wildcard include/config/NOINSTR_VALIDATION) \
  /mnt/h/matepad-linux/linux/include/linux/once_lite.h \
  /mnt/h/matepad-linux/linux/include/linux/panic.h \
    $(wildcard include/config/PANIC_TIMEOUT) \
  /mnt/h/matepad-linux/linux/include/linux/stdarg.h \
  /mnt/h/matepad-linux/linux/include/linux/printk.h \
    $(wildcard include/config/MESSAGE_LOGLEVEL_DEFAULT) \
    $(wildcard include/config/CONSOLE_LOGLEVEL_DEFAULT) \
    $(wildcard include/config/CONSOLE_LOGLEVEL_QUIET) \
    $(wildcard include/config/EARLY_PRINTK) \
    $(wildcard include/config/PRINTK_INDEX) \
  /mnt/h/matepad-linux/linux/include/linux/kern_levels.h \
  /mnt/h/matepad-linux/linux/include/linux/kmsan-checks.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/instrumented-atomic.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/lock.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/instrumented-lock.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/non-atomic.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/non-instrumented-non-atomic.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/le.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/bitops/ext2-atomic-setbit.h \
  /mnt/h/matepad-linux/linux/include/linux/kasan-enabled.h \
    $(wildcard include/config/ARCH_DEFER_KASAN) \
    $(wildcard include/config/KASAN) \
  /mnt/h/matepad-linux/linux/include/linux/static_key.h \
  /mnt/h/matepad-linux/linux/include/linux/jump_label.h \
    $(wildcard include/config/JUMP_LABEL) \
    $(wildcard include/config/HAVE_ARCH_JUMP_LABEL_RELATIVE) \
  /mnt/h/matepad-linux/linux/include/linux/cleanup.h \
  /mnt/h/matepad-linux/linux/include/linux/err.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/errno.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/errno.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/errno-base.h \
  /mnt/h/matepad-linux/linux/include/linux/args.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/jump_label.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/insn.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/cputype.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/sysreg.h \
    $(wildcard include/config/BROKEN_GAS_INST) \
    $(wildcard include/config/ARM64_PA_BITS_52) \
    $(wildcard include/config/ARM64_4K_PAGES) \
    $(wildcard include/config/ARM64_16K_PAGES) \
    $(wildcard include/config/AMPERE_ERRATUM_AC04_CPU_23) \
  /mnt/h/matepad-linux/linux/include/linux/kasan-tags.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/gpr-num.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/sysreg-defs.h \
  /mnt/h/matepad-linux/linux/include/linux/bitfield.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/mte-def.h \
  /mnt/h/matepad-linux/linux/include/linux/string.h \
    $(wildcard include/config/BINARY_PRINTF) \
  /mnt/h/matepad-linux/linux/include/linux/array_size.h \
  /mnt/h/matepad-linux/linux/include/linux/errno.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/errno.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/string.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/string.h \
    $(wildcard include/config/ARCH_HAS_UACCESS_FLUSHCACHE) \
  /mnt/h/matepad-linux/linux/include/linux/thread_info.h \
    $(wildcard include/config/GENERIC_ENTRY) \
    $(wildcard include/config/ARCH_HAS_PREEMPT_LAZY) \
    $(wildcard include/config/HAVE_ARCH_WITHIN_STACK_FRAMES) \
    $(wildcard include/config/SH) \
  /mnt/h/matepad-linux/linux/include/linux/restart_block.h \
  /mnt/h/matepad-linux/linux/include/linux/time64.h \
  /mnt/h/matepad-linux/linux/include/linux/math64.h \
    $(wildcard include/config/ARCH_SUPPORTS_INT128) \
  /mnt/h/matepad-linux/linux/include/linux/math.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/div64.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/div64.h \
    $(wildcard include/config/CC_OPTIMIZE_FOR_PERFORMANCE) \
  /mnt/h/matepad-linux/linux/include/vdso/math64.h \
  /mnt/h/matepad-linux/linux/include/vdso/time64.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/time.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/time_types.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/thread_info.h \
    $(wildcard include/config/ARM64_SW_TTBR0_PAN) \
    $(wildcard include/config/ARM64_MPAM) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/memory.h \
    $(wildcard include/config/ARM64_VA_BITS) \
    $(wildcard include/config/KASAN_SHADOW_OFFSET) \
    $(wildcard include/config/RANDOMIZE_BASE) \
    $(wildcard include/config/DEBUG_VIRTUAL) \
    $(wildcard include/config/EFI) \
    $(wildcard include/config/ARM_GIC_V3_ITS) \
  /mnt/h/matepad-linux/linux/include/linux/sizes.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/page-def.h \
  /mnt/h/matepad-linux/linux/include/vdso/page.h \
    $(wildcard include/config/PAGE_SHIFT) \
  /mnt/h/matepad-linux/linux/include/linux/mmdebug.h \
    $(wildcard include/config/DEBUG_VM) \
    $(wildcard include/config/DEBUG_VM_IRQSOFF) \
    $(wildcard include/config/DEBUG_VM_PGFLAGS) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/boot.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/sections.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/sections.h \
    $(wildcard include/config/HAVE_FUNCTION_DESCRIPTORS) \
  /mnt/h/matepad-linux/linux/include/asm-generic/memory_model.h \
    $(wildcard include/config/FLATMEM) \
    $(wildcard include/config/SPARSEMEM_VMEMMAP) \
    $(wildcard include/config/SPARSEMEM) \
  /mnt/h/matepad-linux/linux/include/linux/pfn.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/stack_pointer.h \
  /mnt/h/matepad-linux/linux/include/vdso/processor.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/vdso/processor.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/cpufeature.h \
    $(wildcard include/config/ARM64_DEBUG_PRIORITY_MASKING) \
    $(wildcard include/config/ARM64_BTI_KERNEL) \
    $(wildcard include/config/ARM64_PA_BITS) \
    $(wildcard include/config/ARM64_HW_AFDBM) \
    $(wildcard include/config/ARM64_AMU_EXTN) \
    $(wildcard include/config/ARM64_LPA2) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/hwcap.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/hwcap.h \
  /mnt/h/matepad-linux/linux/include/linux/log2.h \
    $(wildcard include/config/ARCH_HAS_ILOG2_U32) \
    $(wildcard include/config/ARCH_HAS_ILOG2_U64) \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/kernel-hwcap.h \
  /mnt/h/matepad-linux/linux/include/linux/kernel.h \
    $(wildcard include/config/PREEMPT_VOLUNTARY_BUILD) \
    $(wildcard include/config/PREEMPT_) \
    $(wildcard include/config/PROVE_LOCKING) \
    $(wildcard include/config/DYNAMIC_FTRACE) \
  /mnt/h/matepad-linux/linux/include/linux/align.h \
  /mnt/h/matepad-linux/linux/include/vdso/align.h \
  /mnt/h/matepad-linux/linux/include/linux/container_of.h \
  /mnt/h/matepad-linux/linux/include/linux/kstrtox.h \
  /mnt/h/matepad-linux/linux/include/linux/minmax.h \
  /mnt/h/matepad-linux/linux/include/linux/sprintf.h \
  /mnt/h/matepad-linux/linux/include/linux/static_call_types.h \
    $(wildcard include/config/HAVE_STATIC_CALL) \
    $(wildcard include/config/HAVE_STATIC_CALL_INLINE) \
  /mnt/h/matepad-linux/linux/include/linux/trace_printk.h \
  /mnt/h/matepad-linux/linux/include/linux/instruction_pointer.h \
  /mnt/h/matepad-linux/linux/include/linux/util_macros.h \
    $(wildcard include/config/FOO_SUSPEND) \
  /mnt/h/matepad-linux/linux/include/linux/wordpart.h \
  /mnt/h/matepad-linux/linux/include/linux/cpumask.h \
    $(wildcard include/config/FORCE_NR_CPUS) \
    $(wildcard include/config/HOTPLUG_CPU) \
    $(wildcard include/config/DEBUG_PER_CPU_MAPS) \
    $(wildcard include/config/CPUMASK_OFFSTACK) \
  /mnt/h/matepad-linux/linux/include/linux/bitmap.h \
  /mnt/h/matepad-linux/linux/include/linux/find.h \
  /mnt/h/matepad-linux/linux/include/linux/bitmap-str.h \
  /mnt/h/matepad-linux/linux/include/linux/cpumask_types.h \
  /mnt/h/matepad-linux/linux/include/linux/threads.h \
    $(wildcard include/config/BASE_SMALL) \
  /mnt/h/matepad-linux/linux/include/linux/gfp_types.h \
  /mnt/h/matepad-linux/linux/include/linux/numa.h \
    $(wildcard include/config/NUMA_KEEP_MEMINFO) \
    $(wildcard include/config/HAVE_ARCH_NODE_DEV_GROUP) \
  /mnt/h/matepad-linux/linux/include/linux/nodemask.h \
    $(wildcard include/config/HIGHMEM) \
  /mnt/h/matepad-linux/linux/include/linux/nodemask_types.h \
    $(wildcard include/config/NODES_SHIFT) \
  /mnt/h/matepad-linux/linux/include/linux/random.h \
    $(wildcard include/config/VMGENID) \
  /mnt/h/matepad-linux/linux/include/linux/list.h \
    $(wildcard include/config/LIST_HARDENED) \
    $(wildcard include/config/DEBUG_LIST) \
  /mnt/h/matepad-linux/linux/include/linux/poison.h \
    $(wildcard include/config/ILLEGAL_POINTER_VALUE) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/random.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/ioctl.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/ioctl.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/ioctl.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/ioctl.h \
  /mnt/h/matepad-linux/linux/include/linux/irqnr.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/irqnr.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/sparsemem.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/pgtable-prot.h \
    $(wildcard include/config/HAVE_ARCH_USERFAULTFD_WP) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/pgtable-hwdef.h \
    $(wildcard include/config/PGTABLE_LEVELS) \
    $(wildcard include/config/ARM64_CONT_PTE_SHIFT) \
    $(wildcard include/config/ARM64_CONT_PMD_SHIFT) \
    $(wildcard include/config/ARM64_VA_BITS_52) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/pgtable-types.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/pgtable-nopud.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/pgtable-nop4d.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/rsi.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/rsi_cmds.h \
  /mnt/h/matepad-linux/linux/include/linux/arm-smccc.h \
    $(wildcard include/config/HAVE_ARM_SMCCC) \
    $(wildcard include/config/ARM) \
  /mnt/h/matepad-linux/linux/include/linux/uuid.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/rsi_smc.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/hw_breakpoint.h \
    $(wildcard include/config/CPU_PM) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/virt.h \
    $(wildcard include/config/KVM) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/ptrace.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/ptrace.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/sve_context.h \
  /mnt/h/matepad-linux/linux/include/linux/irqchip/arm-gic-v3-prio.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/stacktrace/frame.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/kasan.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/mte-kasan.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/pointer_auth.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/prctl.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/spectre.h \
  /mnt/h/matepad-linux/linux/include/linux/smp.h \
    $(wildcard include/config/UP_LATE_INIT) \
    $(wildcard include/config/CSD_LOCK_WAIT_DEBUG) \
  /mnt/h/matepad-linux/linux/include/linux/smp_types.h \
  /mnt/h/matepad-linux/linux/include/linux/llist.h \
    $(wildcard include/config/ARCH_HAVE_NMI_SAFE_CMPXCHG) \
  /mnt/h/matepad-linux/linux/include/linux/preempt.h \
    $(wildcard include/config/PREEMPT_COUNT) \
    $(wildcard include/config/TRACE_PREEMPT_TOGGLE) \
    $(wildcard include/config/PREEMPT_NONE) \
    $(wildcard include/config/PREEMPT_VOLUNTARY) \
    $(wildcard include/config/PREEMPT) \
    $(wildcard include/config/PREEMPT_LAZY) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/preempt.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/smp.h \
    $(wildcard include/config/ARM64_ACPI_PARKING_PROTOCOL) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/percpu.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/percpu.h \
    $(wildcard include/config/HAVE_SETUP_PER_CPU_AREA) \
  /mnt/h/matepad-linux/linux/include/linux/percpu-defs.h \
    $(wildcard include/config/ARCH_MODULE_NEEDS_WEAK_PER_CPU) \
    $(wildcard include/config/DEBUG_FORCE_WEAK_PER_CPU) \
    $(wildcard include/config/AMD_MEM_ENCRYPT) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/fpsimd.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/sigcontext.h \
  /mnt/h/matepad-linux/linux/include/linux/futex_types.h \
    $(wildcard include/config/FUTEX) \
    $(wildcard include/config/FUTEX_PRIVATE_HASH) \
    $(wildcard include/config/FUTEX_ROBUST_UNLOCK) \
  /mnt/h/matepad-linux/linux/include/linux/mutex_types.h \
    $(wildcard include/config/MUTEX_SPIN_ON_OWNER) \
    $(wildcard include/config/DEBUG_MUTEXES) \
  /mnt/h/matepad-linux/linux/include/linux/osq_lock.h \
  /mnt/h/matepad-linux/linux/include/linux/spinlock_types.h \
  /mnt/h/matepad-linux/linux/include/linux/rwlock_types.h \
  /mnt/h/matepad-linux/linux/include/linux/irqflags_types.h \
  /mnt/h/matepad-linux/linux/include/linux/pid_types.h \
  /mnt/h/matepad-linux/linux/include/linux/sem_types.h \
  /mnt/h/matepad-linux/linux/include/linux/shm.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/page.h \
  /mnt/h/matepad-linux/linux/include/linux/personality.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/personality.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/getorder.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/shmparam.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/shmparam.h \
  /mnt/h/matepad-linux/linux/include/linux/kmsan_types.h \
  /mnt/h/matepad-linux/linux/include/linux/plist_types.h \
  /mnt/h/matepad-linux/linux/include/linux/hrtimer_types.h \
  /mnt/h/matepad-linux/linux/include/linux/timerqueue_types.h \
  /mnt/h/matepad-linux/linux/include/linux/rbtree_types.h \
  /mnt/h/matepad-linux/linux/include/linux/timer_types.h \
  /mnt/h/matepad-linux/linux/include/linux/seccomp_types.h \
    $(wildcard include/config/SECCOMP) \
  /mnt/h/matepad-linux/linux/include/linux/refcount_types.h \
  /mnt/h/matepad-linux/linux/include/linux/resource.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/resource.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/resource.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/resource.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/resource.h \
  /mnt/h/matepad-linux/linux/include/linux/latencytop.h \
  /mnt/h/matepad-linux/linux/include/linux/sched/prio.h \
  /mnt/h/matepad-linux/linux/include/linux/sched/types.h \
  /mnt/h/matepad-linux/linux/include/linux/signal_types.h \
    $(wildcard include/config/OLD_SIGACTION) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/signal.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/signal.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/signal.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/signal.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/signal.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/signal-defs.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/siginfo.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/siginfo.h \
  /mnt/h/matepad-linux/linux/include/linux/spinlock.h \
  /mnt/h/matepad-linux/linux/include/linux/irqflags.h \
    $(wildcard include/config/IRQSOFF_TRACER) \
    $(wildcard include/config/PREEMPT_TRACER) \
    $(wildcard include/config/DEBUG_IRQFLAGS) \
    $(wildcard include/config/TRACE_IRQFLAGS_SUPPORT) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/irqflags.h \
  /mnt/h/matepad-linux/linux/include/linux/bottom_half.h \
  /mnt/h/matepad-linux/linux/include/linux/lockdep.h \
    $(wildcard include/config/DEBUG_LOCKING_API_SELFTESTS) \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/mmiowb.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/mmiowb.h \
    $(wildcard include/config/MMIOWB) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/spinlock.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/qspinlock.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/qspinlock.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/qrwlock.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/qrwlock.h \
  /mnt/h/matepad-linux/linux/include/linux/rwlock.h \
  /mnt/h/matepad-linux/linux/include/linux/spinlock_api_smp.h \
    $(wildcard include/config/INLINE_SPIN_LOCK) \
    $(wildcard include/config/INLINE_SPIN_LOCK_BH) \
    $(wildcard include/config/INLINE_SPIN_LOCK_IRQ) \
    $(wildcard include/config/INLINE_SPIN_LOCK_IRQSAVE) \
    $(wildcard include/config/INLINE_SPIN_TRYLOCK) \
    $(wildcard include/config/INLINE_SPIN_TRYLOCK_BH) \
    $(wildcard include/config/UNINLINE_SPIN_UNLOCK) \
    $(wildcard include/config/INLINE_SPIN_UNLOCK_BH) \
    $(wildcard include/config/INLINE_SPIN_UNLOCK_IRQ) \
    $(wildcard include/config/INLINE_SPIN_UNLOCK_IRQRESTORE) \
    $(wildcard include/config/GENERIC_LOCKBREAK) \
  /mnt/h/matepad-linux/linux/include/linux/rwlock_api_smp.h \
    $(wildcard include/config/INLINE_READ_LOCK) \
    $(wildcard include/config/INLINE_WRITE_LOCK) \
    $(wildcard include/config/INLINE_READ_LOCK_BH) \
    $(wildcard include/config/INLINE_WRITE_LOCK_BH) \
    $(wildcard include/config/INLINE_READ_LOCK_IRQ) \
    $(wildcard include/config/INLINE_WRITE_LOCK_IRQ) \
    $(wildcard include/config/INLINE_READ_LOCK_IRQSAVE) \
    $(wildcard include/config/INLINE_WRITE_LOCK_IRQSAVE) \
    $(wildcard include/config/INLINE_READ_TRYLOCK) \
    $(wildcard include/config/INLINE_WRITE_TRYLOCK) \
    $(wildcard include/config/INLINE_READ_UNLOCK) \
    $(wildcard include/config/INLINE_WRITE_UNLOCK) \
    $(wildcard include/config/INLINE_READ_UNLOCK_BH) \
    $(wildcard include/config/INLINE_WRITE_UNLOCK_BH) \
    $(wildcard include/config/INLINE_READ_UNLOCK_IRQ) \
    $(wildcard include/config/INLINE_WRITE_UNLOCK_IRQ) \
    $(wildcard include/config/INLINE_READ_UNLOCK_IRQRESTORE) \
    $(wildcard include/config/INLINE_WRITE_UNLOCK_IRQRESTORE) \
  /mnt/h/matepad-linux/linux/include/linux/syscall_user_dispatch_types.h \
  /mnt/h/matepad-linux/linux/include/linux/mm_types_task.h \
    $(wildcard include/config/ARCH_WANT_BATCHED_UNMAP_TLB_FLUSH) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/tlbbatch.h \
  /mnt/h/matepad-linux/linux/include/linux/netdevice_xmit.h \
    $(wildcard include/config/NET_ACT_MIRRED) \
    $(wildcard include/config/NET_EGRESS) \
    $(wildcard include/config/NF_DUP_NETDEV) \
  /mnt/h/matepad-linux/linux/include/linux/task_io_accounting.h \
    $(wildcard include/config/TASK_IO_ACCOUNTING) \
  /mnt/h/matepad-linux/linux/include/linux/posix-timers_types.h \
    $(wildcard include/config/POSIX_TIMERS) \
  /mnt/h/matepad-linux/linux/include/linux/rseq_types.h \
    $(wildcard include/config/RSEQ) \
    $(wildcard include/config/RSEQ_SLICE_EXTENSION) \
  /mnt/h/matepad-linux/linux/include/linux/irq_work_types.h \
  /mnt/h/matepad-linux/linux/include/linux/workqueue_types.h \
  /mnt/h/matepad-linux/linux/include/linux/seqlock_types.h \
  /mnt/h/matepad-linux/linux/include/linux/kcsan.h \
  /mnt/h/matepad-linux/linux/include/linux/rv.h \
    $(wildcard include/config/RV_LTL_MONITOR) \
    $(wildcard include/config/RV_HA_MONITOR) \
    $(wildcard include/config/RV_REACTORS) \
  /mnt/h/matepad-linux/linux/include/linux/uidgid_types.h \
  /mnt/h/matepad-linux/linux/include/linux/tracepoint-defs.h \
    $(wildcard include/config/TRACEPOINTS) \
  /mnt/h/matepad-linux/linux/include/linux/unwind_deferred_types.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/kmap_size.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/kmap_size.h \
    $(wildcard include/config/DEBUG_KMAP_LOCAL) \
  /mnt/h/matepad-linux/out/kernel-v90-primary/include/generated/rq-offsets.h \
  /mnt/h/matepad-linux/linux/include/linux/sched/ext.h \
    $(wildcard include/config/EXT_GROUP_SCHED) \
  /mnt/h/matepad-linux/linux/include/linux/energy_model.h \
  /mnt/h/matepad-linux/linux/include/linux/kobject.h \
    $(wildcard include/config/UEVENT_HELPER) \
    $(wildcard include/config/DEBUG_KOBJECT_RELEASE) \
  /mnt/h/matepad-linux/linux/include/linux/sysfs.h \
    $(wildcard include/config/SYSFS) \
  /mnt/h/matepad-linux/linux/include/linux/kernfs.h \
    $(wildcard include/config/KERNFS) \
  /mnt/h/matepad-linux/linux/include/linux/mutex.h \
  /mnt/h/matepad-linux/linux/include/linux/debug_locks.h \
  /mnt/h/matepad-linux/linux/include/linux/idr.h \
  /mnt/h/matepad-linux/linux/include/linux/radix-tree.h \
  /mnt/h/matepad-linux/linux/include/linux/percpu.h \
    $(wildcard include/config/KMALLOC_PARTITION_CACHES) \
    $(wildcard include/config/PAGE_SIZE_4KB) \
    $(wildcard include/config/NEED_PER_CPU_PAGE_FIRST_CHUNK) \
  /mnt/h/matepad-linux/linux/include/linux/alloc_tag.h \
    $(wildcard include/config/MEM_ALLOC_PROFILING_ENABLED_BY_DEFAULT) \
  /mnt/h/matepad-linux/linux/include/linux/codetag.h \
    $(wildcard include/config/CODE_TAGGING) \
  /mnt/h/matepad-linux/linux/include/linux/rcupdate.h \
    $(wildcard include/config/TINY_RCU) \
    $(wildcard include/config/RCU_STRICT_GRACE_PERIOD) \
    $(wildcard include/config/RCU_LAZY) \
    $(wildcard include/config/RCU_STALL_COMMON) \
    $(wildcard include/config/VIRT_XFER_TO_GUEST_WORK) \
    $(wildcard include/config/RCU_NOCB_CPU) \
    $(wildcard include/config/TASKS_RCU_GENERIC) \
    $(wildcard include/config/TASKS_RUDE_RCU) \
    $(wildcard include/config/TREE_RCU) \
    $(wildcard include/config/DEBUG_OBJECTS_RCU_HEAD) \
    $(wildcard include/config/PROVE_RCU) \
    $(wildcard include/config/ARCH_WEAK_RELEASE_ACQUIRE) \
  /mnt/h/matepad-linux/linux/include/linux/context_tracking_irq.h \
    $(wildcard include/config/CONTEXT_TRACKING_IDLE) \
  /mnt/h/matepad-linux/linux/include/linux/rcutree.h \
  /mnt/h/matepad-linux/linux/include/linux/xarray.h \
    $(wildcard include/config/XARRAY_MULTI) \
  /mnt/h/matepad-linux/linux/include/linux/gfp.h \
    $(wildcard include/config/ZONE_DMA) \
    $(wildcard include/config/ZONE_DMA32) \
    $(wildcard include/config/ZONE_DEVICE) \
    $(wildcard include/config/CONTIG_ALLOC) \
  /mnt/h/matepad-linux/linux/include/linux/mmzone.h \
    $(wildcard include/config/ARCH_FORCE_MAX_ORDER) \
    $(wildcard include/config/PAGE_BLOCK_MAX_ORDER) \
    $(wildcard include/config/HAVE_GIGANTIC_FOLIOS) \
    $(wildcard include/config/HUGETLB_PAGE) \
    $(wildcard include/config/HUGETLB_PAGE_OPTIMIZE_VMEMMAP) \
    $(wildcard include/config/CMA) \
    $(wildcard include/config/MEMORY_ISOLATION) \
    $(wildcard include/config/ZSMALLOC) \
    $(wildcard include/config/UNACCEPTED_MEMORY) \
    $(wildcard include/config/IOMMU_SUPPORT) \
    $(wildcard include/config/SWAP) \
    $(wildcard include/config/TRANSPARENT_HUGEPAGE) \
    $(wildcard include/config/LRU_GEN_STATS) \
    $(wildcard include/config/LRU_GEN_WALKS_MMU) \
    $(wildcard include/config/MEMORY_FAILURE) \
    $(wildcard include/config/PAGE_EXTENSION) \
    $(wildcard include/config/DEFERRED_STRUCT_PAGE_INIT) \
    $(wildcard include/config/HAVE_MEMORYLESS_NODES) \
    $(wildcard include/config/SPARSEMEM_EXTREME) \
    $(wildcard include/config/SPARSEMEM_VMEMMAP_PREINIT) \
    $(wildcard include/config/HAVE_ARCH_PFN_VALID) \
  /mnt/h/matepad-linux/linux/include/linux/list_nulls.h \
  /mnt/h/matepad-linux/linux/include/linux/wait.h \
  /mnt/h/matepad-linux/linux/include/linux/seqlock.h \
    $(wildcard include/config/CC_IS_GCC) \
    $(wildcard include/config/GCC_VERSION) \
    $(wildcard include/config/UBSAN_ALIGNMENT) \
  /mnt/h/matepad-linux/linux/include/linux/pageblock-flags.h \
    $(wildcard include/config/HUGETLB_PAGE_SIZE_VARIABLE) \
  /mnt/h/matepad-linux/linux/include/linux/page-flags-layout.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/include/generated/bounds.h \
  /mnt/h/matepad-linux/linux/include/linux/mm_types.h \
    $(wildcard include/config/HAVE_ALIGNED_STRUCT_PAGE) \
    $(wildcard include/config/SLAB_OBJ_EXT) \
    $(wildcard include/config/HUGETLB_PMD_PAGE_TABLE_SHARING) \
    $(wildcard include/config/SLAB_FREELIST_HARDENED) \
    $(wildcard include/config/USERFAULTFD) \
    $(wildcard include/config/ANON_VMA_NAME) \
    $(wildcard include/config/PER_VMA_LOCK) \
    $(wildcard include/config/HAVE_ARCH_COMPAT_MMAP_BASES) \
    $(wildcard include/config/MEMBARRIER) \
    $(wildcard include/config/ARCH_HAS_ELF_CORE_EFLAGS) \
    $(wildcard include/config/AIO) \
    $(wildcard include/config/MMU_NOTIFIER) \
    $(wildcard include/config/SPLIT_PMD_PTLOCKS) \
    $(wildcard include/config/IOMMU_MM_DATA) \
    $(wildcard include/config/KSM) \
    $(wildcard include/config/MM_ID) \
    $(wildcard include/config/CORE_DUMP_DEFAULT_ELF_HEADERS) \
  /mnt/h/matepad-linux/linux/include/linux/auxvec.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/auxvec.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/auxvec.h \
  /mnt/h/matepad-linux/linux/include/linux/kref.h \
  /mnt/h/matepad-linux/linux/include/linux/refcount.h \
  /mnt/h/matepad-linux/linux/include/linux/rbtree.h \
  /mnt/h/matepad-linux/linux/include/linux/maple_tree.h \
    $(wildcard include/config/MAPLE_RCU_DISABLED) \
    $(wildcard include/config/DEBUG_MAPLE_TREE) \
  /mnt/h/matepad-linux/linux/include/linux/rwsem.h \
    $(wildcard include/config/RWSEM_SPIN_ON_OWNER) \
    $(wildcard include/config/DEBUG_RWSEMS) \
  /mnt/h/matepad-linux/linux/include/linux/completion.h \
  /mnt/h/matepad-linux/linux/include/linux/swait.h \
  /mnt/h/matepad-linux/linux/include/linux/uprobes.h \
  /mnt/h/matepad-linux/linux/include/linux/timer.h \
    $(wildcard include/config/DEBUG_OBJECTS_TIMERS) \
    $(wildcard include/config/NO_HZ_COMMON) \
  /mnt/h/matepad-linux/linux/include/linux/ktime.h \
  /mnt/h/matepad-linux/linux/include/linux/jiffies.h \
  /mnt/h/matepad-linux/linux/include/linux/time.h \
  /mnt/h/matepad-linux/linux/include/linux/time32.h \
  /mnt/h/matepad-linux/linux/include/linux/timex.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/timex.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/timex.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/arch_timer.h \
    $(wildcard include/config/ARM_ARCH_TIMER_OOL_WORKAROUND) \
  /mnt/h/matepad-linux/linux/include/clocksource/arm_arch_timer.h \
    $(wildcard include/config/ARM_ARCH_TIMER) \
  /mnt/h/matepad-linux/linux/include/linux/timecounter.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/timex.h \
  /mnt/h/matepad-linux/linux/include/vdso/time32.h \
  /mnt/h/matepad-linux/linux/include/vdso/time.h \
  /mnt/h/matepad-linux/linux/include/vdso/jiffies.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/include/generated/timeconst.h \
  /mnt/h/matepad-linux/linux/include/vdso/ktime.h \
  /mnt/h/matepad-linux/linux/include/linux/timekeeping.h \
    $(wildcard include/config/POSIX_AUX_CLOCKS) \
    $(wildcard include/config/GENERIC_CMOS_UPDATE) \
  /mnt/h/matepad-linux/linux/include/linux/clocksource_ids.h \
  /mnt/h/matepad-linux/linux/include/linux/debugobjects.h \
    $(wildcard include/config/DEBUG_OBJECTS) \
    $(wildcard include/config/DEBUG_OBJECTS_FREE) \
  /mnt/h/matepad-linux/linux/include/linux/workqueue.h \
    $(wildcard include/config/DEBUG_OBJECTS_WORK) \
    $(wildcard include/config/FREEZER) \
    $(wildcard include/config/WQ_WATCHDOG) \
  /mnt/h/matepad-linux/linux/include/linux/percpu_counter.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/mmu.h \
    $(wildcard include/config/ARM64_E0PD) \
  /mnt/h/matepad-linux/linux/include/linux/page-flags.h \
    $(wildcard include/config/PAGE_IDLE_FLAG) \
    $(wildcard include/config/ARCH_USES_PG_ARCH_2) \
    $(wildcard include/config/ARCH_USES_PG_ARCH_3) \
    $(wildcard include/config/MIGRATION) \
    $(wildcard include/config/DEBUG_KMAP_LOCAL_FORCE_MAP) \
  /mnt/h/matepad-linux/linux/include/linux/local_lock.h \
  /mnt/h/matepad-linux/linux/include/linux/local_lock_internal.h \
  /mnt/h/matepad-linux/linux/include/linux/zswap.h \
    $(wildcard include/config/ZSWAP) \
  /mnt/h/matepad-linux/linux/include/linux/memory_hotplug.h \
    $(wildcard include/config/ARCH_HAS_ADD_PAGES) \
    $(wildcard include/config/MEMORY_HOTREMOVE) \
  /mnt/h/matepad-linux/linux/include/linux/notifier.h \
    $(wildcard include/config/TREE_SRCU) \
  /mnt/h/matepad-linux/linux/include/linux/srcu.h \
    $(wildcard include/config/TINY_SRCU) \
    $(wildcard include/config/NEED_SRCU_NMI_SAFE) \
  /mnt/h/matepad-linux/linux/include/linux/rcu_segcblist.h \
  /mnt/h/matepad-linux/linux/include/linux/srcutree.h \
  /mnt/h/matepad-linux/linux/include/linux/rcu_node_tree.h \
    $(wildcard include/config/RCU_FANOUT) \
    $(wildcard include/config/RCU_FANOUT_LEAF) \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/mmzone.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/mmzone.h \
  /mnt/h/matepad-linux/linux/include/linux/topology.h \
    $(wildcard include/config/USE_PERCPU_NUMA_NODE_ID) \
    $(wildcard include/config/SCHED_SMT) \
    $(wildcard include/config/GENERIC_ARCH_TOPOLOGY) \
  /mnt/h/matepad-linux/linux/include/linux/arch_topology.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/topology.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/numa.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/numa.h \
    $(wildcard include/config/NUMA_EMU) \
  /mnt/h/matepad-linux/linux/include/asm-generic/topology.h \
  /mnt/h/matepad-linux/linux/include/linux/sched/mm.h \
    $(wildcard include/config/MMU_LAZY_TLB_REFCOUNT) \
    $(wildcard include/config/ARCH_HAS_MEMBARRIER_CALLBACKS) \
    $(wildcard include/config/ARCH_HAS_SYNC_CORE_BEFORE_USERMODE) \
  /mnt/h/matepad-linux/linux/include/linux/sync_core.h \
    $(wildcard include/config/ARCH_HAS_PREPARE_SYNC_CORE_CMD) \
  /mnt/h/matepad-linux/linux/include/linux/sched/coredump.h \
  /mnt/h/matepad-linux/linux/include/linux/uidgid.h \
    $(wildcard include/config/MULTIUSER) \
    $(wildcard include/config/USER_NS) \
  /mnt/h/matepad-linux/linux/include/linux/highuid.h \
  /mnt/h/matepad-linux/linux/include/linux/kobject_ns.h \
  /mnt/h/matepad-linux/linux/include/linux/stat.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/stat.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/stat.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/stat.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/compat.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/compat.h \
    $(wildcard include/config/COMPAT_FOR_U64_ALIGNMENT) \
  /mnt/h/matepad-linux/linux/include/linux/sched/task_stack.h \
    $(wildcard include/config/STACK_GROWSUP) \
    $(wildcard include/config/DEBUG_STACK_USAGE) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/magic.h \
  /mnt/h/matepad-linux/linux/include/linux/kasan.h \
    $(wildcard include/config/KASAN_STACK) \
    $(wildcard include/config/KASAN_VMALLOC) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/stat.h \
  /mnt/h/matepad-linux/linux/include/linux/sched/cpufreq.h \
    $(wildcard include/config/CPU_FREQ) \
  /mnt/h/matepad-linux/linux/include/linux/sched/topology.h \
    $(wildcard include/config/SCHED_CLUSTER) \
    $(wildcard include/config/SCHED_MC) \
    $(wildcard include/config/CPU_FREQ_GOV_SCHEDUTIL) \
  /mnt/h/matepad-linux/linux/include/linux/sched/idle.h \
  /mnt/h/matepad-linux/linux/include/linux/sched/sd_flags.h \
  /mnt/h/matepad-linux/linux/include/linux/ioport.h \
  /mnt/h/matepad-linux/linux/include/linux/klist.h \
  /mnt/h/matepad-linux/linux/include/linux/pm.h \
    $(wildcard include/config/VT_CONSOLE_SLEEP) \
    $(wildcard include/config/CXL_SUSPEND) \
    $(wildcard include/config/PM_CLK) \
    $(wildcard include/config/PM_GENERIC_DOMAINS) \
  /mnt/h/matepad-linux/linux/include/linux/device/bus.h \
    $(wildcard include/config/ACPI) \
  /mnt/h/matepad-linux/linux/include/linux/device/class.h \
  /mnt/h/matepad-linux/linux/include/linux/device/devres.h \
    $(wildcard include/config/HAS_IOMEM) \
  /mnt/h/matepad-linux/linux/include/linux/device/driver.h \
  /mnt/h/matepad-linux/linux/include/linux/module.h \
    $(wildcard include/config/MODULES_TREE_LOOKUP) \
    $(wildcard include/config/STACKTRACE_BUILD_ID) \
    $(wildcard include/config/ARCH_USES_CFI_TRAPS) \
    $(wildcard include/config/MODULE_SIG) \
    $(wildcard include/config/KALLSYMS) \
    $(wildcard include/config/BPF_EVENTS) \
    $(wildcard include/config/DEBUG_INFO_BTF_MODULES) \
    $(wildcard include/config/EVENT_TRACING) \
    $(wildcard include/config/KPROBES) \
    $(wildcard include/config/MODULE_UNLOAD) \
    $(wildcard include/config/CONSTRUCTORS) \
    $(wildcard include/config/FUNCTION_ERROR_INJECTION) \
    $(wildcard include/config/MITIGATION_RETPOLINE) \
  /mnt/h/matepad-linux/linux/include/linux/buildid.h \
    $(wildcard include/config/VMCORE_INFO) \
  /mnt/h/matepad-linux/linux/include/linux/kmod.h \
  /mnt/h/matepad-linux/linux/include/linux/umh.h \
  /mnt/h/matepad-linux/linux/include/linux/sysctl.h \
    $(wildcard include/config/SYSCTL) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/sysctl.h \
  /mnt/h/matepad-linux/linux/include/linux/elf.h \
    $(wildcard include/config/ARCH_HAVE_EXTRA_ELF_NOTES) \
    $(wildcard include/config/ARCH_USE_GNU_PROPERTY) \
    $(wildcard include/config/ARCH_HAVE_ELF_PROT) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/elf.h \
    $(wildcard include/config/COMPAT_VDSO) \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/user.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/user.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/elf.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/elf-em.h \
  /mnt/h/matepad-linux/linux/include/linux/fs.h \
    $(wildcard include/config/FANOTIFY_ACCESS_PERMISSIONS) \
    $(wildcard include/config/FS_POSIX_ACL) \
    $(wildcard include/config/CGROUP_WRITEBACK) \
    $(wildcard include/config/IMA) \
    $(wildcard include/config/FILE_LOCKING) \
    $(wildcard include/config/FSNOTIFY) \
    $(wildcard include/config/EPOLL) \
    $(wildcard include/config/FS_DAX) \
    $(wildcard include/config/BLOCK) \
    $(wildcard include/config/UNICODE) \
  /mnt/h/matepad-linux/linux/include/linux/fs/super.h \
  /mnt/h/matepad-linux/linux/include/linux/fs/super_types.h \
    $(wildcard include/config/QUOTA) \
    $(wildcard include/config/FS_ENCRYPTION) \
    $(wildcard include/config/FS_VERITY) \
  /mnt/h/matepad-linux/linux/include/linux/fs_dirent.h \
  /mnt/h/matepad-linux/linux/include/linux/errseq.h \
  /mnt/h/matepad-linux/linux/include/linux/list_lru.h \
  /mnt/h/matepad-linux/linux/include/linux/shrinker.h \
    $(wildcard include/config/SHRINKER_DEBUG) \
  /mnt/h/matepad-linux/linux/include/linux/list_bl.h \
  /mnt/h/matepad-linux/linux/include/linux/bit_spinlock.h \
  /mnt/h/matepad-linux/linux/include/linux/percpu-rwsem.h \
  /mnt/h/matepad-linux/linux/include/linux/rcuwait.h \
  /mnt/h/matepad-linux/linux/include/linux/sched/signal.h \
    $(wildcard include/config/SCHED_AUTOGROUP) \
    $(wildcard include/config/BSD_PROCESS_ACCT) \
    $(wildcard include/config/TASKSTATS) \
  /mnt/h/matepad-linux/linux/include/linux/rculist.h \
    $(wildcard include/config/PROVE_RCU_LIST) \
  /mnt/h/matepad-linux/linux/include/linux/signal.h \
    $(wildcard include/config/DYNAMIC_SIGFRAME) \
    $(wildcard include/config/PROC_FS) \
  /mnt/h/matepad-linux/linux/include/linux/sched/jobctl.h \
  /mnt/h/matepad-linux/linux/include/linux/sched/task.h \
    $(wildcard include/config/HAVE_EXIT_THREAD) \
    $(wildcard include/config/ARCH_WANTS_DYNAMIC_TASK_STRUCT) \
    $(wildcard include/config/HAVE_ARCH_THREAD_STRUCT_WHITELIST) \
  /mnt/h/matepad-linux/linux/include/linux/uaccess.h \
    $(wildcard include/config/ARCH_HAS_SUBPAGE_FAULTS) \
    $(wildcard include/config/ARCH_MEMORY_ORDER_TSO) \
    $(wildcard include/config/HARDENED_USERCOPY) \
  /mnt/h/matepad-linux/linux/include/linux/fault-inject-usercopy.h \
    $(wildcard include/config/FAULT_INJECTION_USERCOPY) \
  /mnt/h/matepad-linux/linux/include/linux/nospec.h \
  /mnt/h/matepad-linux/linux/include/linux/ucopysize.h \
    $(wildcard include/config/HARDENED_USERCOPY_DEFAULT_ON) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/uaccess.h \
    $(wildcard include/config/CC_HAS_ASM_GOTO_OUTPUT) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/kernel-pgtable.h \
    $(wildcard include/config/RELOCATABLE) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/asm-extable.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/mte.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/extable.h \
    $(wildcard include/config/BPF_JIT) \
  /mnt/h/matepad-linux/linux/include/asm-generic/access_ok.h \
    $(wildcard include/config/ALTERNATE_USER_ADDRESS_SPACE) \
  /mnt/h/matepad-linux/linux/include/linux/cred.h \
  /mnt/h/matepad-linux/linux/include/linux/capability.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/capability.h \
  /mnt/h/matepad-linux/linux/include/linux/key.h \
    $(wildcard include/config/KEY_NOTIFICATIONS) \
    $(wildcard include/config/NET) \
  /mnt/h/matepad-linux/linux/include/linux/assoc_array.h \
    $(wildcard include/config/ASSOCIATIVE_ARRAY) \
  /mnt/h/matepad-linux/linux/include/linux/sched/user.h \
    $(wildcard include/config/VFIO_PCI_ZDEV_KVM) \
    $(wildcard include/config/IOMMUFD) \
    $(wildcard include/config/WATCH_QUEUE) \
  /mnt/h/matepad-linux/linux/include/linux/pid.h \
  /mnt/h/matepad-linux/linux/include/linux/rhashtable-types.h \
  /mnt/h/matepad-linux/linux/include/linux/posix-timers.h \
  /mnt/h/matepad-linux/linux/include/linux/alarmtimer.h \
    $(wildcard include/config/RTC_CLASS) \
  /mnt/h/matepad-linux/linux/include/linux/hrtimer.h \
    $(wildcard include/config/HIGH_RES_TIMERS) \
    $(wildcard include/config/TIME_LOW_RES) \
    $(wildcard include/config/TIMERFD) \
  /mnt/h/matepad-linux/linux/include/linux/hrtimer_defs.h \
  /mnt/h/matepad-linux/linux/include/linux/timerqueue.h \
  /mnt/h/matepad-linux/linux/include/linux/hrtimer_rearm.h \
    $(wildcard include/config/HRTIMER_REARM_DEFERRED) \
  /mnt/h/matepad-linux/linux/include/linux/rcuref.h \
  /mnt/h/matepad-linux/linux/include/linux/rcu_sync.h \
  /mnt/h/matepad-linux/linux/include/linux/quota.h \
    $(wildcard include/config/QUOTA_NETLINK_INTERFACE) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/dqblk_xfs.h \
  /mnt/h/matepad-linux/linux/include/linux/dqblk_v1.h \
  /mnt/h/matepad-linux/linux/include/linux/dqblk_v2.h \
  /mnt/h/matepad-linux/linux/include/linux/dqblk_qtree.h \
  /mnt/h/matepad-linux/linux/include/linux/projid.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/quota.h \
  /mnt/h/matepad-linux/linux/include/linux/unicode.h \
  /mnt/h/matepad-linux/linux/include/linux/dcache.h \
  /mnt/h/matepad-linux/linux/include/linux/rculist_bl.h \
  /mnt/h/matepad-linux/linux/include/linux/lockref.h \
    $(wildcard include/config/ARCH_USE_CMPXCHG_LOCKREF) \
  /mnt/h/matepad-linux/linux/include/linux/stringhash.h \
    $(wildcard include/config/DCACHE_WORD_ACCESS) \
  /mnt/h/matepad-linux/linux/include/linux/hash.h \
    $(wildcard include/config/HAVE_ARCH_HASH) \
  /mnt/h/matepad-linux/linux/include/linux/vfsdebug.h \
    $(wildcard include/config/DEBUG_VFS) \
  /mnt/h/matepad-linux/linux/include/linux/wait_bit.h \
  /mnt/h/matepad-linux/linux/include/linux/kdev_t.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/kdev_t.h \
  /mnt/h/matepad-linux/linux/include/linux/path.h \
  /mnt/h/matepad-linux/linux/include/linux/semaphore.h \
  /mnt/h/matepad-linux/linux/include/linux/fcntl.h \
    $(wildcard include/config/ARCH_32BIT_OFF_T) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/fcntl.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/uapi/asm/fcntl.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/fcntl.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/openat2.h \
  /mnt/h/matepad-linux/linux/include/linux/migrate_mode.h \
  /mnt/h/matepad-linux/linux/include/linux/delayed_call.h \
  /mnt/h/matepad-linux/linux/include/linux/ioprio.h \
  /mnt/h/matepad-linux/linux/include/linux/sched/rt.h \
  /mnt/h/matepad-linux/linux/include/linux/iocontext.h \
    $(wildcard include/config/BLK_ICQ) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/ioprio.h \
  /mnt/h/matepad-linux/linux/include/linux/mount.h \
  /mnt/h/matepad-linux/linux/include/linux/mnt_idmapping.h \
  /mnt/h/matepad-linux/linux/include/linux/slab.h \
    $(wildcard include/config/FAILSLAB) \
    $(wildcard include/config/KFENCE) \
    $(wildcard include/config/SLUB_TINY) \
    $(wildcard include/config/SLUB_DEBUG) \
    $(wildcard include/config/KMALLOC_PARTITION_RANDOM) \
    $(wildcard include/config/KMALLOC_PARTITION_TYPED) \
    $(wildcard include/config/SLAB_BUCKETS) \
    $(wildcard include/config/KVFREE_RCU_BATCHED) \
  /mnt/h/matepad-linux/linux/include/linux/percpu-refcount.h \
  /mnt/h/matepad-linux/linux/include/linux/rw_hint.h \
  /mnt/h/matepad-linux/linux/include/linux/file_ref.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/fs.h \
  /mnt/h/matepad-linux/linux/include/linux/moduleparam.h \
    $(wildcard include/config/ALPHA) \
    $(wildcard include/config/PPC64) \
  /mnt/h/matepad-linux/linux/include/linux/rbtree_latch.h \
  /mnt/h/matepad-linux/linux/include/linux/error-injection.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/error-injection.h \
  /mnt/h/matepad-linux/linux/include/linux/dynamic_debug.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/module.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/module.h \
    $(wildcard include/config/HAVE_MOD_ARCH_SPECIFIC) \
  /mnt/h/matepad-linux/linux/include/linux/device-id/acpi.h \
  /mnt/h/matepad-linux/linux/include/linux/device-id/of.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/device.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/device.h \
  /mnt/h/matepad-linux/linux/include/linux/pm_wakeup.h \
  /mnt/h/matepad-linux/linux/include/linux/delay.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/delay.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/delay.h \
  /mnt/h/matepad-linux/linux/include/linux/gpio/consumer.h \
    $(wildcard include/config/GPIOLIB) \
    $(wildcard include/config/HTE) \
    $(wildcard include/config/GPIO_SYSFS) \
  /mnt/h/matepad-linux/linux/include/linux/gpio/defs.h \
  /mnt/h/matepad-linux/linux/include/linux/i2c.h \
    $(wildcard include/config/I2C) \
    $(wildcard include/config/I2C_SLAVE) \
    $(wildcard include/config/I2C_BOARDINFO) \
    $(wildcard include/config/I2C_MUX) \
  /mnt/h/matepad-linux/linux/include/linux/acpi.h \
    $(wildcard include/config/ACPI_TABLE_LIB) \
    $(wildcard include/config/ACPI_DEBUGGER) \
    $(wildcard include/config/X86) \
    $(wildcard include/config/LOONGARCH) \
    $(wildcard include/config/RISCV) \
    $(wildcard include/config/ACPI_PROCESSOR_CSTATE) \
    $(wildcard include/config/ACPI_HOTPLUG_CPU) \
    $(wildcard include/config/ACPI_HOTPLUG_IOAPIC) \
    $(wildcard include/config/X86_IO_APIC) \
    $(wildcard include/config/PCI) \
    $(wildcard include/config/ACPI_WMI) \
    $(wildcard include/config/ACPI_THERMAL_LIB) \
    $(wildcard include/config/ACPI_HMAT) \
    $(wildcard include/config/ACPI_NUMA) \
    $(wildcard include/config/HIBERNATION) \
    $(wildcard include/config/ACPI_HOTPLUG_MEMORY) \
    $(wildcard include/config/ACPI_CONTAINER) \
    $(wildcard include/config/ACPI_GTDT) \
    $(wildcard include/config/ACPI_MRRM) \
    $(wildcard include/config/SUSPEND) \
    $(wildcard include/config/ACPI_EC) \
    $(wildcard include/config/ACPI_TABLE_UPGRADE) \
    $(wildcard include/config/ACPI_WATCHDOG) \
    $(wildcard include/config/ACPI_SPCR_TABLE) \
    $(wildcard include/config/ACPI_GENERIC_GSI) \
    $(wildcard include/config/ACPI_LPIT) \
    $(wildcard include/config/ACPI_PROCESSOR_IDLE) \
    $(wildcard include/config/ACPI_PPTT) \
    $(wildcard include/config/ACPI_PCC) \
    $(wildcard include/config/ACPI_FFH) \
  /mnt/h/matepad-linux/linux/include/linux/resource_ext.h \
  /mnt/h/matepad-linux/linux/include/linux/property.h \
  /mnt/h/matepad-linux/linux/include/linux/fwnode.h \
  /mnt/h/matepad-linux/linux/include/linux/node.h \
    $(wildcard include/config/HMEM_REPORTING) \
  /mnt/h/matepad-linux/linux/include/acpi/acpi.h \
  /mnt/h/matepad-linux/linux/include/acpi/platform/acenv.h \
  /mnt/h/matepad-linux/linux/include/acpi/platform/acgcc.h \
  /mnt/h/matepad-linux/linux/include/acpi/platform/aclinux.h \
    $(wildcard include/config/ACPI_REDUCED_HARDWARE_ONLY) \
    $(wildcard include/config/ACPI_DEBUG) \
  /mnt/h/matepad-linux/linux/include/linux/ctype.h \
  /mnt/h/matepad-linux/linux/include/acpi/acnames.h \
  /mnt/h/matepad-linux/linux/include/acpi/actypes.h \
  /mnt/h/matepad-linux/linux/include/acpi/acexcep.h \
  /mnt/h/matepad-linux/linux/include/acpi/actbl.h \
  /mnt/h/matepad-linux/linux/include/acpi/actbl1.h \
  /mnt/h/matepad-linux/linux/include/acpi/actbl2.h \
  /mnt/h/matepad-linux/linux/include/acpi/actbl3.h \
  /mnt/h/matepad-linux/linux/include/acpi/acrestyp.h \
  /mnt/h/matepad-linux/linux/include/acpi/platform/acenvex.h \
  /mnt/h/matepad-linux/linux/include/acpi/platform/aclinuxex.h \
  /mnt/h/matepad-linux/linux/include/acpi/platform/acgccex.h \
  /mnt/h/matepad-linux/linux/include/acpi/acoutput.h \
  /mnt/h/matepad-linux/linux/include/acpi/acpiosxf.h \
  /mnt/h/matepad-linux/linux/include/acpi/acpixf.h \
  /mnt/h/matepad-linux/linux/include/acpi/acconfig.h \
  /mnt/h/matepad-linux/linux/include/acpi/acbuffer.h \
  /mnt/h/matepad-linux/linux/include/acpi/acpi_numa.h \
  /mnt/h/matepad-linux/linux/include/linux/device-id/i2c.h \
  /mnt/h/matepad-linux/linux/include/linux/regulator/consumer.h \
    $(wildcard include/config/REGULATOR) \
  /mnt/h/matepad-linux/linux/include/linux/suspend.h \
    $(wildcard include/config/VT) \
    $(wildcard include/config/HIBERNATION_SNAPSHOT_DEV) \
    $(wildcard include/config/PM_SLEEP_DEBUG) \
    $(wildcard include/config/PM_AUTOSLEEP) \
  /mnt/h/matepad-linux/linux/include/linux/swap.h \
    $(wildcard include/config/DEVICE_PRIVATE) \
    $(wildcard include/config/THP_SWAP) \
  /mnt/h/matepad-linux/linux/include/linux/memcontrol.h \
    $(wildcard include/config/MEMCG_NMI_SAFETY_REQUIRES_ATOMIC) \
  /mnt/h/matepad-linux/linux/include/linux/cgroup.h \
    $(wildcard include/config/DEBUG_CGROUP_REF) \
    $(wildcard include/config/CGROUP_CPUACCT) \
    $(wildcard include/config/SOCK_CGROUP_DATA) \
    $(wildcard include/config/CGROUP_DATA) \
    $(wildcard include/config/CGROUP_BPF) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/cgroupstats.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/taskstats.h \
  /mnt/h/matepad-linux/linux/include/linux/seq_file.h \
  /mnt/h/matepad-linux/linux/include/linux/string_helpers.h \
  /mnt/h/matepad-linux/linux/include/linux/string_choices.h \
  /mnt/h/matepad-linux/linux/include/linux/ns_common.h \
  /mnt/h/matepad-linux/linux/include/linux/ns/ns_common_types.h \
    $(wildcard include/config/IPC_NS) \
    $(wildcard include/config/NET_NS) \
    $(wildcard include/config/PID_NS) \
    $(wildcard include/config/TIME_NS) \
    $(wildcard include/config/UTS_NS) \
  /mnt/h/matepad-linux/linux/include/linux/ns/nstree_types.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/nsfs.h \
  /mnt/h/matepad-linux/linux/include/linux/nsproxy.h \
  /mnt/h/matepad-linux/linux/include/linux/user_namespace.h \
    $(wildcard include/config/INOTIFY_USER) \
    $(wildcard include/config/FANOTIFY) \
    $(wildcard include/config/BINFMT_MISC) \
    $(wildcard include/config/PERSISTENT_KEYRINGS) \
  /mnt/h/matepad-linux/linux/include/linux/rculist_nulls.h \
  /mnt/h/matepad-linux/linux/include/linux/kernel_stat.h \
    $(wildcard include/config/GENERIC_IRQ_STAT_SNAPSHOT) \
    $(wildcard include/config/HAVE_VIRT_CPU_ACCOUNTING_IDLE) \
  /mnt/h/matepad-linux/linux/include/linux/interrupt.h \
    $(wildcard include/config/IRQ_FORCED_THREADING) \
    $(wildcard include/config/GENERIC_IRQ_PROBE) \
  /mnt/h/matepad-linux/linux/include/linux/irqreturn.h \
  /mnt/h/matepad-linux/linux/include/linux/hardirq.h \
  /mnt/h/matepad-linux/linux/include/linux/context_tracking_state.h \
    $(wildcard include/config/CONTEXT_TRACKING_USER) \
    $(wildcard include/config/CONTEXT_TRACKING) \
    $(wildcard include/config/RCU_DYNTICKS_TORTURE) \
  /mnt/h/matepad-linux/linux/include/linux/ftrace_irq.h \
    $(wildcard include/config/HWLAT_TRACER) \
    $(wildcard include/config/OSNOISE_TRACER) \
  /mnt/h/matepad-linux/linux/include/linux/vtime.h \
    $(wildcard include/config/VIRT_CPU_ACCOUNTING) \
    $(wildcard include/config/IRQ_TIME_ACCOUNTING) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/hardirq.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/irq.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/irq.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/kvm_arm.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/esr.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/hardirq.h \
  /mnt/h/matepad-linux/linux/include/linux/irq.h \
    $(wildcard include/config/GENERIC_IRQ_EFFECTIVE_AFF_MASK) \
    $(wildcard include/config/GENERIC_IRQ_IPI) \
    $(wildcard include/config/IRQ_DOMAIN_HIERARCHY) \
    $(wildcard include/config/DEPRECATED_IRQ_CPU_ONOFFLINE) \
    $(wildcard include/config/GENERIC_IRQ_MIGRATION) \
    $(wildcard include/config/GENERIC_PENDING_IRQ) \
    $(wildcard include/config/HARDIRQS_SW_RESEND) \
    $(wildcard include/config/GENERIC_IRQ_CHIP) \
    $(wildcard include/config/GENERIC_IRQ_MULTI_HANDLER) \
  /mnt/h/matepad-linux/linux/include/linux/irqhandler.h \
  /mnt/h/matepad-linux/linux/include/linux/io.h \
    $(wildcard include/config/HAS_IOPORT_MAP) \
    $(wildcard include/config/STRICT_DEVMEM) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/io.h \
  /mnt/h/matepad-linux/linux/include/linux/pgtable.h \
    $(wildcard include/config/HIGHPTE) \
    $(wildcard include/config/ARCH_HAS_NONLEAF_PMD_YOUNG) \
    $(wildcard include/config/ARCH_HAS_HW_PTE_YOUNG) \
    $(wildcard include/config/GUP_GET_PXX_LOW_HIGH) \
    $(wildcard include/config/ARCH_WANT_PMD_MKWRITE) \
    $(wildcard include/config/HAVE_ARCH_TRANSPARENT_HUGEPAGE_PUD) \
    $(wildcard include/config/MEM_SOFT_DIRTY) \
    $(wildcard include/config/HAVE_ARCH_SOFT_DIRTY) \
    $(wildcard include/config/ARCH_ENABLE_THP_MIGRATION) \
    $(wildcard include/config/HAVE_ARCH_HUGE_VMAP) \
    $(wildcard include/config/X86_ESPFIX64) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/pgtable.h \
    $(wildcard include/config/ARCH_SUPPORTS_PMD_PFNMAP) \
    $(wildcard include/config/PAGE_TABLE_CHECK) \
    $(wildcard include/config/ARM64_CONTPTE) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/proc-fns.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/tlbflush.h \
  /mnt/h/matepad-linux/linux/include/linux/mmu_notifier.h \
  /mnt/h/matepad-linux/linux/include/linux/mmap_lock.h \
  /mnt/h/matepad-linux/linux/include/linux/interval_tree.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/fixmap.h \
    $(wildcard include/config/ACPI_APEI_GHES) \
    $(wildcard include/config/ARM_SDE_INTERFACE) \
  /mnt/h/matepad-linux/linux/include/asm-generic/fixmap.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/por.h \
  /mnt/h/matepad-linux/linux/include/linux/page_table_check.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/pgtable_uffd.h \
    $(wildcard include/config/PTE_MARKER_UFFD_WP) \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/early_ioremap.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/early_ioremap.h \
    $(wildcard include/config/GENERIC_EARLY_IOREMAP) \
  /mnt/h/matepad-linux/linux/include/asm-generic/io.h \
    $(wildcard include/config/GENERIC_IOMAP) \
    $(wildcard include/config/TRACE_MMIO_ACCESS) \
    $(wildcard include/config/HAS_IOPORT) \
    $(wildcard include/config/GENERIC_IOREMAP) \
  /mnt/h/matepad-linux/linux/include/asm-generic/pci_iomap.h \
    $(wildcard include/config/NO_GENERIC_PCI_IOPORT_MAP) \
    $(wildcard include/config/GENERIC_PCI_IOMAP) \
  /mnt/h/matepad-linux/linux/include/linux/logic_pio.h \
    $(wildcard include/config/INDIRECT_PIO) \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/irq_regs.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/irq_regs.h \
  /mnt/h/matepad-linux/linux/include/linux/irqdesc.h \
    $(wildcard include/config/GENERIC_IRQ_DEBUGFS) \
    $(wildcard include/config/SPARSE_IRQ) \
    $(wildcard include/config/IRQ_DOMAIN) \
  /mnt/h/matepad-linux/linux/include/linux/irq_work.h \
    $(wildcard include/config/IRQ_WORK) \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/irq_work.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/hw_irq.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/hw_irq.h \
  /mnt/h/matepad-linux/linux/include/linux/cgroup-defs.h \
    $(wildcard include/config/EXT_SUB_SCHED) \
    $(wildcard include/config/CGROUP_NET_CLASSID) \
    $(wildcard include/config/CGROUP_NET_PRIO) \
  /mnt/h/matepad-linux/linux/include/linux/u64_stats_sync.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/local64.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/local64.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/local.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/local.h \
  /mnt/h/matepad-linux/linux/include/linux/bpf-cgroup-defs.h \
    $(wildcard include/config/BPF_LSM) \
  /mnt/h/matepad-linux/linux/include/linux/psi_types.h \
  /mnt/h/matepad-linux/linux/include/linux/kthread.h \
  /mnt/h/matepad-linux/linux/include/linux/cgroup_subsys.h \
    $(wildcard include/config/CGROUP_DEVICE) \
    $(wildcard include/config/CGROUP_FREEZER) \
    $(wildcard include/config/CGROUP_PERF) \
    $(wildcard include/config/CGROUP_HUGETLB) \
    $(wildcard include/config/CGROUP_PIDS) \
    $(wildcard include/config/CGROUP_RDMA) \
    $(wildcard include/config/CGROUP_MISC) \
    $(wildcard include/config/CGROUP_DMEM) \
    $(wildcard include/config/CGROUP_DEBUG) \
  /mnt/h/matepad-linux/linux/include/linux/cgroup_namespace.h \
  /mnt/h/matepad-linux/linux/include/linux/cgroup_refcnt.h \
  /mnt/h/matepad-linux/linux/include/linux/vm_event_item.h \
    $(wildcard include/config/BALLOON) \
    $(wildcard include/config/BALLOON_MIGRATION) \
    $(wildcard include/config/DEBUG_TLBFLUSH) \
    $(wildcard include/config/PER_VMA_LOCK_STATS) \
  /mnt/h/matepad-linux/linux/include/linux/page_counter.h \
  /mnt/h/matepad-linux/linux/include/linux/vmpressure.h \
  /mnt/h/matepad-linux/linux/include/linux/eventfd.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/eventfd.h \
  /mnt/h/matepad-linux/linux/include/linux/mm.h \
    $(wildcard include/config/HAVE_ARCH_MMAP_RND_BITS) \
    $(wildcard include/config/HAVE_ARCH_MMAP_RND_COMPAT_BITS) \
    $(wildcard include/config/PPC32) \
    $(wildcard include/config/X86_USER_SHADOW_STACK) \
    $(wildcard include/config/RISCV_USER_CFI) \
    $(wildcard include/config/ARCH_HAS_PKEYS) \
    $(wildcard include/config/ARCH_PKEY_BITS) \
    $(wildcard include/config/PARISC) \
    $(wildcard include/config/SPARC64) \
    $(wildcard include/config/HAVE_ARCH_USERFAULTFD_MINOR) \
    $(wildcard include/config/MSEAL_SYSTEM_MAPPINGS) \
    $(wildcard include/config/FIND_NORMAL_PAGE) \
    $(wildcard include/config/SHMEM) \
    $(wildcard include/config/ARCH_HAS_PTE_SPECIAL) \
    $(wildcard include/config/ARCH_SUPPORTS_PUD_PFNMAP) \
    $(wildcard include/config/ASYNC_KERNEL_PGTABLE_FREE) \
    $(wildcard include/config/SPLIT_PTE_PTLOCKS) \
    $(wildcard include/config/DEBUG_VM_RB) \
    $(wildcard include/config/PAGE_POISONING) \
    $(wildcard include/config/INIT_ON_ALLOC_DEFAULT_ON) \
    $(wildcard include/config/INIT_ON_FREE_DEFAULT_ON) \
    $(wildcard include/config/DEBUG_PAGEALLOC) \
    $(wildcard include/config/ARCH_WANT_OPTIMIZE_DAX_VMEMMAP) \
    $(wildcard include/config/HUGETLBFS) \
    $(wildcard include/config/MAPPING_DIRTY_HELPERS) \
    $(wildcard include/config/PAGE_POOL) \
  /mnt/h/matepad-linux/linux/include/linux/pgalloc_tag.h \
  /mnt/h/matepad-linux/linux/include/linux/range.h \
  /mnt/h/matepad-linux/linux/include/linux/page_ext.h \
  /mnt/h/matepad-linux/linux/include/linux/stacktrace.h \
    $(wildcard include/config/ARCH_STACKWALK) \
    $(wildcard include/config/STACKTRACE) \
    $(wildcard include/config/HAVE_RELIABLE_STACKTRACE) \
  /mnt/h/matepad-linux/linux/include/linux/page_ref.h \
    $(wildcard include/config/DEBUG_PAGE_REF) \
  /mnt/h/matepad-linux/linux/include/linux/memremap.h \
    $(wildcard include/config/PCI_P2PDMA) \
  /mnt/h/matepad-linux/linux/include/linux/cacheinfo.h \
    $(wildcard include/config/ARCH_HAS_CPU_CACHE_ALIASING) \
  /mnt/h/matepad-linux/linux/include/linux/cpuhplock.h \
  /mnt/h/matepad-linux/linux/include/linux/iommu-debug-pagealloc.h \
    $(wildcard include/config/IOMMU_DEBUG_PAGEALLOC) \
  /mnt/h/matepad-linux/linux/include/linux/huge_mm.h \
    $(wildcard include/config/PGTABLE_HAS_HUGE_LEAVES) \
    $(wildcard include/config/PERSISTENT_HUGE_ZERO_FOLIO) \
  /mnt/h/matepad-linux/linux/include/linux/vmstat.h \
    $(wildcard include/config/VM_EVENT_COUNTERS) \
  /mnt/h/matepad-linux/linux/include/linux/writeback.h \
  /mnt/h/matepad-linux/linux/include/linux/flex_proportions.h \
  /mnt/h/matepad-linux/linux/include/linux/backing-dev-defs.h \
    $(wildcard include/config/DEBUG_FS) \
  /mnt/h/matepad-linux/linux/include/linux/blk_types.h \
    $(wildcard include/config/FAIL_MAKE_REQUEST) \
    $(wildcard include/config/BLK_CGROUP_IOCOST) \
    $(wildcard include/config/BLK_INLINE_ENCRYPTION) \
    $(wildcard include/config/BLK_DEV_INTEGRITY) \
  /mnt/h/matepad-linux/linux/include/linux/bvec.h \
  /mnt/h/matepad-linux/linux/include/linux/highmem.h \
  /mnt/h/matepad-linux/linux/include/linux/cacheflush.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/cacheflush.h \
  /mnt/h/matepad-linux/linux/include/linux/kgdb.h \
    $(wildcard include/config/HAVE_ARCH_KGDB) \
    $(wildcard include/config/KGDB) \
    $(wildcard include/config/KGDB_HONOUR_BLOCKLIST) \
  /mnt/h/matepad-linux/linux/include/linux/kprobes.h \
    $(wildcard include/config/KRETPROBE_ON_RETHOOK) \
    $(wildcard include/config/OPTPROBES) \
    $(wildcard include/config/KPROBES_ON_FTRACE) \
  /mnt/h/matepad-linux/linux/include/linux/ftrace.h \
    $(wildcard include/config/TRACER_SNAPSHOT) \
    $(wildcard include/config/HAVE_FUNCTION_GRAPH_FREGS) \
    $(wildcard include/config/FUNCTION_TRACER) \
    $(wildcard include/config/HAVE_DYNAMIC_FTRACE_WITH_ARGS) \
    $(wildcard include/config/HAVE_FTRACE_REGS_HAVING_PT_REGS) \
    $(wildcard include/config/HAVE_REGS_AND_STACK_ACCESS_API) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_REGS) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_ARGS) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_DIRECT_CALLS) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_JMP) \
    $(wildcard include/config/STACK_TRACER) \
    $(wildcard include/config/DYNAMIC_FTRACE_WITH_CALL_OPS) \
    $(wildcard include/config/FRAME_POINTER) \
    $(wildcard include/config/FUNCTION_GRAPH_RETVAL) \
    $(wildcard include/config/FTRACE_SYSCALLS) \
  /mnt/h/matepad-linux/linux/include/linux/trace_recursion.h \
    $(wildcard include/config/FTRACE_RECORD_RECURSION) \
    $(wildcard include/config/FTRACE_VALIDATE_RCU_IS_WATCHING) \
  /mnt/h/matepad-linux/linux/include/linux/trace_clock.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/trace_clock.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/trace_clock.h \
  /mnt/h/matepad-linux/linux/include/linux/kallsyms.h \
    $(wildcard include/config/KALLSYMS_ALL) \
  /mnt/h/matepad-linux/linux/include/linux/ptrace.h \
  /mnt/h/matepad-linux/linux/include/linux/pid_namespace.h \
    $(wildcard include/config/MEMFD_CREATE) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/ptrace.h \
  /mnt/h/matepad-linux/linux/include/linux/seccomp.h \
    $(wildcard include/config/HAVE_ARCH_SECCOMP_FILTER) \
    $(wildcard include/config/SECCOMP_FILTER) \
    $(wildcard include/config/CHECKPOINT_RESTORE) \
    $(wildcard include/config/SECCOMP_CACHE_DEBUG) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/seccomp.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/seccomp.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/asm/unistd_compat_32.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/seccomp.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/unistd.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/unistd.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/unistd_64.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/ftrace.h \
  /mnt/h/matepad-linux/linux/include/linux/compat.h \
    $(wildcard include/config/ARCH_HAS_SYSCALL_WRAPPER) \
    $(wildcard include/config/X86_X32_ABI) \
    $(wildcard include/config/COMPAT_OLD_SIGACTION) \
    $(wildcard include/config/ODD_RT_SIGACTION) \
  /mnt/h/matepad-linux/linux/include/linux/sem.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/sem.h \
  /mnt/h/matepad-linux/linux/include/linux/ipc.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/ipc.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/ipcbuf.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/ipcbuf.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/sembuf.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/sembuf.h \
  /mnt/h/matepad-linux/linux/include/linux/socket.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/socket.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/socket.h \
  /mnt/h/matepad-linux/out/kernel-v90-primary/arch/arm64/include/generated/uapi/asm/sockios.h \
  /mnt/h/matepad-linux/linux/include/uapi/asm-generic/sockios.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/sockios.h \
  /mnt/h/matepad-linux/linux/include/linux/uio.h \
    $(wildcard include/config/ARCH_HAS_COPY_MC) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/uio.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/socket.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/if.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/libc-compat.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/hdlc/ioctl.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/aio_abi.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/syscall_wrapper.h \
  /mnt/h/matepad-linux/linux/include/linux/objpool.h \
  /mnt/h/matepad-linux/linux/include/linux/rethook.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/kprobes.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/kprobes.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/kgdb.h \
  /mnt/h/matepad-linux/linux/arch/arm64/include/asm/debug-monitors.h \
  /mnt/h/matepad-linux/linux/include/asm-generic/cacheflush.h \
  /mnt/h/matepad-linux/linux/include/linux/kmsan.h \
  /mnt/h/matepad-linux/linux/include/linux/dma-direction.h \
  /mnt/h/matepad-linux/linux/include/linux/highmem-internal.h \
  /mnt/h/matepad-linux/linux/include/linux/folio_batch.h \
  /mnt/h/matepad-linux/linux/include/linux/bio.h \
    $(wildcard include/config/BLK_DEV_ZONED) \
  /mnt/h/matepad-linux/linux/include/linux/mempool.h \
  /mnt/h/matepad-linux/linux/include/linux/pagemap.h \
  /mnt/h/matepad-linux/linux/include/linux/hugetlb_inline.h \
  /mnt/h/matepad-linux/linux/include/uapi/linux/mempolicy.h \
  /mnt/h/matepad-linux/linux/include/linux/freezer.h \
  /mnt/h/matepad-linux/linux/include/uapi/regulator/regulator.h \
  /mnt/h/matepad-linux/linux/include/linux/rtmutex.h \
    $(wildcard include/config/DEBUG_RT_MUTEXES) \
  /mnt/h/matepad-linux/linux/include/linux/irqdomain.h \
    $(wildcard include/config/IRQ_DOMAIN_NOMAP) \
  /mnt/h/matepad-linux/linux/include/linux/irqdomain_defs.h \
  /mnt/h/matepad-linux/linux/include/linux/of.h \
    $(wildcard include/config/OF_DYNAMIC) \
    $(wildcard include/config/SPARC) \
    $(wildcard include/config/OF_PROMTREE) \
    $(wildcard include/config/OF_KOBJ) \
    $(wildcard include/config/OF_NUMA) \
    $(wildcard include/config/OF_OVERLAY) \
  /mnt/h/matepad-linux/linux/include/uapi/linux/i2c.h \
  /mnt/h/matepad-linux/linux/include/linux/of_address.h \
    $(wildcard include/config/OF_ADDRESS) \

mrr_rt8555.o: $(deps_mrr_rt8555.o)

$(deps_mrr_rt8555.o):
