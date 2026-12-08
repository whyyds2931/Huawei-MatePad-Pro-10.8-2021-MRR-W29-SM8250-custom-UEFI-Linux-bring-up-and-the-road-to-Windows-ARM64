/** @file
  MRR-W29 PM8150 keys, synchronously sampled by SimpleTextIn consumers.
  SPDX-License-Identifier: BSD-2-Clause-Patent
  Read-only ABI prefixes: see docs/uefi-menu-validation.md.
  No PMIC configuration writes or dependence on timer event dispatch.
**/
#include <Uefi.h>
#include <Guid/ConsoleInDevice.h>
#include <Library/BaseMemoryLib.h>
#include <Library/DebugLib.h>
#include <Library/MemoryAllocationLib.h>
#include <Library/UefiBootServicesTableLib.h>
#include <Protocol/DevicePath.h>
#include <Protocol/SimpleTextIn.h>
#include <Protocol/SimpleTextInEx.h>

typedef EFI_STATUS (EFIAPI *MRR_GPIO_IRQ)(UINT32, UINT32, UINT32, BOOLEAN *);
typedef EFI_STATUS (EFIAPI *MRR_PON_RT)(UINT32, UINT32, BOOLEAN *);
typedef struct {
  UINT64 Revision;
  VOID *Unused[6]; // DigitalInput/Output, GetStatus, IRQ enable/clear/trigger
  MRR_GPIO_IRQ IrqStatus;
} MRR_GPIO_PREFIX;
typedef struct {
  UINT64 Revision;
  VOID *Unused[2]; // GetPonPblStatus, SetPonTrigger
  MRR_PON_RT GetPonRtStatus;
} MRR_PON_PREFIX;
STATIC_ASSERT (OFFSET_OF (MRR_GPIO_PREFIX, IrqStatus) == 56, "GPIO ABI");
STATIC_ASSERT (OFFSET_OF (MRR_PON_PREFIX, GetPonRtStatus) == 24, "PON ABI");

STATIC EFI_GUID mGpioGuid = {0x9ae91844,0xef7d,0x49ca,{0x90,0x34,0x08,0x22,0xfb,0x1a,0x5d,0x93}};
STATIC EFI_GUID mPonGuid = {0x9ba45b66,0xefa4,0x441c,{0xa3,0xe4,0xed,0x22,0x24,0x78,0x6b,0xe2}};
STATIC MRR_GPIO_PREFIX *mGpio;
STATIC MRR_PON_PREFIX *mPon;
STATIC UINT8 mPrevious;
STATIC UINT8 mPending;
STATIC BOOLEAN mSampled;
STATIC EFI_EVENT mWait;
#ifdef MRR_PRELOAD_UPDATE
#include "MrrButtonsSpmi.h"
STATIC UINT32 ReadReg (UINTN Address) {
  UINT32 Value = *(volatile UINT32 *)Address;
  __asm__ volatile ("dsb sy" ::: "memory");
  return Value;
}
STATIC VOID WriteReg (UINTN Address, UINT32 Value) {
  *(volatile UINT32 *)Address = Value;
  __asm__ volatile ("dsb sy" ::: "memory");
}
STATIC VOID DelayUs (UINTN Us) { gBS->Stall (Us); }
STATIC MRR_SPMI_KEYS mSpmi = {ReadReg, WriteReg, DelayUs, {MAX_UINT32, MAX_UINT32}, {FALSE, FALSE}, FALSE};
// DisconnectController leaves the old DevicePath installed. UEFI rejects a
// duplicate path even on a different handle (CoreInstallMultipleProtocolInterfaces).
STATIC EFI_GUID mFirmwarePathGuid = {0x7d9a1c4e,0x3b52,0x4f0d,{0x9a,0x61,0x2c,0x8e,0x44,0x17,0xa3,0xd8}};
#endif

#pragma pack(1)
STATIC struct {
  VENDOR_DEVICE_PATH Vendor;
  EFI_DEVICE_PATH_PROTOCOL End;
} mPath = {
  {{HARDWARE_DEVICE_PATH, HW_VENDOR_DP, {sizeof(VENDOR_DEVICE_PATH), 0}},
#ifdef MRR_PRELOAD_UPDATE
   {0x7d9a1c4e,0x3b52,0x4f0d,{0x9a,0x61,0x2c,0x8e,0x44,0x17,0xa3,0xd9}}},
#else
   {0x7d9a1c4e,0x3b52,0x4f0d,{0x9a,0x61,0x2c,0x8e,0x44,0x17,0xa3,0xd8}}},
