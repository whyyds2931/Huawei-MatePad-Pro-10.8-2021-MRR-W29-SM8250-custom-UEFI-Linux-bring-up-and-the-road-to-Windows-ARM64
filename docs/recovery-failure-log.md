# MRR-W29 recovery failure record

## 2026-11-14: v64-v68 audio/kernel branch

- **Scope:** recovery and `recovery_vbmeta` FIT only; `boot`, `patch`, userdata,
  and HarmonyOS partitions were not written.
- **Observed behavior:** Linux reached the initramfs shell, then the device
  reset during desktop startup or returned to the U-Boot path. The stable
  framebuffer change did not make the audio-enabled branch reliable.
- **Evidence:** serial captures in `logs/v64-boot-full.txt`,
  `logs/v64-boot-diag.txt`, `logs/v65-final-capture.txt`,
  `logs/serial-stream-v65.txt`, and `logs/serial-stream-v68.txt`.
- **Audio symptom:** AFE `-110`, LPASS vote/clock errors, and no ALSA card.
- **Kernel finding:** the earlier `q6afe` compatibility patch changed failed
  LPASS clock/vote requests into successful returns. A later experimental
  kernel attempted to skip those requests, but it was not accepted as a
  desktop baseline and is abandoned.
- **Decision:** do not reuse the v64-v68 kernel/audio branch for normal boot.
  Return to the validated v61 stable-kernel recovery FIT before further audio
  work.

## 2026-11-15: v69a/v69b q6afe ready/vote diagnostic

- **Scope:** recovery and `recovery_vbmeta` FIT only, same as previous rounds.
  `boot`, `patch`, userdata and HarmonyOS partitions were never written.
- **What was attempted:** a single-variable diagnostic on top of the v57 kernel
  recipe, replacing the five abandoned swallow-error patches (0008-0012, now in
  `patches/deprecated/`) with one new patch, `0013-q6afe-adsp-ready-vote`:
  wait for `q6core_is_adsp_ready()` in `q6afe_probe()`, deliver vote/devote
  rejections to the waiter with the real DSP status, and parse `client_handle`
  from the vote response.
- **v69a** = v69 kernel + v60 audio-disabled DT. **v69b** = v69 kernel + the
  original v57 capture DT binary (byte-identical, not recompiled).
- **Observed:** both variants hit an early boot RCU stall
  (`rcu_preempt detected stalls`, `RCU GP kthread starved`, ~21.5 s, t=5253
  jiffies at 250 Hz). Neither reached the initramfs shell. No serial capture was
  obtained for either run, so the stall stack is not recorded; the evidence is
  the on-screen stall report.
- **Isolation:** v57 kernel + v57 DT (no 0013) booted to the diagnostic shell.
  v69a and v69b differ from that only by 0013, and both fail. `kernel.config`
  between `out/candidate-v57-audio-capture/` and
  `out/candidate-v69-q6afe-ready/` has zero differences, and no files outside
  the v57 recipe were dirty in the kernel tree. 0013 is therefore the only
  variable - but "0013 is the only variable" is not the same as "0013's intent
  was wrong".
- **Root-cause candidate (code defect, not intent):**
  `q6core_is_adsp_ready()` (`sound/soc/qcom/qdsp6/q6core.c:301-321`) loops
  `if (__q6core_is_adsp_ready()) break;` with no `msleep()` and no
  `cond_resched()`. `__q6core_is_adsp_ready()` returns immediately when
  `apr_send_pkt()` fails (ADSP/APR service not up yet), so the loop becomes a
  hard 3 s (`ADSP_STATE_READY_TIMEOUT_MS`) CPU spin per attempt, held under
  `g_core->lock` and repeated on every deferred-probe retry. This is the most
  plausible mechanism for starving the RCU GP kthread at ~21 s.
  The q6core callback path takes no mutex, so a lock inversion is ruled out.
- **Known-good design flaw to avoid next time:** do not use
  "audio kernel + audio-disabled DT" as a stability control. That combination
  (v60 era, and v69a today) always stalls and says nothing about the patch.
- **Decision:** v69 is failed and archived. 0013 moved to
  `patches/deprecated/0013-q6afe-adsp-ready-vote.FAILED.patch` with the reason
  written into the file. The response-handling half of the patch is still
  believed correct; only the probe-time readiness gate must be redesigned
  (event/callback driven, or a yielding loop with a short budget gated on the
  ADSP remoteproc reporting running).
- **Restored:** v61 stable-kernel recovery FIT re-flashed to `recovery` and
  `recovery_vbmeta` on 2026-11-15, hash-verified against
  `out/dualboot-mrr-w29-v61/DUALBOOT-SHA256SUMS`.

## Rollback target

`out/dualboot-mrr-w29-v61/recovery-mrr-w29.img`

SHA256:

`8f90b66975fdb82c572d2847b83195c986af6064250827766a23de7b402c1eb0`

The rollback writes only `recovery` and `recovery_vbmeta`. It uses the stable
kernel/initramfs and audio-disabled DT that previously reached Linux.
