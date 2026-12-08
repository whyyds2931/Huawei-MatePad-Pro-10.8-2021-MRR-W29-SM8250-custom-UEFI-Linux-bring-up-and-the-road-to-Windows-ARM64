/* QEMU-only PID 1 to validate switch_root then the actual RAM shutdown script. */
#define _GNU_SOURCE
#include <unistd.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <stdio.h>
#include <stdlib.h>
static void check(int rc,const char *why){if(rc<0){perror(why);sleep(3);exit(1);}}
int main(void){
    if(getpid()!=1)return 2;
    int rc=system("set -x; /bin/busybox cat /proc/mounts; "
        "/bin/busybox mountpoint /run/mrr-storage/userdata && "
        "test -x /run/initramfs/shutdown && test -f /sentinel && "
        "/bin/busybox df -T / /run/mrr-storage/userdata");
    if(rc){fprintf(stderr,"fixture validation status=%d errno=%m\n",rc);return 3;}
    puts("MRR_STORAGE_QEMU_SWITCH_ROOT_PASS");fflush(stdout);
    /* Exercise systemd's real initramfs discovery/pivot, not just our replica. */
    execl("/run/initramfs/opt/mrr-tools/lib/ld-linux-aarch64.so.1",
        "ld-linux-aarch64.so.1","--library-path","/run/initramfs/opt/mrr-tools/lib",
        "/run/initramfs/opt/mrr-tools/bin/systemd-shutdown","poweroff",NULL);
    perror("exec real systemd-shutdown");return 5;
    check(mount(NULL,"/",NULL,MS_REC|MS_PRIVATE,NULL),"private mounts");
    check(mount("/run/initramfs","/run/initramfs",NULL,MS_BIND,NULL),"bind shutdown root");
    mkdir("/run/initramfs/oldroot",0755);mkdir("/run/initramfs/run",0755);
    mkdir("/run/initramfs/proc",0755);mkdir("/run/initramfs/sys",0755);mkdir("/run/initramfs/dev",0755);
    check(chdir("/run/initramfs"),"chdir newroot");
    check(syscall(SYS_pivot_root,".","oldroot"),"pivot shutdown");
    check(chdir("/"),"chdir root");
    check(mount("/oldroot/proc","/proc",NULL,MS_MOVE,NULL),"move proc");
    check(mount("/oldroot/sys","/sys",NULL,MS_MOVE,NULL),"move sys");
    check(mount("/oldroot/dev","/dev",NULL,MS_MOVE,NULL),"move dev");
    check(mount("/oldroot/run","/run",NULL,MS_MOVE,NULL),"move run");
    execl("/shutdown","/shutdown","poweroff",NULL);perror("shutdown");return 4;
}
