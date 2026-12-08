// SPDX-License-Identifier: BSD-2-Clause-Patent
// MRR Linux sm8250.dtsi + spmi-pmic-arb.c v5 observer path (EE0).
// PM8150: PON RT_STS 0x0810, GPIO6 RT_STS 0xc510. No PMIC writes.
typedef UINT32 (*MRR_REG_READ)(UINTN Address);
typedef VOID (*MRR_REG_WRITE)(UINTN Address, UINT32 Value);
typedef VOID (*MRR_DELAY)(UINTN Us);
typedef struct {
  MRR_REG_READ Read;
  MRR_REG_WRITE Write;
  MRR_DELAY Delay;
  UINT32 Offset[2];
  BOOLEAN Dead[2];
  BOOLEAN Ready;
} MRR_SPMI_KEYS;

STATIC BOOLEAN MrrSpmiPrepare (MRR_SPMI_KEYS *Io) {
  const UINTN Core = 0x0c440000, Owners = 0x0c40a000;
  const UINT32 Ppid[2] = {0x08, 0xc5}; // SID0/PON0800, SID0/GPIO6c500
  UINT32 Version = Io->Read (Core);
  UINT32 Count = Io->Read (Core + 4) & 0x7ff;
  Io->Ready = FALSE;
  if (Version < 0x50000000 || Version >= 0x60000000 || !Count || Count > 512) return FALSE;
  for (UINTN Key = 0; Key < 2; ++Key) {
    Io->Offset[Key] = MAX_UINT32;
    Io->Dead[Key] = FALSE;
    for (UINT32 Apid = 0; Apid < Count; ++Apid) {
      if (((Io->Read (Core + 0x900 + 4 * Apid) >> 8) & 0xfff) != Ppid[Key]) continue;
      if (Io->Offset[Key] == MAX_UINT32) Io->Offset[Key] = 0x80 * Apid;
      if ((Io->Read (Owners + 0x700 + 4 * Apid) & 7) == 0) {
        Io->Offset[Key] = 0x80 * Apid;
        break;
      }
    }
    if (Io->Offset[Key] != MAX_UINT32) Io->Ready = TRUE;
  }
  return Io->Ready;
}

STATIC EFI_STATUS MrrSpmiReadKey (MRR_SPMI_KEYS *Io, UINTN Key, UINT8 *Value) {
  if (!Io->Ready || Key > 1 || Io->Offset[Key] == MAX_UINT32 || Io->Dead[Key]) return EFI_NOT_READY;
  UINTN Channel = 0x0e600000 + Io->Offset[Key];
  // EXT_READL, byte offset0x10, one byte. Only observer CMD changes.
  Io->Write (Channel, (1u << 27) | (0x10u << 4));
  for (UINTN Poll = 0; Poll < 200; ++Poll) {
    UINT32 Status = Io->Read (Channel + 8);
    if (Status & 1) {
      if (Status & 14) return EFI_DEVICE_ERROR;
      *Value = (UINT8)Io->Read (Channel + 0x18);
      return EFI_SUCCESS;
    }
    Io->Delay (1);
  }
  // Do not overwrite a timed-out command that may still be in flight.
  Io->Dead[Key] = TRUE;
  return EFI_TIMEOUT;
}