#endif
  {END_DEVICE_PATH_TYPE, END_ENTIRE_DEVICE_PATH_SUBTYPE, {sizeof(EFI_DEVICE_PATH_PROTOCOL), 0}}
};
#pragma pack()

STATIC VOID Sample (VOID) {
  BOOLEAN Value;
  UINT8 Now = 0;
  UINT8 Valid = 0;
#ifdef MRR_PRELOAD_UPDATE
  UINT8 Raw;
  if (!EFI_ERROR (MrrSpmiReadKey (&mSpmi, 0, &Raw))) {
    Valid |= 6;
    if (Raw & 1) Now |= 4; // pm8941-pwrkey.c KPDPWR RT bit0
    if (Raw & 2) Now |= 2; // RESIN RT bit1
  }
  if (!EFI_ERROR (MrrSpmiReadKey (&mSpmi, 1, &Raw))) {
    Valid |= 1;
    if (!(Raw & 1)) Now |= 1; // pinctrl-spmi-gpio.c RT_STS, active low
  }
#endif
  if (mGpio == NULL) gBS->LocateProtocol (&mGpioGuid, NULL, (VOID **)&mGpio);
  if (mPon == NULL) gBS->LocateProtocol (&mPonGuid, NULL, (VOID **)&mPon);
  // RT status selector is zero.
  // Public EFIPmicGpio.h starts EFI_PM_GPIO_1 at zero: GPIO6 is enum5.
  // The preload uses the board's register route above, so it does not depend
  // on an unavailable or differently versioned vendor GPIO protocol.
  if (!(Valid & 1) && mGpio != NULL && mGpio->IrqStatus != NULL) {
    Value = TRUE;
    if (!EFI_ERROR (mGpio->IrqStatus (0, 5, 0, &Value))) {
      Valid |= 1;
      if (!Value) Now |= 1;
    }
  }
  if (!(Valid & 6) && mPon != NULL && mPon->GetPonRtStatus != NULL) {
    Value = FALSE;
    if (!EFI_ERROR (mPon->GetPonRtStatus (0, 1, &Value))) {
      Valid |= 2;
      if (Value) Now |= 2;
    }
    Value = FALSE;
    if (!EFI_ERROR (mPon->GetPonRtStatus (0, 0, &Value))) {
      Valid |= 4;
      if (Value) Now |= 4;
    }
  }
  // Failed samples cannot manufacture a release/press pair.
  Now |= mPrevious & ~Valid;
  if (mSampled) mPending |= Now & ~mPrevious;
  else if (Valid != 0) mSampled = TRUE;
  mPrevious = Now;
}

STATIC EFI_STATUS EFIAPI Reset (EFI_SIMPLE_TEXT_INPUT_PROTOCOL *This, BOOLEAN Extended) {
  mPending = 0;
  mSampled = FALSE;
  Sample ();
  return EFI_SUCCESS;
}

STATIC EFI_STATUS EFIAPI ReadKey (EFI_SIMPLE_TEXT_INPUT_PROTOCOL *This, EFI_INPUT_KEY *Key) {
  EFI_TPL OldTpl;
  UINT8 Bit;
  if (Key == NULL) return EFI_INVALID_PARAMETER;
  OldTpl = gBS->RaiseTPL (TPL_CALLBACK);
  Sample ();
  if (mPending == 0) {
    gBS->RestoreTPL (OldTpl);
    return EFI_NOT_READY;
  }
  ZeroMem (Key, sizeof (*Key));
  if (mPending & 4) {
    Bit = 4;
    Key->ScanCode = SCAN_SUSPEND;
    Key->UnicodeChar = CHAR_CARRIAGE_RETURN;
  } else if (mPending & 2) {
    Bit = 2;
    Key->ScanCode = SCAN_DOWN;
  } else {
    Bit = 1;
    Key->ScanCode = SCAN_UP;
  }
  mPending &= ~Bit;
  gBS->RestoreTPL (OldTpl);
  return EFI_SUCCESS;
}

STATIC VOID EFIAPI WaitKey (EFI_EVENT Event, VOID *Context) {
  Sample ();
  if (mPending != 0) gBS->SignalEvent (Event);
}

/* Tag the handle as a console-in device ourselves: this platform keeps UEFI
   variables in RAM only, so ConPlatformDxe never finds the path in ConIn on a
   first boot and ConSplitter would otherwise leave our buttons out of ConIn. */
/* Lazy ConIn is enabled on this platform: BDS never connects ConIn devices
   at boot, and its first-keystroke callback only connects paths listed in
   the (RAM-only, empty) ConIn variable.  Connect ourselves so ConSplitter
   actually adopts this handle, and retry when the callback fires. */
