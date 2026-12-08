/**
  Explicit MRR-W29 HarmonyOS menu action.

  SimpleInit cannot boot Huawei's Android kernel directly: the Huawei/Qualcomm
  ABL must perform the vendor handoff.  This application is therefore only
  launched by the visible "HarmonyOS" menu item.  It copies the verified
  stockboot.img from the patch ESP back to the GPT partition named `boot`,
  verifies every block, and then resets so ABL starts HarmonyOS normally.

  It is deliberately not an event-driven or automatic driver.  No boot write
  occurs unless the user selects this entry.
**/
#include <Uefi.h>
#include <Guid/FileInfo.h>
#include <Library/BaseMemoryLib.h>
#include <Library/MemoryAllocationLib.h>
#include <Library/UefiApplicationEntryPoint.h>
#include <Library/UefiBootServicesTableLib.h>
#include <Library/UefiLib.h>
#include <Library/UefiRuntimeServicesTableLib.h>
#include <Protocol/BlockIo.h>
#include <Protocol/PartitionInfo.h>
#include <Protocol/SimpleFileSystem.h>

#define STOCK_BYTES  (96ULL * 1024ULL * 1024ULL)
#define COPY_BYTES   (1024ULL * 1024ULL)

// UFS BlockIo implementations may require IoAlign to be at least a page.
// Keep the streaming buffers statically aligned; this also avoids a large
// pool allocation in the small SimpleInit launch environment.
STATIC UINT8 mSourceBuffer[COPY_BYTES] __attribute__ ((aligned (4096)));
STATIC UINT8 mReadbackBuffer[COPY_BYTES] __attribute__ ((aligned (4096)));

STATIC EFI_STATUS
FindBoot (
  OUT EFI_BLOCK_IO_PROTOCOL **Out
  )
{
  EFI_STATUS Status;
  EFI_HANDLE *Handles;
  UINTN Count;
  UINTN Index;
  EFI_BLOCK_IO_PROTOCOL *Block;
  EFI_PARTITION_INFO_PROTOCOL *Info;

  if (Out == NULL) return EFI_INVALID_PARAMETER;
  *Out = NULL;
  Handles = NULL;
  Status = gBS->LocateHandleBuffer (ByProtocol, &gEfiBlockIoProtocolGuid,
                                    NULL, &Count, &Handles);
  if (EFI_ERROR (Status)) return Status;
  Status = EFI_NOT_FOUND;
  for (Index = 0; Index < Count; ++Index) {
    Block = NULL;
    Info = NULL;
    if (EFI_ERROR (gBS->HandleProtocol (Handles[Index],
                                       &gEfiBlockIoProtocolGuid,
                                       (VOID **)&Block))) continue;
    if (Block == NULL || Block->Media == NULL ||
        !Block->Media->LogicalPartition) continue;
    if (EFI_ERROR (gBS->HandleProtocol (Handles[Index],
                                       &gEfiPartitionInfoProtocolGuid,
                                       (VOID **)&Info))) continue;
    if (Info == NULL || Info->Type != PARTITION_TYPE_GPT) continue;
    if (StrCmp (Info->Info.Gpt.PartitionName, L"boot") != 0) continue;
    if (Block->Media->BlockSize == 0 ||
        (STOCK_BYTES % Block->Media->BlockSize) != 0) {
      Status = EFI_BAD_BUFFER_SIZE;
      continue;
    }
    if (Block->Media->LastBlock + 1 <
        (STOCK_BYTES / Block->Media->BlockSize)) {
      Status = EFI_VOLUME_CORRUPTED;
      continue;
    }
    *Out = Block;
    Status = EFI_SUCCESS;
    break;
  }
  if (Handles != NULL) FreePool (Handles);
  return Status;
}

STATIC EFI_STATUS
OpenStock (
  OUT EFI_FILE_PROTOCOL **Out
  )
{
  EFI_STATUS Status;
  EFI_HANDLE *Handles;
  UINTN Count;
  UINTN Index;
  EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *Fs;
  EFI_FILE_PROTOCOL *Root;
  EFI_FILE_PROTOCOL *File;
  EFI_FILE_INFO *Info;
  UINTN InfoSize;

  if (Out == NULL) return EFI_INVALID_PARAMETER;
  *Out = NULL;
  Handles = NULL;
  Status = gBS->LocateHandleBuffer (ByProtocol,
                                    &gEfiSimpleFileSystemProtocolGuid,
                                    NULL, &Count, &Handles);
  if (EFI_ERROR (Status)) return Status;
  Status = EFI_NOT_FOUND;
  for (Index = 0; Index < Count; ++Index) {
    Fs = NULL;
    Root = NULL;
    File = NULL;
    if (EFI_ERROR (gBS->HandleProtocol (Handles[Index],
                                       &gEfiSimpleFileSystemProtocolGuid,
                                       (VOID **)&Fs))) continue;
    if (Fs == NULL || EFI_ERROR (Fs->OpenVolume (Fs, &Root))) continue;
    if (EFI_ERROR (Root->Open (Root, &File, L"\\stockboot.img",
                               EFI_FILE_MODE_READ, 0))) {
      Root->Close (Root);
      continue;
    }
    InfoSize = 0;
    Status = File->GetInfo (File, &gEfiFileInfoGuid, &InfoSize, NULL);
    if (Status != EFI_BUFFER_TOO_SMALL) {
      File->Close (File); Root->Close (Root); continue;
    }
    Info = AllocatePool (InfoSize);
    if (Info == NULL || EFI_ERROR (File->GetInfo (File, &gEfiFileInfoGuid,
                                                   &InfoSize, Info))) {
      if (Info != NULL) FreePool (Info);
      File->Close (File); Root->Close (Root); continue;
    }
    if (Info->FileSize != STOCK_BYTES) {
      FreePool (Info); File->Close (File); Root->Close (Root); continue;
    }
    FreePool (Info);
    *Out = File;
    // Keep the volume root open while the returned file is being streamed.
    // The reset below tears down the handle; closing it here is not required
    // and some filesystem drivers invalidate child handles on root close.
    Status = EFI_SUCCESS;
    break;
  }
  if (Handles != NULL) FreePool (Handles);
  return Status;
}

