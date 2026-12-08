/* Exercise Xorg overlapping copies offscreen, with complete pixel readback.
 * cc -O2 -Wall -Wextra -Werror x11-copy-test.c -o x11-copy-test -lX11
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(void) {
    const int w=1001,h=751;
    Display *d=XOpenDisplay(NULL);
    if(!d) { fprintf(stderr,"No display\n");return 2; }
    int s=DefaultScreen(d);
    XImage *im=XCreateImage(d,DefaultVisual(d,s),DefaultDepth(d,s),ZPixmap,0,NULL,w,h,32,0);
    if(!im)return 2;
    im->data=calloc(h,im->bytes_per_line);
    uint32_t *expected=malloc(w*h*sizeof(*expected));
    uint32_t *previous=malloc(w*h*sizeof(*previous));
    if(!im->data||!expected||!previous)return 2;
    for(int y=0;y<h;y++)for(int x=0;x<w;x++){
        uint32_t c=((x*17u)&255)<<16|((y*13u)&255)<<8|((x^y)&255);
        expected[y*w+x]=c;XPutPixel(im,x,y,c);
    }
    Pixmap p=XCreatePixmap(d,RootWindow(d,s),w,h,DefaultDepth(d,s));
    GC gc=XCreateGC(d,p,0,NULL);XSetGraphicsExposures(d,gc,False);
    XPutImage(d,p,gc,im,0,0,0,0,w,h);
    const int shifts[][2]={{31,19},{-23,17},{17,-29},{-37,-11},{1,0},{0,1},{-1,0},{0,-1}};
    int failed=0;
    for(int i=0;i<32;i++) {
        int dx=shifts[i%8][0],dy=shifts[i%8][1];
        int sx=dx<0?-dx:0,sy=dy<0?-dy:0,tx=dx>0?dx:0,ty=dy>0?dy:0;
        int cw=w-abs(dx),ch=h-abs(dy);
        memcpy(previous,expected,w*h*sizeof(*expected));
        for(int y=0;y<ch;y++)for(int x=0;x<cw;x++)
            expected[(ty+y)*w+tx+x]=previous[(sy+y)*w+sx+x];
        XCopyArea(d,p,p,gc,sx,sy,cw,ch,tx,ty);
        XSync(d,False);
        XImage *read=XGetImage(d,p,0,0,w,h,AllPlanes,ZPixmap);
        if(!read)return 2;
        unsigned bad=0;
        for(int y=0;y<h;y++)for(int x=0;x<w;x++)
            bad+=(XGetPixel(read,x,y)&0xffffff)!=expected[y*w+x];
        printf("copy=%d shift=%d,%d mismatched_pixels=%u\n",i,dx,dy,bad);
        failed+=bad!=0;XDestroyImage(read);
    }
    printf("XCopyArea failures=%d/32\n",failed);
    XFreeGC(d,gc);XFreePixmap(d,p);XDestroyImage(im);free(expected);free(previous);XCloseDisplay(d);
    return failed?1:0;
}