STATIC EFI_GUID mConnectConInEventGuid = {0xdb4e8151,0x57ed,0x4bed,{0x88,0x33,0x67,0x51,0xb5,0xd1,0xa8,0xd7}};
/* BDS connects boot options after ReadyToBoot, so one more connect there
   covers the case where ConSplitter was dispatched after this driver. */
STATIC EFI_GUID mReadyToBootGuid = {0x13fa7698,0xc831,0x49c7,{0x87,0xea,0x8f,0x43,0xfc,0xc2,0x51,0x96}};
STATIC EFI_EVENT mConnectEvent;
STATIC EFI_EVENT mReadyEvent;
STATIC EFI_SIMPLE_TEXT_INPUT_PROTOCOL mInput = {Reset, ReadKey, NULL};

STATIC VOID EFIAPI ConnectConIn (EFI_EVENT Event, VOID *Context) {
  gBS->ConnectController ((EFI_HANDLE)Context, NULL, NULL, TRUE);
}

EFI_STATUS EFIAPI MrrButtonsDxeEntryPoint (EFI_HANDLE ImageHandle, EFI_SYSTEM_TABLE *SystemTable) {
  EFI_STATUS Status;
#ifdef MRR_PRELOAD_UPDATE
  // The platform AOSS MMIO mapping covers these three windows. Use the same
  // v5 observer that r31 XNU verified for PON; GPIO is the Linux board route.
  MrrSpmiPrepare (&mSpmi);
#endif
  Sample ();
#ifdef MRR_PRELOAD_UPDATE
  // This payload driver supersedes the exact MRR firmware keypad, if present.
  // Detach its console consumer so the same physical press is not delivered twice.
  // Other keyboards and device paths remain connected.
  EFI_HANDLE *Handles = NULL;
  UINTN Count = 0;
  if (mGpio == NULL && mPon == NULL && !mSpmi.Ready) return EFI_NOT_FOUND;
  Status = gBS->LocateHandleBuffer (ByProtocol, &gEfiDevicePathProtocolGuid, NULL, &Count, &Handles);
  if (!EFI_ERROR (Status)) {
    for (UINTN Index = 0; Index < Count; ++Index) {
      EFI_DEVICE_PATH_PROTOCOL *Path = NULL;
      if (Handles[Index] == ImageHandle ||
          EFI_ERROR (gBS->HandleProtocol (Handles[Index], &gEfiDevicePathProtocolGuid, (VOID **)&Path)) ||
          Path == NULL || Path->Type != HARDWARE_DEVICE_PATH || Path->SubType != HW_VENDOR_DP ||
          Path->Length[0] != sizeof (VENDOR_DEVICE_PATH) || Path->Length[1] != 0 ||
          CompareMem (&((VENDOR_DEVICE_PATH *)Path)->Guid, &mFirmwarePathGuid, sizeof (EFI_GUID)) != 0) continue;
      Status = gBS->DisconnectController (Handles[Index], NULL, NULL);
      if (EFI_ERROR (Status) && Status != EFI_NOT_STARTED) {
        FreePool (Handles);
        return Status;
      }
    }
    FreePool (Handles);
  }
#endif
  DEBUG ((DEBUG_ERROR, "MRR keys: GPIO=%p PON=%p initial=%u\n", mGpio, mPon, mPrevious));
  Status = gBS->CreateEvent (EVT_NOTIFY_WAIT, TPL_CALLBACK, WaitKey, NULL, &mWait);
  if (EFI_ERROR (Status)) return Status;
  mInput.WaitForKey = mWait;
  Status = gBS->InstallMultipleProtocolInterfaces (
    &ImageHandle, &gEfiSimpleTextInProtocolGuid, &mInput,
    &gEfiDevicePathProtocolGuid, &mPath,
    &gEfiConsoleInDeviceGuid, NULL, NULL);
  if (EFI_ERROR (Status)) {
    gBS->CloseEvent (mWait);
    return Status;
  }
  Status = gBS->ConnectController (ImageHandle, NULL, NULL, TRUE);
  DEBUG ((DEBUG_ERROR, "MRR keys: connect=%r\n", Status));
  gBS->CreateEventEx (EVT_NOTIFY_SIGNAL, TPL_CALLBACK, ConnectConIn, ImageHandle, &mConnectConInEventGuid, &mConnectEvent);
  gBS->CreateEventEx (EVT_NOTIFY_SIGNAL, TPL_CALLBACK, ConnectConIn, ImageHandle, &mReadyToBootGuid, &mReadyEvent);
  return EFI_SUCCESS;
}
