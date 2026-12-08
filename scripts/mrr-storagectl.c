/* MRR nested-ext4 maintenance controller. SPDX-License-Identifier: MIT
 * Production build has a fixed storage path, board geometry and image identity.
 * MRR_STORAGE_TEST enables isolated fixtures/fault injection; NEVER install it.
 * Two CRC-protected, atomically published generations are the recovery journal.
 * No mounted-filesystem fsck, shrinking, automatic reboot or blind resize retry.
 */
#define _GNU_SOURCE
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/statvfs.h>
#include <sys/sysmacros.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <sys/random.h>
#include <linux/loop.h>
#include <linux/fs.h>
#include <fcntl.h>
#include <unistd.h>
#include <signal.h>
#include <glob.h>
#include <stdint.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <stddef.h>
#include <limits.h>

#define GiB (UINT64_C(1)<<30)
#define MiB (UINT64_C(1)<<20)
#define MAX_SIZE (48*GiB)
#define STORAGE "/run/mrr-storage/userdata"
#define IMAGE "arch-root.img"
enum { NONE, REQUESTED, CHECKING, PREPARED, EXTENDING, FILE_EXTENDED,
       RESIZING, VERIFYING, COMMITTED, CANCELLED };
static const char *phases[]={"NONE","REQUESTED","CHECKING","PREPARED","EXTENDING",
    "FILE_EXTENDED","RESIZING","VERIFYING","COMMITTED","CANCELLED"};
