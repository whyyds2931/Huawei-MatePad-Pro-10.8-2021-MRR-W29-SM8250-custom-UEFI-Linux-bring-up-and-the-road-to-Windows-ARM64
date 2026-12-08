/* Tests GPU -> CPU visibility for a KMSRO scanout BO, without modesetting.
 * cc -O2 -Wall -Wextra -Werror -I/usr/include/libdrm gpu-scanout-test.c 
 *    -o gpu-scanout-test -lEGL -lGLESv2 -lgbm -ldrm
 */
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <GLES2/gl2ext.h>
#include <gbm.h>
#include <xf86drm.h>
#include <drm_fourcc.h>
#include <sys/mman.h>
#include <sys/ioctl.h>
#include <linux/dma-buf.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL line %d: %s EGL=%x GL=%x\n",__LINE__,#x,eglGetError(),glGetError()); return 2; } } while(0)
int main(void) {
    setvbuf(stdout,NULL,_IOLBF,0);
    unsigned width=getenv("MRR_TEST_WIDTH")?atoi(getenv("MRR_TEST_WIDTH")):256;
    unsigned height=getenv("MRR_TEST_HEIGHT")?atoi(getenv("MRR_TEST_HEIGHT")):256;
    CHECK(width>0 && width<=2560 && height>0 && height<=1600);
    int fd=open("/dev/dri/card1",O_RDWR|O_CLOEXEC);
    CHECK(fd>=0);
    struct gbm_device *g=gbm_create_device(fd); CHECK(g);
    PFNEGLGETPLATFORMDISPLAYEXTPROC getdisplay=(void*)eglGetProcAddress("eglGetPlatformDisplayEXT");
    CHECK(getdisplay);
    EGLDisplay d=getdisplay(EGL_PLATFORM_GBM_KHR,g,NULL);
    CHECK(eglInitialize(d,NULL,NULL)); CHECK(eglBindAPI(EGL_OPENGL_ES_API));
    const EGLint a[]={EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,EGL_SURFACE_TYPE,EGL_WINDOW_BIT,EGL_NONE};
    EGLConfig cfg; EGLint n;
    CHECK(eglChooseConfig(d,a,&cfg,1,&n)&&n);
    const EGLint ca[]={EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE};
    EGLContext c=eglCreateContext(d,cfg,EGL_NO_CONTEXT,ca); CHECK(c!=EGL_NO_CONTEXT);
    CHECK(eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,c));
    const char *renderer=(const char*)glGetString(GL_RENDERER);
    printf("renderer=%s\n",renderer);
    CHECK(renderer && strstr(renderer,"FD650"));
    struct gbm_bo *bo=gbm_bo_create(g,width,height,GBM_FORMAT_XRGB8888,
        GBM_BO_USE_SCANOUT|GBM_BO_USE_RENDERING|GBM_BO_USE_LINEAR); CHECK(bo);
    int dmafd=gbm_bo_get_fd(bo); CHECK(dmafd>=0);
    uint32_t stride=gbm_bo_get_stride(bo),handle=gbm_bo_get_handle(bo).u32;
    printf("stride=%u handle=%u\n",stride,handle);
    struct drm_mode_map_dumb map={.handle=handle};
    CHECK(drmIoctl(fd,DRM_IOCTL_MODE_MAP_DUMB,&map)==0);
    volatile uint32_t *cpu=mmap(NULL,stride*height,PROT_READ,MAP_SHARED,fd,map.offset);
    CHECK(cpu!=MAP_FAILED);
    const EGLint ia[]={EGL_WIDTH,(EGLint)width,EGL_HEIGHT,(EGLint)height,EGL_LINUX_DRM_FOURCC_EXT,DRM_FORMAT_XRGB8888,
        EGL_DMA_BUF_PLANE0_FD_EXT,dmafd,EGL_DMA_BUF_PLANE0_OFFSET_EXT,0,
        EGL_DMA_BUF_PLANE0_PITCH_EXT,(EGLint)stride,EGL_NONE};
    PFNEGLCREATEIMAGEKHRPROC create=(void*)eglGetProcAddress("eglCreateImageKHR");
    PFNEGLDESTROYIMAGEKHRPROC destroy=(void*)eglGetProcAddress("eglDestroyImageKHR");
    PFNGLEGLIMAGETARGETRENDERBUFFERSTORAGEOESPROC storage=(void*)eglGetProcAddress("glEGLImageTargetRenderbufferStorageOES");
    CHECK(create&&destroy&&storage);
    EGLImageKHR image=create(d,EGL_NO_CONTEXT,EGL_LINUX_DMA_BUF_EXT,NULL,ia);
    CHECK(image!=EGL_NO_IMAGE_KHR);
    GLuint rb,fb; glGenRenderbuffers(1,&rb);glBindRenderbuffer(GL_RENDERBUFFER,rb);
    storage(GL_RENDERBUFFER,image);
    glGenFramebuffers(1,&fb);glBindFramebuffer(GL_FRAMEBUFFER,fb);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_RENDERBUFFER,rb);
    CHECK(glCheckFramebufferStatus(GL_FRAMEBUFFER)==GL_FRAMEBUFFER_COMPLETE);
    int failures=0;
    for(int i=0;i<20;i++) {
        int red=!(i&1);
        uint32_t expected=red?0xff0000:0x00ff00;
        glClearColor(red,!red,0,1);glClear(GL_COLOR_BUFFER_BIT);glFinish();
        CHECK(glGetError()==GL_NO_ERROR);
        if (getenv("MRR_SCANOUT_DELAY")) usleep(10000);
        struct dma_buf_sync sync={.flags=DMA_BUF_SYNC_START|DMA_BUF_SYNC_READ};
        if (getenv("MRR_SCANOUT_SYNC")) CHECK(ioctl(dmafd,DMA_BUF_IOCTL_SYNC,&sync)==0);
        unsigned bad=0;
        for(unsigned y=0;y<height;y++) for(unsigned x=0;x<width;x++)
            bad+=(cpu[y*(stride/4)+x]&0xffffff)!=expected;
        sync.flags=DMA_BUF_SYNC_END|DMA_BUF_SYNC_READ;
        if (getenv("MRR_SCANOUT_SYNC")) CHECK(ioctl(dmafd,DMA_BUF_IOCTL_SYNC,&sync)==0);
        unsigned char pixel[4];glReadPixels(width/2,height/2,1,1,GL_RGBA,GL_UNSIGNED_BYTE,pixel);
        CHECK(glGetError()==GL_NO_ERROR);
        printf("frame=%d cpu_mismatch=%u/%u gpu_readback=%u,%u,%u expected=%06x\n",
            i,bad,width*height,pixel[0],pixel[1],pixel[2],expected);
        failures+=bad!=0;
    }
    printf("CPU visibility failures=%d/20\n",failures);
    munmap((void*)cpu,stride*height);glDeleteFramebuffers(1,&fb);glDeleteRenderbuffers(1,&rb);
    destroy(d,image);close(dmafd);gbm_bo_destroy(bo);
    eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);eglDestroyContext(d,c);eglTerminate(d);
    gbm_device_destroy(g);close(fd);
    return failures?1:0;
}
