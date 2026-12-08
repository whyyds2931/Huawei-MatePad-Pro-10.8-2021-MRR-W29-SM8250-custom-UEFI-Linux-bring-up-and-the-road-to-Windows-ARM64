#include <errno.h>
#include <fcntl.h>
#include <linux/gpio.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
int main(int argc,char **argv){
 int hold=(argc>1 && !strcmp(argv[1],"--hold")), fd=-1, line=-1;
 for(int n=0;n<32;n++){char p[64];snprintf(p,sizeof(p),"/dev/gpiochip%d",n);int c=open(p,O_RDWR|O_CLOEXEC);if(c<0)continue;struct gpiochip_info ci={0};if(ioctl(c,GPIO_GET_CHIPINFO_IOCTL,&ci)==0 && !strcmp(ci.label,"f100000.pinctrl") && ci.lines==181){fd=c;break;}close(c);}
 if(fd<0){perror("gpiochip");return 1;}
 struct gpio_v2_line_request req={0}; req.offsets[0]=109; req.num_lines=1; req.config.flags=GPIO_V2_LINE_FLAG_OUTPUT; req.config.num_attrs=1; req.config.attrs[0].attr.id=GPIO_V2_LINE_ATTR_ID_OUTPUT_VALUES; req.config.attrs[0].attr.values=1; req.config.attrs[0].mask=1; strcpy(req.consumer,"mrr-smartpa-reset-test");
 if(ioctl(fd,GPIO_V2_GET_LINE_IOCTL,&req)){perror("gpio request");return 1;} close(fd); line=req.fd; puts("GPIO109_HIGH"); fflush(stdout);
 if(hold) sleep(60); else sleep(1);
 struct gpio_v2_line_config cfg={.flags=GPIO_V2_LINE_FLAG_INPUT}; ioctl(line,GPIO_V2_LINE_SET_CONFIG_IOCTL,&cfg); close(line); puts("GPIO109_INPUT"); return 0;
}
