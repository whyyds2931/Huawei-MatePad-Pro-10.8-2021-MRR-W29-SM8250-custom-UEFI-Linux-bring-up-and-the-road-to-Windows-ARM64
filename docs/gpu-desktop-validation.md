# Mesa and desktop validation on MRR-W29

## v23 results (2026-11-11)

All tests in this session used `/run/mrr-desktop`, a RAM-only Alpine 3.22
root, with userdata unmounted. The installed 16 GiB desktop image was not
changed. Mesa is 25.1.9; firmware provenance is recorded in
`gpu-v23-validation.md`.

- `gpu-render-test.c`: 600 alternating triangle frames with center/background
  pixel assertions passed using the explicit MSM render node. Renderer FD650,
  OpenGL ES 3.2, no software renderer fallback.
- The same test through simpledrm card0 and Mesa KMSRO passed 120 frames.
  `MESA_LOADER_DRIVER_OVERRIDE=pl111` selects a generic KMSRO loader entry;
  it does not mean this tablet has PL111 hardware.
- Xorg modesetting + glamor initialized on FD650. The regular desktop user
  obtained direct rendering, `Accelerated: yes`, OpenGL 4.6 / GLES 3.2.
- The user observed persistent window trails. glFinish before dirty updates
  did not fix them. Forcing full-frame dirty updates made trails eventually
  disappear but was slow; neither workaround is a validated final fix.
- A separate KMSRO scanout BO test (`gpu-scanout-test.c`) isolated GPU-to-CPU
  visibility. After each glClear/glFinish, GL readback had the expected color,
  but direct CPU reads of the same scanout BO had tens of thousands of stale
  pixels. All 20 frames failed. This is distinct from failure to render.

Evidence: `out/mesa-userspace/render-result.txt`, `kmsro-result.txt`,
`glamor-check.txt`, `desktop-gpu-check.txt`, `scanout-cache-before.txt`.
The portable test root SHA256 is
`fbb56d04300057894088f572e05cc50e0bcfb893107356ba6e989f695ccfb1a0`.

## v24 cache fix candidate

`0005-drm-simpledrm-mrr-wc-scanout.patch` allocates simpledrm shmem objects
with `map_wc=true` only on `huawei,mrr-w29-va`. The generic allocator and
other platforms are unchanged. The source's default cached CPU mappings are
unsuitable for this non-coherent GPU sharing path without cache maintenance.
This scoped WC experiment avoids cached CPU reads of stale scanout pixels.

`build-simpledrm-wc-test.sh` uses a separate WSL output tree and the exact
v23 configuration (byte comparison enforced). The DTB, initramfs, UEFI and
firmware are copied unchanged from v23. It does not enable the speculative
combined audio profile or mount userdata at boot.

- Kernel SHA256: `7f54b9cc1c3303700cb57ea1efb18dbc7e4705f906be2621a0c531105bc1da89`
- Patch SHA256: `0cc66e05dd4f81850312cca9813a520388fc3f9e7f9ab17266a80b12ced0f336`
- Boot SHA256: `9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a`

Offline payload checks and Fastboot writes passed. Post-boot cache and
desktop results must be recorded below before calling this fix validated.

v24 booted as build #12. Its first scanout run reduced stale pixels to
0–336 per frame but still failed 3/20 frames; a repeat failed 14/20 frames.
Explicit DMA-BUF read synchronization and a 10 ms delay did not eliminate
the remaining failures. It is not a completed fix.

## v25 cache preparation candidate

The generic PRIME mapping helper uses `DMA_ATTR_SKIP_CPU_SYNC`. Shmem's
WC page preparation only handled x86, leaving dirty cached allocation/
zeroing lines on arm64. `0006-drm-shmem-prepare-wc-pages-arm64.patch` calls
`arch_dma_prep_coherent` once per newly acquired WC page on arm64, before
CPU WC mappings and GPU sharing. This follows the architecture's coherent
DMA preparation path; it is not a per-frame whole-cache flush.

v25 includes both patches. Configuration/DTB/initramfs/UEFI remain identical
to v23. Patch SHA256:
`fc1499f221613d16a12809d3fd4982855f1ba00349e7766c08f817f0acfd33b1`.
Kernel SHA256:
`1066811c356055cf438d893d7f3dce44d11131dd1a01549e33a17f206118b5a6`.
Fastboot wrote both images successfully. v25 booted as build #13 and the
original boot readback still matched
`fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53`.

The exact original scanout test binary (SHA256
`7375a7956cbefeb4b06cbf09f6e504c52e8544b413923b5633ba3803c23fe7f8`)
passed all 20 frames with zero stale pixels. Five more fresh buffer
allocations also passed all 20 frames each. The 600-frame shader test passed.
This comparison did not enable the optional DMA-BUF sync or delay modes.

Xorg now uses normal damage updates, with neither the LD_PRELOAD sync shim
nor forced full-frame copies. Glamor and the regular user's GLX report FD650
hardware acceleration. CPU policies were changed at runtime from powersave
to schedutil while retaining all existing frequency limits. Battery temperature
was 29.0 C at the recorded desktop check. This is not suspend/charging or
long-term thermal validation.

