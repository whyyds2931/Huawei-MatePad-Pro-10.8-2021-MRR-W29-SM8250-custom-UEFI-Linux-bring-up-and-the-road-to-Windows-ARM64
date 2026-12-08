/* SPDX-License-Identifier: GPL-2.0-only
 * Framed raw USB-serial upload into a NEW temporary RAM file only.
 * CRC per frame; host must verify whole SHA256 before publishing the file.
 */
#define _DEFAULT_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <termios.h>
#include <unistd.h>
static volatile sig_atomic_t stopped;
static void stop(int sig) { (void)sig; stopped=1; }
static int exact(int fd, void *data, size_t length, int writing)
{
    unsigned char *p=data;
    while (length && !stopped) {
        struct pollfd event={.fd=fd,.events=writing?POLLOUT:POLLIN};
        if (poll(&event,1,30000)!=1) return -1;
        ssize_t n=writing?write(fd,p,length):read(fd,p,length);
        if (n<0 && errno==EINTR) continue;
        if (n<=0) return -1;
        p+=n; length-=(size_t)n;
    }
    return length?-1:0;
}
static uint32_t crc32(const unsigned char *p,size_t length)
{
    uint32_t crc=~0u;
    while (length--) {
        crc^=*p++;
        for (int bit=0;bit<8;bit++) crc=(crc>>1)^((0u-(crc&1))&0xedb88320u);
    }
    return ~crc;
}
int main(int argc,char **argv)
{
    const char prefix[]="/run/mrr-upload-";
    struct termios saved,raw;
    unsigned char buffer[65536];
    uint32_t header[3],sequence=0;
    char *end;
    int fd,ret=1;
    if (argc!=3 || strncmp(argv[1],prefix,sizeof(prefix)-1) ||
        strlen(argv[1])!=sizeof(prefix)-1+16 ||
        strspn(argv[1]+sizeof(prefix)-1,"0123456789abcdef")!=16) return 2;
    errno=0;
    unsigned long long remaining=strtoull(argv[2],&end,10);
    if (errno || *end || !remaining || remaining>1024ull*1024*1024) return 2;
    if (tcgetattr(STDIN_FILENO,&saved)) return 2;
    fd=open(argv[1],O_CREAT|O_EXCL|O_NOFOLLOW|O_WRONLY|O_CLOEXEC,0600);
    if (fd<0) return 2;
    signal(SIGTERM,stop); signal(SIGHUP,stop); signal(SIGINT,stop);
    raw=saved; cfmakeraw(&raw);
    if (tcsetattr(STDIN_FILENO,TCSAFLUSH,&raw)) goto cleanup;
    setvbuf(stdout,NULL,_IONBF,0);
    puts("MRR_RAW_READY");
    while (remaining) {
        if (exact(0,header,sizeof(header),0)) goto restore;
        uint32_t number=ntohl(header[0]),length=ntohl(header[1]),crc=ntohl(header[2]);
        if (number!=sequence || !length || length>sizeof(buffer) || length>remaining)
            goto restore;
        if (exact(0,buffer,length,0) || crc32(buffer,length)!=crc ||
            exact(fd,buffer,length,1)) goto restore;
        remaining-=length;
        printf("ACK %u\n",sequence++);
    }
    if (fsync(fd)) goto restore;
    ret=0;
restore:
    tcsetattr(STDIN_FILENO,TCSANOW,&saved);
    printf("\nMRR_RAW_END:%d\n",ret);
cleanup:
    close(fd);
    if (ret) unlink(argv[1]);
    return ret;
}
