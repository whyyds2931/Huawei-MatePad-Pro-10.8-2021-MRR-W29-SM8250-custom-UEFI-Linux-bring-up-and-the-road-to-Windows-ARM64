#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
for patch in "$ROOT"/patches/*.patch; do
  [[ -f "$patch" ]] || continue
  # The shared kernel checkout may carry the same TDM-group implementation
  # from the later A2DP/audio patch set with different surrounding context.
  # Treat that semantic equivalent as already applied instead of aborting an
  # otherwise incremental build on a textual patch mismatch.
  if [[ "$(basename "$patch")" == "q6afe-tdm-group.patch" ]] && \
     grep -q 'q6afe_tdm_group_enable' "$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c"; then
    echo "==> already applied (equivalent TDM group code): $(basename "$patch")"
    continue
  fi
  if [[ "$(basename "$patch")" == "0015-q6afe-vote-response.patch" ]] && \
     grep -q 'afe->vote_result' "$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c"; then
    echo "==> already applied (equivalent vote response code): $(basename "$patch")"
    continue
  fi
  if [[ "${SKIP_MRR_AUDIO_TIMEOUT_PATCHES:-0}" == "1" ]]; then
    case "$(basename "$patch")" in
      0008-q6afe-mrr-lpass-vote.patch|0009-q6afe-mrr-param-timeout.patch|\
      0010-q6afe-mrr-port-timeout.patch|0011-q6afe-mrr-start-timeout.patch)
        # A previous candidate may have left this patch applied in the shared
        # kernel checkout.  Merely skipping it would silently retain the
        # unsafe behaviour and make the next candidate's diagnostics false.
        if git -C "$KERNEL_SRC" apply --reverse --check "$patch" 2>/dev/null; then
          git -C "$KERNEL_SRC" apply --reverse "$patch"
          echo "==> removed unsafe audio compatibility patch: $(basename "$patch")"
        else
          echo "==> skipped unsafe audio compatibility patch: $(basename "$patch")"
        fi
        continue
        ;;
    esac
  fi
  if git -C "$KERNEL_SRC" apply --reverse --check "$patch" 2>/dev/null; then
    echo "==> already applied: $(basename "$patch")"
  elif git -C "$KERNEL_SRC" apply --check "$patch"; then
    git -C "$KERNEL_SRC" apply "$patch"
  else
    echo "error: patch conflicts with kernel source: $patch" >&2
    exit 1
  fi
done