Evidence is in `out/candidate-v25-gpu-wc/`: `boot-state.txt`,
`render-and-cache-result.txt`, `cache-repeat-five.txt`, `desktop-verified.txt`,
and `flash.log`. User confirmation of the new visible desktop is pending.

### Subsequent visible testing: not yet usable

The user reported trails that disappear later and sluggish movement; photos
show multiple old window borders. The original 256x256 tests were insufficient
to validate actual window sizes. The Xorg-only glFinish shim still did not fix
the trails. Enabling Xfce composition affected windows differently and was
reverted. GPU faults were first observed during this investigation, but the
saved core identifies glxgears before compositor enable, so causality must not
be assigned to the compositor. Disabling tiling/UBWC and using sysmem introduced
visible regular stripes; those debug flags were removed.

The captured core records a CCU translation fault at `0x101512e80` beyond
the BO `[0x10122f000, 0x101512000)` (3026944 bytes). A 1000x750 window's
KMSRO buffer has pitch 4032 and insufficient bottom padding for A6xx's 16x4
GMEM transfers. Mesa 25.1.9 `freedreno_resource.c` only aligns width in this
KMSRO path, while `fd6_layout.c` explicitly requires the final height aligned
to 4 to avoid over-fetch. The diagnostic `kmsro-align-test.c` intercepts
CREATE_DUMB on simpledrm to align allocation height to 4, retaining visible
height and real returned pitch/size. This is a temporary user-space experiment,
not the final Mesa integration. The first drmIoctl hook did not intercept
libdrm's internal call; the ioctl hook does. Libraries must be mode 0644 for
the desktop user (initial 0600 uploads prevented client loading).

1000x750 GPU-to-CPU clear/readback with the active alignment shim passed
20 frames, 750000 pixels each. Logs confirm 1008x750 allocation padded to
752 rows, pitch 4032, size 3035136. Actual window testing remains underway.
Evidence: `gpu-core.txt`, `compositor-fault-dmesg.txt`,
`odd-size-aligned-test.txt`, `align3-start.txt` in the v25 directory.

With the actual ioctl shim loaded in the regular user's process (verified
in `/proc/<pid>/maps`), fault count stayed at 777 across the visible gears
run and the offscreen XCopyArea test. Earlier failed trials account for that
cumulative count; it must not be reported as a fault-free entire boot.
`x11-copy-test.c` tests a 1001x751 pixmap with 32 overlapping copies in all
directions, checking every pixel after each copy; all passed. The Mesa source
fix is prepared separately at `patches/mesa/0001-freedreno-a6xx-kmsro-pad-height.patch`
and must not be applied to the kernel. It has not yet replaced installed Mesa.

## v26 simpledrm damage candidate (2026-11-11)

The remaining visible issue is stale window borders during Xorg damage updates,
while the RAM-only fbdev desktop remains stable. `0007-drm-sysfb-mrr-preserve-
previous-damage.patch` keeps one previous damage rectangle in the sysfb device
and replays it from the shadow framebuffer on the next update, scoped to the
`huawei,mrr-w29-va` compatible. It avoids the full-frame copy used by the
earlier diagnostic workaround. The v26 Image SHA256 is
`1a12c6cb369cf0f43cedd0ab0b5d5afd832690ef91083f1b70bded044df007c9`; the
offline patch image SHA256 is `563aa24e2d114b375fa81297b435a29eef47f71a62efec0072b1d06531813bef`.
Before flashing, the omitted v25 SimpleInit configuration was restored, including msm.separate_gpu_kms=1. The complete payload validator passed. Fastboot wrote patch and boot successfully, and build #14 booted with USB serial and both DRM devices. The previous-damage replay is an experiment: missing old-window damage has not been proven by a captured damage trace. Visual validation is pending.

## Remaining scope

The current desktop is still RAM-only, and the diagnostic flash pair boots the
diagnostic initramfs. Installing Mesa into the persistent desktop and enabling
its automatic startup is a separate step. Permanent UEFI dual boot, audio,
native panel scanout, suspend and charging control remain unfinished. Reported
GL API versions are Mesa capabilities, not graphics conformance certification.

v26 runtime: build #14 passed the 600-frame GLES test and the aligned
1000x750 GPU/CPU visibility test (zero mismatches in all 20 frames).
RAM-only Xorg started with glamor on FD650 and the allocation alignment shim.
The gears window runs for 600 seconds. No GPU fault/Oops was present in the
initial desktop check. Xorg still reports its absent default kbd module;
this is separate from the configured touchscreen. User visual result pending.
Evidence: candidate-v26-dirtyfb/{flash.log,boot-state.txt,render-test.txt,
cache-test.txt,desktop-start.txt,desktop-check.txt}.

User result for v26: no improvement, trails remain. GPU desktop is NOT
validated for delivery. Display investigation paused at the user's request;
runtime desktop returned to fbdev. Previous-damage replay did not establish
or resolve the root cause and must not be described as a confirmed fix.