struct record {
    char magic[8];
    uint64_t sequence, inode, old_length, old_extent, target;
    unsigned char outer_uuid[16], inner_uuid[16], id[16];
    uint32_t phase, version, generation, generation_known;
    uint64_t reserved[4];
    uint32_t crc, padding;
};
static int outer=-1, directory=-1, image=-1, state=-1, lockfd=-1;
static struct stat imstat;
static unsigned char outer_uuid[16], inner_uuid[16];
static uint64_t length, extent, available, total, reserve, gc_headroom;
static uint32_t generation, generation_known;
static struct record txn;
static int have_txn, write_mode;
static int root_matches;
static const char *root=STORAGE, *fsck_tool="/bin/e2fsck", *resize_tool="/bin/mrr-resize2fs";
static void die(const char *why) {
    fprintf(stderr,"mrr-storage: %s (errno=%d: %s)\n",why,errno,strerror(errno));
    exit(20);
}
static void require(int ok,const char *why) {if(!ok){errno=0;die(why);}}
static uint64_t number(const char *s) {
    require(s && *s && strspn(s,"0123456789")==strlen(s),"expected integer bytes");
    errno=0;char *end;uint64_t n=strtoull(s,&end,10);
    require(!errno && !*end,"integer overflow");return n;
}
static uint32_t u32(const unsigned char *p) {
    return (uint32_t)p[0]|((uint32_t)p[1]<<8)|((uint32_t)p[2]<<16)|((uint32_t)p[3]<<24);
}
static uint32_t crc32(const void *data,size_t n) {
    const unsigned char *p=data;uint32_t crc=~0u;
    while(n--){crc^=*p++;for(int j=0;j<8;j++)crc=(crc>>1)^(0xedb88320u & (0u-(crc&1)));}
    return ~crc;
}
static void read_exact(int fd,void *p,size_t n,off_t off) {
    require(pread(fd,p,n,off)==(ssize_t)n,"short read");
}
static void write_all(int fd,const void *p,size_t n) {
    while(n){ssize_t k=write(fd,p,n);if(k<0 && errno==EINTR)continue;
        if(k<=0)die("write failed");
        p=(const char*)p+k;n-=(size_t)k;}
}
static int safe_openat(int dir,const char *name,int flags,mode_t mode) {
    int fd=openat(dir,name,flags|O_NOFOLLOW|O_CLOEXEC,mode);
    if(fd<0)die(name);
    return fd;
}
static void private_regular(int fd) {
    struct stat s;if(fstat(fd,&s))die("fstat");
    require(S_ISREG(s.st_mode)&&s.st_nlink==1,"not a private regular file");
#ifndef MRR_STORAGE_TEST
    require(s.st_uid==0 && !(s.st_mode&0022),"unsafe owner or write permissions");
#endif
}
#ifndef MRR_STORAGE_TEST
static uint64_t sysnum(const char *name) {
    FILE *f=fopen(name,"re");if(!f)die(name);char b[64];
    require(fgets(b,sizeof b,f)!=NULL,"empty sysfs value");fclose(f);
    b[strcspn(b,"\n")]=0;return number(b);
}
#endif
static void identify_outer(void) {
    struct stat st;struct statfs fs;
    if(fstat(outer,&st)||fstatfs(outer,&fs))die("outer stat");
#ifndef MRR_STORAGE_TEST
    require(fs.f_type==0xf2f52010,"outer is not F2FS; refusing inner-root free-space fallback");
    char sys[256],dev[256],b[512];
    snprintf(sys,sizeof sys,"/sys/dev/block/%u:%u/start",major(st.st_dev),minor(st.st_dev));
    require(sysnum(sys)==26062848,"wrong userdata start");
    snprintf(sys,sizeof sys,"/sys/dev/block/%u:%u/size",major(st.st_dev),minor(st.st_dev));
    require(sysnum(sys)==219480064,"wrong userdata length");
    snprintf(sys,sizeof sys,"/sys/dev/block/%u:%u/uevent",major(st.st_dev),minor(st.st_dev));
    FILE *f=fopen(sys,"re");if(!f)die(sys);dev[0]=0;
    while(fgets(b,sizeof b,f))if(!strncmp(b,"DEVNAME=",8)){
        b[strcspn(b,"\n")]=0;require(strspn(b+8,"abcdefghijklmnopqrstuvwxyz0123456789")==strlen(b+8),"bad device name");
        snprintf(dev,sizeof dev,"/dev/%.128s",b+8);
    }
    fclose(f);require(*dev,"userdata device missing");
    int fd=open(dev,O_RDONLY|O_CLOEXEC);if(fd<0)die(dev);
    struct stat ds;if(fstat(fd,&ds))die("device stat");
    require(S_ISBLK(ds.st_mode)&&ds.st_rdev==st.st_dev,"device identity mismatch");
    unsigned char sb[128];read_exact(fd,sb,sizeof sb,1024);close(fd);
    require(u32(sb)==0xf2f52010,"bad F2FS superblock");memcpy(outer_uuid,sb+108,16);
#else
    (void)fs;memcpy(outer_uuid,"test-filesystem!",16);
#endif
}
static void image_info(void) {
    unsigned char sb[1024];
    if(fstat(image,&imstat))die("image stat");
    private_regular(image);
    struct stat ds;if(fstat(directory,&ds))die("directory stat");
    require(ds.st_dev==imstat.st_dev,"image outside userdata");
    length=(uint64_t)imstat.st_size;
#ifdef MRR_STORAGE_TEST
    require(length>=32*MiB && length<=MAX_SIZE,"invalid fixture length");
#else
    require(length>=8*GiB && length<=MAX_SIZE,"invalid image length");
#endif
    read_exact(image,sb,sizeof sb,1024);
    require(sb[56]==0x53 && sb[57]==0xef,"not ext4");
    uint32_t log=u32(sb+24);require(log<=6,"invalid block size");
    uint64_t blocks=u32(sb+4);
    if(u32(sb+96)&0x80)blocks|=(uint64_t)u32(sb+336)<<32;
    require(blocks && blocks<=MAX_SIZE/(1024u<<log),"invalid ext4 length");
    extent=blocks*(1024u<<log);require(extent<=length,"image is truncated");
    memcpy(inner_uuid,sb+104,16);
    static const unsigned char expected[16]={0x2c,0x7d,0x9e,0x14,0x8b,0x6a,0x4f,0x3d,0x9a,0x51,0x0e,0x5c,0x7b,0x1d,0x3f,0x60};
    require(!memcmp(inner_uuid,expected,16)&&!memcmp(sb+120,"ARCHROOT\0",9),"wrong ext4 UUID or label");
    int gen=0;generation_known=ioctl(image,FS_IOC_GETVERSION,&gen)==0;generation=(uint32_t)gen;
}
static void binding(void) {
    struct stat s;if(fstatat(directory,IMAGE,&s,AT_SYMLINK_NOFOLLOW))die("image binding lost");
    require(s.st_dev==imstat.st_dev && s.st_ino==imstat.st_ino,"image path replaced");
}
static int attached_loop(void) {
    glob_t g;int found=0;struct stat rootstat;
    if(stat("/",&rootstat))die("running root stat");
    root_matches=0;
    if(glob("/sys/class/block/loop*/loop/backing_file",0,NULL,&g)==0){
        for(size_t i=0;i<g.gl_pathc;i++){
            unsigned index;require(sscanf(g.gl_pathv[i],"/sys/class/block/loop%u/loop/backing_file",&index)==1,"bad loop sysfs");
            char path[64];snprintf(path,sizeof path,"/dev/loop%u",index);
            int fd=open(path,O_RDONLY|O_CLOEXEC);if(fd<0)die("cannot inspect active loop");
            struct loop_info64 info;
            if(ioctl(fd,LOOP_GET_STATUS64,&info)==0){
                if(info.lo_device==(uint64_t)imstat.st_dev && info.lo_inode==imstat.st_ino){
                    found=1;struct stat ls;if(fstat(fd,&ls))die("loop stat");
                    if(rootstat.st_dev==ls.st_rdev)root_matches=1;
                }
            }else if(errno!=ENXIO)die("cannot read loop identity");
            close(fd);
        }
    }
    globfree(&g);return found;
}
static int terminal(uint32_t phase){return phase==COMMITTED || phase==CANCELLED;}
static void load_journal(void) {
    have_txn=0;memset(&txn,0,sizeof txn);
    if(state<0)return;
    struct record r[2];int exists[2]={0,0};
    for(int i=0;i<2;i++){
        char name[24];snprintf(name,sizeof name,"journal.%d",i);
        int fd=openat(state,name,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
        if(fd<0){if(errno==ENOENT)continue;die("journal open");}
        private_regular(fd);struct stat s;if(fstat(fd,&s))die("journal stat");
        require(s.st_size==sizeof r[i],"damaged journal size; maintenance required");
        read_exact(fd,&r[i],sizeof r[i],0);close(fd);exists[i]=1;
        require(!memcmp(r[i].magic,"MRRSTOR1",8)&&r[i].version==1&&r[i].phase>NONE&&r[i].phase<=CANCELLED,
                "invalid journal schema; maintenance required");
        require(r[i].crc==crc32(&r[i],offsetof(struct record,crc)),"damaged journal checksum; maintenance required");
        if(!have_txn || r[i].sequence>txn.sequence){txn=r[i];have_txn=1;}
    }
    if(exists[0]&&exists[1])require(r[0].sequence!=r[1].sequence,"ambiguous journal sequence");
}
static void check_identity(void) {
    require(have_txn,"no transaction");
    require(txn.inode==imstat.st_ino && !memcmp(txn.outer_uuid,outer_uuid,16) &&
            !memcmp(txn.inner_uuid,inner_uuid,16),"stale request: image or userdata replaced");
    if(txn.generation_known)require(generation_known&&txn.generation==generation,"image generation changed");
    require(txn.target>txn.old_length && txn.target<=MAX_SIZE && txn.old_extent==txn.old_length,"invalid target record");
}
static void fault(const char *where) {
#ifdef MRR_STORAGE_TEST
    const char *f=getenv("MRR_STORAGE_FAIL_AT");if(f&&!strcmp(f,where))_exit(99);
    f=getenv("MRR_STORAGE_PAUSE_AT");if(f&&!strcmp(f,where)){
        fprintf(stderr,"MRR_STORAGE_POWER_CUT_READY:%s\n",where);fflush(stderr);
        for(;;)pause();
    }
#else
    (void)where;
#endif
}
static void save(uint32_t phase) {
    binding();require(state>=0&&lockfd>=0,"write without lock");
    txn.phase=phase;require(txn.sequence<UINT64_MAX,"sequence overflow");txn.sequence++;
    txn.crc=crc32(&txn,offsetof(struct record,crc));
    char name[24],temp[48];snprintf(name,sizeof name,"journal.%u",(unsigned)(txn.sequence%2));
    snprintf(temp,sizeof temp,".journal.%ld.tmp",(long)getpid());
    int fd=openat(state,temp,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    if(fd<0)die("journal temporary file");
    write_all(fd,&txn,sizeof txn);
    if(fsync(fd))die("journal fsync");
    close(fd);
    if(renameat(state,temp,state,name)||fsync(state)||syncfs(outer))die("journal publish/sync");
    have_txn=1;
    fprintf(stderr,"mrr-storage: seq=%"PRIu64" phase=%s target=%"PRIu64"\n",txn.sequence,phases[phase],txn.target);
    fault(phases[phase]);
}
static void budget(void) {
    struct statvfs v;if(fstatvfs(outer,&v))die("outer statvfs");
    require(v.f_frsize && v.f_blocks<=UINT64_MAX/v.f_frsize && v.f_bavail<=v.f_blocks,"invalid outer statvfs");
    total=v.f_blocks*v.f_frsize;available=v.f_bavail*v.f_frsize;
    reserve=total/10;if(reserve<12*GiB)reserve=12*GiB;
    gc_headroom=total/100*3;if(gc_headroom<2*GiB)gc_headroom=2*GiB;
#ifdef MRR_STORAGE_TEST
    if(getenv("MRR_TEST_AVAILABLE"))available=number(getenv("MRR_TEST_AVAILABLE"));
    if(getenv("MRR_TEST_RESERVE"))reserve=number(getenv("MRR_TEST_RESERVE"));
    if(getenv("MRR_TEST_HEADROOM"))gc_headroom=number(getenv("MRR_TEST_HEADROOM"));
#endif
}
static int admits(uint64_t target) {
    /* C=0: no unvalidated allocation credit, including st_blocks/FIEMAP. */
    budget();return available>=reserve && available-reserve>=gc_headroom &&
        available-reserve-gc_headroom>=target;
}
static int powered(void) {
#ifdef MRR_STORAGE_TEST
    return !getenv("MRR_TEST_LOW_POWER");
#else
    glob_t g;uint64_t capacity=0;int online=0;
    if(glob("/sys/class/power_supply/*/capacity",0,NULL,&g)==0)
        for(size_t i=0;i<g.gl_pathc;i++){uint64_t v=sysnum(g.gl_pathv[i]);if(v<=100&&v>capacity)capacity=v;}
    globfree(&g);
    if(glob("/sys/class/power_supply/*/online",0,NULL,&g)==0)
        for(size_t i=0;i<g.gl_pathc;i++)if(sysnum(g.gl_pathv[i])==1)online=1;
    globfree(&g);return capacity>=40 || (online&&capacity>=20);
#endif
}
static void backup_name(char *out,size_t size,const char *suffix) {
    char id[33];for(int i=0;i<16;i++)snprintf(id+2*i,3,"%02x",txn.id[i]);
    snprintf(out,size,"root-before-%s.%s",id,suffix);
}
static void backup_before_growth(void) {
    if(!txn.reserved[0])return;
    char final[80],temp[80];backup_name(final,sizeof final,"img");backup_name(temp,sizeof temp,"partial");
    int fd=openat(state,final,O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if(txn.reserved[1]){
        require(fd>=0,"verified backup missing");private_regular(fd);
        struct stat bs;if(fstat(fd,&bs))die("backup stat");
        require((uint64_t)bs.st_size==txn.old_length,"verified backup size changed");close(fd);return;
    }
    const size_t chunk=1024*1024;
    unsigned char *buf=malloc(chunk),*check=calloc(1,chunk);
    require(buf&&check,"backup buffers unavailable");
    if(fd<0){
        require(errno==ENOENT,"cannot inspect backup");
        require(admits(txn.target+length),"insufficient space for consistent backup plus growth");
        fd=openat(state,temp,O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC,0600);
        if(fd<0)die("backup temporary file");
        private_regular(fd);struct stat bs;if(fstat(fd,&bs))die("backup stat");
        require(bs.st_dev==imstat.st_dev&&bs.st_ino!=imstat.st_ino,"bad backup identity");
        /* Explicit recover may restart only this transaction's private partial
         * backup. The real root file is never truncated or replaced. */
        if(ftruncate(fd,0))die("reset incomplete backup");
        fprintf(stderr,"mrr-storage: copying consistent offline backup %s\n",final);
        for(uint64_t off=0;off<length;off+=chunk){
            size_t n=length-off<chunk?(size_t)(length-off):chunk;
            read_exact(image,buf,n,(off_t)off);
            if(memcmp(buf,check,n)){
                if(lseek(fd,(off_t)off,SEEK_SET)<0)die("backup seek");
                write_all(fd,buf,n);
            }
        }
        if(ftruncate(fd,(off_t)length)||fsync(fd))die("backup sync");
    }
    private_regular(fd);struct stat bs;if(fstat(fd,&bs))die("backup stat");
    require((uint64_t)bs.st_size==length,"backup size mismatch");
    for(uint64_t off=0;off<length;off+=chunk){
        size_t n=length-off<chunk?(size_t)(length-off):chunk;
        read_exact(image,buf,n,(off_t)off);read_exact(fd,check,n,(off_t)off);
        require(!memcmp(buf,check,n),"backup verification failed");
    }
    close(fd);free(buf);free(check);
    struct stat dest;
    if(fstatat(state,final,&dest,AT_SYMLINK_NOFOLLOW)){
        require(errno==ENOENT,"backup destination stat");
        if(renameat(state,temp,state,final))die("backup publish");
    }
    if(fsync(state)||syncfs(outer))die("backup publish sync");
    txn.reserved[1]=1;save(PREPARED);
    fprintf(stderr,"mrr-storage: verified offline backup %s\n",final);
}
static int run_tool(const char *tool,const char *option) {
    binding();require(!attached_loop(),"image attached; offline operations refused");
    char fdpath[64];snprintf(fdpath,sizeof fdpath,"/proc/self/fd/%d",image);
    pid_t p=fork();if(p<0)die("fork");
    if(!p){
        if(fcntl(image,F_SETFD,0))_exit(126);
        if(lockfd>=0 && fcntl(lockfd,F_SETFD,0))_exit(126);
        if(state>=0){int log=openat(state,"tool.log",O_WRONLY|O_CREAT|O_APPEND|O_NOFOLLOW,0600);
            if(log<0)_exit(126);
            private_regular(log);dup2(log,1);dup2(log,2);close(log);}
        /* No inherited preload, shell expansion or caller-selected executables. */
        char *env[]={"PATH=/usr/sbin:/usr/bin:/sbin:/bin","LC_ALL=C",NULL};
        char *argv[]={(char*)tool,(char*)option,fdpath,NULL};
        if(!option){argv[1]=fdpath;argv[2]=NULL;}
        execve(tool,argv,env);_exit(127);
    }
    int rc;while(waitpid(p,&rc,0)<0){if(errno!=EINTR)die("waitpid");}
    return WIFEXITED(rc)?WEXITSTATUS(rc):128;
}
static int offline_check(void) {
    int rc=run_tool(fsck_tool,"-pf");
    if(rc!=0&&rc!=1)return 0;
    return run_tool(fsck_tool,"-fn")==0;
}
static void status(void) {
    budget();attached_loop();struct statvfs r;uint64_t root_free=0,root_used=0;
    if(root_matches){if(statvfs("/",&r))die("root statvfs");root_free=r.f_bavail*r.f_frsize;
        uint64_t used=r.f_blocks-r.f_bfree;root_used=(used+r.f_bavail)?used*100/(used+r.f_bavail):100;}
    printf("{\"schema\":1,\"length\":%"PRIu64",\"ext4_bytes\":%"PRIu64",\"allocated_estimate\":%"PRIu64
        ",\"outer_available\":%"PRIu64",\"outer_total\":%"PRIu64",\"reserve\":%"PRIu64",\"headroom\":%"PRIu64
        ",\"allocation_credit\":0,\"phase\":\"%s\",\"target\":%"PRIu64",\"sequence\":%"PRIu64
        ",\"root_matches\":%s,\"root_available\":%"PRIu64",\"root_used_percent\":%"PRIu64"}\n",
        length,extent,(uint64_t)imstat.st_blocks*512,available,total,reserve,gc_headroom,
        have_txn?phases[txn.phase]:"NONE",have_txn?txn.target:0,have_txn?txn.sequence:0,
        root_matches?"true":"false",root_free,root_used);
}
static void acquire(void) {
#ifndef MRR_STORAGE_TEST
    require(geteuid()==0,"root required");
#endif
    if(mkdirat(directory,"storage-state-v1",0700)&&errno!=EEXIST)die("state mkdir");
    if(state<0)state=safe_openat(directory,"storage-state-v1",O_RDONLY|O_DIRECTORY,0);
    struct stat st;if(fstat(state,&st))die("state stat");
    require(st.st_dev==imstat.st_dev,"state outside userdata");
#ifndef MRR_STORAGE_TEST
    require(st.st_uid==0 && !(st.st_mode&0077),"state directory not private");
#endif
    lockfd=safe_openat(state,"manager.lock",O_RDWR|O_CREAT,0600);private_regular(lockfd);
    if(flock(lockfd,LOCK_EX|LOCK_NB))die("storage manager busy");
    if(fsync(directory)||syncfs(outer))die("state directory sync");
    load_journal();
}
static void start_request(uint64_t target,int backup) {
    require(target>length && target<=MAX_SIZE && target%4096==0,"target must grow, align and fit cap");
    require(extent==length,"unexplained file/filesystem size mismatch");
    require(admits(target),"insufficient shared-space budget");
    if(backup)require(admits(target+length),"insufficient shared-space budget with backup");
    if(have_txn&&!terminal(txn.phase)){
        check_identity();require(txn.phase==REQUESTED&&txn.target==target&&txn.reserved[0]==(uint64_t)backup,"another request needs attention");return;
    }
    uint64_t seq=have_txn?txn.sequence:0;memset(&txn,0,sizeof txn);
    memcpy(txn.magic,"MRRSTOR1",8);txn.version=1;txn.sequence=seq;
    txn.inode=imstat.st_ino;txn.old_length=length;txn.old_extent=extent;txn.target=target;
    txn.generation=generation;txn.generation_known=generation_known;
    txn.reserved[0]=backup;
    memcpy(txn.outer_uuid,outer_uuid,16);memcpy(txn.inner_uuid,inner_uuid,16);
    require(getrandom(txn.id,16,0)==16,"random transaction id unavailable");save(REQUESTED);
}
static int apply(int recover) {
    if(!have_txn){require(length==extent,"unexplained length mismatch");return 0;}
    if(terminal(txn.phase)){require(length==extent,"completed/cancelled image length mismatch");return 0;}
    check_identity();require(!attached_loop(),"root/image is live; offline apply refused");
    require(length==txn.old_length||length==txn.target,"unexpected file length");
    if(txn.phase==RESIZING){
        require(recover,"interrupted resize; explicit maintenance recovery required");
        require(offline_check(),"interrupted resize is not clean");image_info();
        require(length==txn.target&&extent==txn.target,"interrupted resize needs manual diagnosis; no automatic retry");
        save(VERIFYING);
    }
    if(txn.phase==VERIFYING){
        require(run_tool(fsck_tool,"-fn")==0,"final verification failed");image_info();
        require(extent==txn.target&&length==txn.target,"wrong final size");
        if(fsync(image)||syncfs(outer))die("final sync");
        save(COMMITTED);return 0;
    }
    if(txn.phase!=REQUESTED)require(recover,"interrupted maintenance; explicit recovery required");
    uint64_t admission=txn.target;
    if(txn.reserved[0]&&!txn.reserved[1])admission+=txn.old_length;
    if(!admits(admission)||!powered()){
        fprintf(stderr,"mrr-storage: DEFERRED: shared space or power insufficient\n");
        return txn.phase==REQUESTED?10:20;
    }
    require(extent==txn.old_extent,"unexpected ext4 size before resize");
    save(CHECKING);require(offline_check(),"offline check failed; inspect tool.log");image_info();
    check_identity();require(extent==txn.old_extent,"filesystem changed during precheck");
    require(admits(txn.target),"space changed during precheck");save(PREPARED);
    backup_before_growth();
    require(powered(),"power changed before extension; maintenance required");
    save(EXTENDING);binding();require(!attached_loop(),"image became live");
    if(ftruncate(image,(off_t)txn.target)||fsync(image)||syncfs(outer))die("file extension failed");
    fault("after-truncate");image_info();save(FILE_EXTENDED);
    require(admits(txn.target),"space changed before resize");save(RESIZING);
    require(run_tool(resize_tool,NULL)==0,"resize failed; no automatic retry");
    fault("after-resize");image_info();save(VERIFYING);
    require(run_tool(fsck_tool,"-fn")==0,"final offline verification failed");
    require(extent==txn.target&&length==txn.target,"unexpected completed size");
    if(fsync(image)||syncfs(outer))die("completed image sync");
    save(COMMITTED);return 0;
}
int main(int argc,char **argv) {
    if(argc<2){fprintf(stderr,"usage: mrr-storagectl status|plan|request|request-backup|cancel|apply|recover [target-bytes]\n");return 2;}
    const char *command=argv[1];uint64_t target=0;
    int arg=2;
#ifdef MRR_STORAGE_TEST
    require(argc>=4&&!strcmp(argv[2],"--root"),"test binary requires explicit --root fixture");
    root=argv[3];arg=4;fsck_tool="/usr/sbin/e2fsck";resize_tool="/usr/sbin/resize2fs";
#endif
    if(arg<argc)target=number(argv[arg++]);
    require(arg==argc,"unexpected arguments");
    require(!strcmp(command,"status")||!strcmp(command,"plan")||!strcmp(command,"request")||!strcmp(command,"request-backup")||
            !strcmp(command,"cancel")||!strcmp(command,"apply")||!strcmp(command,"recover"),"unknown operation");
    write_mode=strcmp(command,"status")&&strcmp(command,"plan");
    outer=open(root,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);if(outer<0)die("outer mount unavailable");
    identify_outer();directory=safe_openat(outer,"mrr-linux",O_RDONLY|O_DIRECTORY,0);
    image=safe_openat(directory,IMAGE,(!strcmp(command,"apply")||!strcmp(command,"recover"))?O_RDWR:O_RDONLY,0);
    image_info();binding();
    state=openat(directory,"storage-state-v1",O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if(state<0 && errno!=ENOENT)die("state directory open");
    if(write_mode)acquire();else load_journal();
    if(!strcmp(command,"status")){status();return 0;}
    if(!strcmp(command,"plan")){
        if(!target)target=length+4*GiB;
        int ok=target>length&&target<=MAX_SIZE&&target%4096==0&&extent==length&&admits(target);
        printf("{\"allowed\":%s,\"target\":%"PRIu64",\"credit\":0}\n",ok?"true":"false",target);return ok?0:10;
    }
    if(!strcmp(command,"request")||!strcmp(command,"request-backup")){
        if(!target)target=length+4*GiB;
        start_request(target,!strcmp(command,"request-backup"));status();return 0;}
    if(!strcmp(command,"cancel")){
        require(have_txn&&txn.phase==REQUESTED,"only unstarted requests can be cancelled");check_identity();save(CANCELLED);return 0;
    }
    return apply(!strcmp(command,"recover"));
}
