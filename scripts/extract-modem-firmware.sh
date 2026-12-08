#!/usr/bin/env bash
set -euo pipefail

# Extract Qualcomm remoteproc firmware from the MRR-W29 modem FAT image.
# This is read-only: mcopy only reads the supplied image.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODEM_IMG="${1:-}"
DEST="${2:-$ROOT/out/firmware/qcom/sm8250/huawei/mrr-w29}"

if [[ -z "$MODEM_IMG" || ! -f "$MODEM_IMG" ]]; then
  echo "usage: $0 MODEM_IMG [DESTINATION]" >&2
  exit 2
fi
command -v mcopy >/dev/null || { echo "error: mcopy (mtools) is required" >&2; exit 1; }

mkdir -p "$DEST"
for name in adsp cdsp slpi venus; do
  mcopy -n -i "$MODEM_IMG" "::/image/$name.mdt" "$DEST/$name.mdt"
  # mtools expands the wildcard inside the FAT image, avoiding host-side
  # filename matching and preserving every segment present in the MDT.
  mcopy -n -i "$MODEM_IMG" "::/image/$name.b*" "$DEST/"
done

sha256sum "$MODEM_IMG" > "$DEST/SOURCE_MODEM_SHA256"
sha256sum "$DEST"/*.mdt "$DEST"/*.b?? > "$DEST/SHA256SUMS"
printf '%s\n' "Extracted MRR-W29 modem remoteproc bundles: adsp/cdsp/slpi/venus (.mdt + segments)." \
  > "$DEST/README.extracted"
echo "firmware extracted to $DEST"
