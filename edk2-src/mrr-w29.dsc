[Defines]
  VENDOR_NAME                    = Huawei
  PLATFORM_NAME                  = mrr-w29
  PLATFORM_GUID                  = 28f1a3bf-193a-47e3-a7b9-5a435eaab2ee
  PLATFORM_VERSION               = 0.1
  DSC_SPECIFICATION              = 0x00010019
  OUTPUT_DIRECTORY               = Build/$(PLATFORM_NAME)
  SUPPORTED_ARCHITECTURES        = AARCH64
  BUILD_TARGETS                  = DEBUG|RELEASE
  SKUID_IDENTIFIER               = DEFAULT
  FLASH_DEFINITION               = Platform/Huawei/sm8250/sm8250.fdf
  DEVICE_DXE_FV_COMPONENTS       = Platform/Huawei/sm8250/mrr-w29.fdf.inc

!include Platform/Qualcomm/sm8250/sm8250.dsc

[BuildOptions.common]
  GCC:*_*_AARCH64_CC_FLAGS = -DENABLE_SIMPLE_INIT -DRAM_SIZE=6

[PcdsFixedAtBuild.common]
  gEfiMdePkgTokenSpaceGuid.PcdPlatformBootTimeOut|0
  # MRR-W29 diagnostic workaround: v7 faulted during CpuArch notification's
  # image permission update (ReplaceTableEntry, before AutoReturnDxe ran).
  # Temporarily skip DXE image RO/XP transitions to isolate that fault.
  # This weakens UEFI image protection and is NOT a production fix; revisit
  # the early page tables/stack mapping before enabling a general-use build.
  gEfiMdeModulePkgTokenSpaceGuid.PcdImageProtectionPolicy|0x0
  gQcomTokenSpaceGuid.PcdMipiFrameBufferWidth|1600
  gQcomTokenSpaceGuid.PcdMipiFrameBufferHeight|2560
  gQcomTokenSpaceGuid.PcdMipiFrameBufferAddress|0x9C000000

  # Simple Init
  gSimpleInitTokenSpaceGuid.PcdGuiDefaultDPI|355

  gRenegadePkgTokenSpaceGuid.PcdDeviceVendor|"Samsung"
  gRenegadePkgTokenSpaceGuid.PcdDeviceProduct|"S20FE 5g"
  gRenegadePkgTokenSpaceGuid.PcdDeviceCodeName|"r8q"

[Components.common]
  # AutoReturnDxe is completely removed from this build. It caused SimpleInit
  # synchronous exceptions (translation fault / recursive exception) when its
  # entry point was disabled, because its presence in the firmware volume and
  # apriori list altered the memory layout that SimpleInit depends on.
  # The permanent dual-boot menu does not need it: Linux side handles the
  # return to HarmonyOS via /bin/mrr-return-harmonyos.
  Platform/Huawei/sm8250/MrrButtonsDxe.inf
  # Explicit menu action only: restore stock boot and reset into Huawei ABL.
  # This is an application, not an automatic ReadyToBoot/BlockIo driver.
  Platform/Huawei/sm8250/MrrHarmonyApp.inf