EFI_STATUS EFIAPI
MrrHarmonyAppEntryPoint (
  IN EFI_HANDLE ImageHandle,
  IN EFI_SYSTEM_TABLE *SystemTable
  )
{
  EFI_STATUS Status;
  EFI_FILE_PROTOCOL *Stock;
  EFI_BLOCK_IO_PROTOCOL *Boot;
  UINT64 Offset;
  UINTN ThisBytes;
  UINTN ReadSize;
  UINT64 Lba;
  UINT8 Magic[8];

  (VOID)ImageHandle;
  (VOID)SystemTable;
  Stock = NULL;
  Boot = NULL;
  Print (L"\nMRR-W29: preparing HarmonyOS through Huawei ABL...\n");

  Status = OpenStock (&Stock);
  if (EFI_ERROR (Status)) {
    Print (L"HarmonyOS: stockboot.img not found or wrong size (%r)\n", Status);
    return Status;
  }
  Status = FindBoot (&Boot);
  if (EFI_ERROR (Status)) {
    Print (L"HarmonyOS: GPT boot partition not found (%r)\n", Status);
    Stock->Close (Stock);
    return Status;
  }

  ReadSize = sizeof (Magic);
  Status = Stock->Read (Stock, &ReadSize, Magic);
  if (EFI_ERROR (Status) || ReadSize != sizeof (Magic) ||
      CompareMem (Magic, "ANDROID!", sizeof (Magic)) != 0) {
    Print (L"HarmonyOS: stockboot.img is not an Android boot image\n");
    Stock->Close (Stock);
    return EFI_COMPROMISED_DATA;
  }
  Status = Stock->SetPosition (Stock, 0);
  if (EFI_ERROR (Status)) {
    Stock->Close (Stock);
    return Status;
  }
  ThisBytes = 0;
  for (Offset = 0; Offset < STOCK_BYTES; Offset += ThisBytes) {
    ThisBytes = (UINTN)((STOCK_BYTES - Offset) > COPY_BYTES ?
                        COPY_BYTES : (STOCK_BYTES - Offset));
    ReadSize = ThisBytes;
    Status = Stock->Read (Stock, &ReadSize, mSourceBuffer);
    if (EFI_ERROR (Status) || ReadSize != ThisBytes) break;
    Lba = Offset / Boot->Media->BlockSize;
    Status = Boot->WriteBlocks (Boot, Boot->Media->MediaId, Lba,
                                ThisBytes, mSourceBuffer);
    if (EFI_ERROR (Status)) break;
    Status = Boot->FlushBlocks (Boot);
    if (EFI_ERROR (Status)) break;
    Status = Boot->ReadBlocks (Boot, Boot->Media->MediaId, Lba,
                               ThisBytes, mReadbackBuffer);
    if (EFI_ERROR (Status) || CompareMem (mSourceBuffer, mReadbackBuffer, ThisBytes) != 0) {
      Status = EFI_CRC_ERROR;
      break;
    }
    Print (L"\rHarmonyOS boot restore: %u%%", (UINT32)(((Offset + ThisBytes) * 100) / STOCK_BYTES));
  }
  Stock->Close (Stock);
  if (EFI_ERROR (Status)) {
    Print (L"\nHarmonyOS: boot restore failed (%r); no reset performed\n", Status);
    return Status;
  }
  Print (L"\nHarmonyOS: verified; cold-resetting into Huawei ABL\n");
  // On MRR-W29 a warm UEFI reset re-enters the Huawei UEFI front page and
  // never re-runs PBL/ABL.  A cold reset is required after restoring the
  // stock boot partition so the vendor chain is evaluated again.
  gRT->ResetSystem (EfiResetCold, EFI_SUCCESS, 0, NULL);
  return EFI_DEVICE_ERROR;
}
