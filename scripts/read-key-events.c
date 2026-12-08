#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
int main(void){const char *p[]={"/dev/input/event0","/dev/input/event1","/dev/input/event2"}; const char *n[]={"power","volume-down","volume-up"}; struct pollfd f[3]; int cnt=0; for(int i=0;i<3;i++){f[cnt].fd=open(p[i],O_RDONLY|O_NONBLOCK); if(f[cnt].fd>=0)cnt++;} struct input_event e; for(int t=0;t<40;t++){if(poll(f,cnt,500)<=0)continue; for(int i=0;i<cnt;i++)if(f[i].revents&POLLIN)while(read(f[i].fd,&e,sizeof(e))==sizeof(e)) if(e.type!=EV_SYN) printf("%s: type=%u code=%u value=%d\n",n[i],e.type,e.code,e.value);} for(int i=0;i<cnt;i++)close(f[i].fd); return 0;}
