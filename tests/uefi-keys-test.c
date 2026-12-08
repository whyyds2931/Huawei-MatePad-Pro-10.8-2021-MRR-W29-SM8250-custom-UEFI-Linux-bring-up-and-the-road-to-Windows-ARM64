// Exercise the actual driver against read-only PMIC mocks under qemu-aarch64.
#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#undef NULL
#include "../edk2-src/MrrButtonsDxe.c"

EFI_BOOT_SERVICES *gBS;
EFI_GUID gEfiDevicePathProtocolGuid = EFI_DEVICE_PATH_PROTOCOL_GUID;
EFI_GUID gEfiSimpleTextInProtocolGuid = EFI_SIMPLE_TEXT_INPUT_PROTOCOL_GUID;
EFI_GUID gEfiConsoleInDeviceGuid = EFI_CONSOLE_IN_DEVICE_GUID;
static UINT8 pressed, fail;
static EFI_TPL EFIAPI raise_tpl(EFI_TPL level) { return TPL_APPLICATION; }
static VOID EFIAPI restore_tpl(EFI_TPL level) {}
VOID *EFIAPI ZeroMem(VOID *buffer, UINTN size) {
  UINT8 *p = buffer;
  for (UINTN i=0; i<size; i++) p[i]=0;
  return buffer;
}
static EFI_STATUS EFIAPI gpio(UINT32 pmic, UINT32 pin, UINT32 type, BOOLEAN *v) {
  if (pmic != 0 || pin != 5 || type != 0) return EFI_INVALID_PARAMETER;
  if (fail & 1) return EFI_DEVICE_ERROR;
  *v = !(pressed & 1);
  return EFI_SUCCESS;
}
static EFI_STATUS EFIAPI pon(UINT32 pmic, UINT32 irq, BOOLEAN *v) {
  UINT8 bit = irq == 0 ? 4 : 2;
  if (pmic != 0 || irq > 1) return EFI_INVALID_PARAMETER;
  if (fail & bit) return EFI_DEVICE_ERROR;
  *v = !!(pressed & bit);
  return EFI_SUCCESS;
}
#define CHECK(expr) do { if (!(expr)) { printf("FAIL line %d\n",__LINE__); return 1; } } while(0)
#ifdef MRR_PRELOAD_UPDATE
static unsigned spmi_enabled,spmi_timeout,spmi_error,spmi_writes,spmi_delays;
static UINT32 reg_read(UINTN a) {
  if(a==0xc440000)return spmi_enabled?0x50010000:0;
  if(a==0xc440004)return 16;
  if(a==0xc440900+4*13)return 8<<8;
  if(a==0xc440900+4*14)return 0xc5<<8;
  if(a==0xe600680+8 || a==0xe600700+8)return spmi_timeout?0:spmi_error?3:1;
  if(a==0xe600680+0x18)return ((pressed&4)?1:0)|((pressed&2)?2:0);
  if(a==0xe600700+0x18)return !(pressed&1);
  return 0;
}
static VOID reg_write(UINTN a,UINT32 v) {
  if((a!=0xe600680 && a!=0xe600700)||v!=0x08000100)abort();
  ++spmi_writes;
}
static VOID delay_us(UINTN us) {if(us!=1)abort();++spmi_delays;}
static unsigned disconnected, connected, installed, freed, console_input_tag;
static EFI_STATUS disconnect_status;
static EFI_HANDLE handles[2] = {(EFI_HANDLE)1, (EFI_HANDLE)2};
static VENDOR_DEVICE_PATH other_path;
static VENDOR_DEVICE_PATH firmware_path;
INTN EFIAPI CompareMem(const VOID *a, const VOID *b, UINTN n) {
  const UINT8 *x=a,*y=b;
  for(UINTN i=0;i<n;++i) if(x[i]!=y[i])return x[i]-y[i];
  return 0;
}
VOID EFIAPI FreePool(VOID *p) { if(p!=handles)abort(); ++freed; }
static EFI_STATUS EFIAPI locate_handles(EFI_LOCATE_SEARCH_TYPE t, EFI_GUID *g, VOID *k, UINTN *n, EFI_HANDLE **h) {
  *n=2;*h=handles;return EFI_SUCCESS;
}
static EFI_STATUS EFIAPI handle_protocol(EFI_HANDLE h, EFI_GUID *g, VOID **p) {
  *p=h==handles[0]?(VOID *)&firmware_path:(VOID *)&other_path;return EFI_SUCCESS;
}
static EFI_STATUS EFIAPI disconnect(EFI_HANDLE h,EFI_HANDLE d,EFI_HANDLE c) {
  if(h!=handles[0])abort();++disconnected;return disconnect_status;
}
static EFI_STATUS EFIAPI connect(EFI_HANDLE h,EFI_HANDLE *d,EFI_DEVICE_PATH_PROTOCOL *p,BOOLEAN recursive) {
  if(h!=(EFI_HANDLE)3)abort();
  // ConSplitter Supported() requires this input tag, independently of the
  // SimpleTextIn interface. The former ConsoleOut tag must not be accepted.
  if(!console_input_tag)return EFI_UNSUPPORTED;
  ++connected;return EFI_SUCCESS;
}
static EFI_STATUS EFIAPI create_event(UINT32 t,EFI_TPL tpl,EFI_EVENT_NOTIFY fn,VOID *ctx,EFI_EVENT *e) {
  *e=(EFI_EVENT)4;return EFI_SUCCESS;
}
static EFI_STATUS EFIAPI create_event_ex(UINT32 t,EFI_TPL tpl,EFI_EVENT_NOTIFY fn,CONST VOID *ctx,CONST EFI_GUID *g,EFI_EVENT *e) {
  *e=(EFI_EVENT)5;return EFI_SUCCESS;
}
static EFI_STATUS EFIAPI install(EFI_HANDLE *h,...) {
  const EFI_GUID expected_input = {0xd3b36f2b,0xd551,0x11d4,{0x9a,0x46,0,0x90,0x27,0x3f,0xc1,0x4d}};
  va_list args;
  va_start(args,h);
  EFI_GUID *guid;
  while((guid=va_arg(args,EFI_GUID *))!=NULL) {
    VOID *interface=va_arg(args,VOID *);
    if(CompareMem(guid,&expected_input,sizeof(expected_input))==0 && interface==NULL)
      console_input_tag=1;
  }
  va_end(args);
  // Match the UEFI rule that DisconnectController does not remove DevicePath.
  // A new input with the old path must fail, even after the old consumer detached.
  if(CompareMem(&mPath.Vendor,&firmware_path,sizeof(firmware_path))==0)return EFI_ALREADY_STARTED;
  ++installed;return EFI_SUCCESS;
}
#endif
int main(void) {
  EFI_BOOT_SERVICES bs = {0};
  MRR_GPIO_PREFIX gp = {0};
  MRR_PON_PREFIX pn = {0};
  EFI_INPUT_KEY key;
  bs.RaiseTPL=raise_tpl; bs.RestoreTPL=restore_tpl; gBS=&bs;
  gp.Revision=0x10000; gp.IrqStatus=gpio; pn.GetPonRtStatus=pon;
  mGpio=&gp; mPon=&pn;
  pressed=4; Reset(&mInput,FALSE);
  CHECK(ReadKey(&mInput,&key)==EFI_NOT_READY); // Ignore held boot key.
  pressed=0; CHECK(ReadKey(&mInput,&key)==EFI_NOT_READY);
  pressed=1; CHECK(ReadKey(&mInput,&key)==EFI_SUCCESS && key.ScanCode==SCAN_UP);
  CHECK(ReadKey(&mInput,&key)==EFI_NOT_READY); // No repeats while held.
  pressed=3; CHECK(ReadKey(&mInput,&key)==EFI_SUCCESS && key.ScanCode==SCAN_DOWN);
  pressed=7; CHECK(ReadKey(&mInput,&key)==EFI_SUCCESS && key.ScanCode==SCAN_SUSPEND && key.UnicodeChar=='\r');
  // One stuck key cannot suppress the other keys; failed reads preserve state.
  fail=7; pressed=0; CHECK(ReadKey(&mInput,&key)==EFI_NOT_READY);
  pressed=7; fail=0; CHECK(ReadKey(&mInput,&key)==EFI_NOT_READY);
  pressed=0; CHECK(ReadKey(&mInput,&key)==EFI_NOT_READY);
  pressed=2; CHECK(ReadKey(&mInput,&key)==EFI_SUCCESS && key.ScanCode==SCAN_DOWN);
  CHECK(ReadKey(&mInput,NULL)==EFI_INVALID_PARAMETER);
#ifdef MRR_PRELOAD_UPDATE
  mSpmi.Read=reg_read;mSpmi.Write=reg_write;mSpmi.Delay=delay_us;
  other_path=mPath.Vendor;other_path.Guid.Data1^=1;
  firmware_path=mPath.Vendor;firmware_path.Guid=mFirmwarePathGuid;
  CHECK(CompareMem(&mPath.Vendor.Guid,&mFirmwarePathGuid,sizeof(EFI_GUID))!=0);
  bs.LocateHandleBuffer=locate_handles;bs.HandleProtocol=handle_protocol;
  bs.DisconnectController=disconnect;bs.ConnectController=connect;
  bs.CreateEvent=create_event;bs.CreateEventEx=create_event_ex;
  bs.InstallMultipleProtocolInterfaces=install;
  CHECK(MrrButtonsDxeEntryPoint((EFI_HANDLE)3,NULL)==EFI_SUCCESS);
  CHECK(disconnected==1 && connected==1 && installed==1 && freed==1 && console_input_tag==1);
  // Failure to detach the exact old keypad must not install a duplicate.
  disconnect_status=EFI_DEVICE_ERROR;
  CHECK(MrrButtonsDxeEntryPoint((EFI_HANDLE)3,NULL)==EFI_DEVICE_ERROR);
  CHECK(disconnected==2 && connected==1 && installed==1 && freed==2);
  // Same physical route as Linux, with no vendor GPIO/PON protocol callbacks.
  spmi_enabled=1;
  CHECK(MrrSpmiPrepare(&mSpmi));
  CHECK(mSpmi.Offset[0]==0x680 && mSpmi.Offset[1]==0x700);
  gp.IrqStatus=NULL;pn.GetPonRtStatus=NULL;
  pressed=0;Reset(&mInput,FALSE);
  pressed=1;CHECK(ReadKey(&mInput,&key)==EFI_SUCCESS && key.ScanCode==SCAN_UP);
  pressed=3;CHECK(ReadKey(&mInput,&key)==EFI_SUCCESS && key.ScanCode==SCAN_DOWN);
  pressed=7;CHECK(ReadKey(&mInput,&key)==EFI_SUCCESS && key.UnicodeChar=='\r');
  // Failed hardware reads preserve held state; recovery cannot invent a press.
  spmi_error=1;pressed=0;CHECK(ReadKey(&mInput,&key)==EFI_NOT_READY);
  spmi_error=0;pressed=7;CHECK(ReadKey(&mInput,&key)==EFI_NOT_READY);
  UINT8 raw=0;
  spmi_timeout=1;spmi_delays=0;
  CHECK(MrrSpmiReadKey(&mSpmi,0,&raw)==EFI_TIMEOUT && spmi_delays==200);
  unsigned before=spmi_writes;
  CHECK(MrrSpmiReadKey(&mSpmi,0,&raw)==EFI_NOT_READY && spmi_writes==before);
#endif
  puts("UEFI keypad mock checks passed (not physical hardware validation)");
  return 0;
}
