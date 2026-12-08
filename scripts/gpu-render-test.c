/* Real GLES shader/raster/readback test on the explicitly selected MSM node.
 * cc -O2 -Wall -Wextra gpu-render-test.c -o gpu-render-test -lEGL -lGLESv2 -lgbm
 * No display modes, partitions or power-management registers are changed.
 */
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <gbm.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void fail(const char *s) {
    fprintf(stderr, "FAIL: %s (EGL 0x%x, GL 0x%x)\n", s, eglGetError(), glGetError());
    exit(1);
}
static GLuint shader(GLenum kind, const char *src) {
    GLuint s = glCreateShader(kind);
    glShaderSource(s, 1, &src, NULL);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[4096];
        glGetShaderInfoLog(s, sizeof log, NULL, log);
        fprintf(stderr, "%s\n", log);
        fail("shader compilation");
    }
    return s;
}
int main(int argc, char **argv) {
    int frames = argc > 1 ? atoi(argv[1]) : 120;
    if (frames < 1 || frames > 10000) return 2;
    setvbuf(stdout, NULL, _IOLBF, 0);
    const char *node = argc > 2 ? argv[2] : "/dev/dri/renderD128";
    if (strcmp(node, "/dev/dri/renderD128") && strcmp(node, "/dev/dri/card1")) return 2;
    printf("DRM_NODE=%s\n", node);
    int fd = open(node, O_RDWR | O_CLOEXEC);
    if (fd < 0) { perror(node); return 1; }
    struct gbm_device *gbm = gbm_create_device(fd);
    if (!gbm) fail("GBM device");
    PFNEGLGETPLATFORMDISPLAYEXTPROC getdisplay =
        (PFNEGLGETPLATFORMDISPLAYEXTPROC)eglGetProcAddress("eglGetPlatformDisplayEXT");
    if (!getdisplay) fail("EGL platform API");
    EGLDisplay d = getdisplay(EGL_PLATFORM_GBM_KHR, gbm, NULL);
    EGLint major, minor, count;
    if (!eglInitialize(d, &major, &minor)) fail("eglInitialize");
    printf("EGL %d.%d vendor=%s\n", major, minor, eglQueryString(d, EGL_VENDOR));
    if (!eglBindAPI(EGL_OPENGL_ES_API)) fail("eglBindAPI");
    const EGLint attrs[] = { EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8, EGL_NONE };
    EGLConfig cfg;
    if (!eglChooseConfig(d, attrs, &cfg, 1, &count) || count < 1) fail("config");
    const EGLint ctxattrs[] = { EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE };
    EGLContext ctx = eglCreateContext(d, cfg, EGL_NO_CONTEXT, ctxattrs);
    if (ctx == EGL_NO_CONTEXT || !eglMakeCurrent(d, EGL_NO_SURFACE, EGL_NO_SURFACE, ctx))
        fail("surfaceless context");
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    printf("GL_VENDOR=%s\nGL_RENDERER=%s\nGL_VERSION=%s\n",
           glGetString(GL_VENDOR), renderer, glGetString(GL_VERSION));
    if (!renderer || (!strstr(renderer, "Adreno") && !strstr(renderer, "FD650")) ||
        strstr(renderer, "llvmpipe") || strstr(renderer, "softpipe"))
        fail("expected hardware Adreno renderer");
    GLuint tex, fbo;
    glGenTextures(1, &tex);
    glBindTexture(GL_TEXTURE_2D, tex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 256, 256, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) fail("FBO");
    GLuint vs = shader(GL_VERTEX_SHADER,
        "attribute vec2 pos; void main(){gl_Position=vec4(pos,0.0,1.0);}");
    GLuint fs = shader(GL_FRAGMENT_SHADER,
        "precision mediump float; uniform vec4 color; void main(){gl_FragColor=color;}");
    GLuint p = glCreateProgram();
    glAttachShader(p, vs); glAttachShader(p, fs);
    glBindAttribLocation(p, 0, "pos"); glLinkProgram(p);
    GLint ok = 0; glGetProgramiv(p, GL_LINK_STATUS, &ok);
    if (!ok) fail("program link");
    glUseProgram(p);
    GLint color = glGetUniformLocation(p, "color");
    const GLfloat triangle[] = {-.8f,-.8f, .8f,-.8f, 0,.8f};
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, triangle);
    glEnableVertexAttribArray(0); glViewport(0, 0, 256, 256);
    for (int i=0; i<frames; ++i) {
        int red = !(i & 1);
        glClearColor(0,0,1,1); glClear(GL_COLOR_BUFFER_BIT);
        glUniform4f(color, red, !red, 0, 1);
        glDrawArrays(GL_TRIANGLES, 0, 3);
        unsigned char center[4], corner[4];
        glReadPixels(128,128,1,1,GL_RGBA,GL_UNSIGNED_BYTE,center);
        glReadPixels(0,255,1,1,GL_RGBA,GL_UNSIGNED_BYTE,corner);
        if (glGetError() != GL_NO_ERROR ||
            center[0] != (red?255:0) || center[1] != (red?0:255) ||
            center[2] != 0 || center[3] != 255 ||
            corner[0] != 0 || corner[1] != 0 || corner[2] != 255 || corner[3] != 255)
            fail("shader output/readback mismatch");
        if ((i+1)%60 == 0 || i+1 == frames) printf("PASS: %d frames, triangle and background pixels verified\n", i+1);
    }
    glDeleteProgram(p); glDeleteShader(vs); glDeleteShader(fs);
    glDeleteFramebuffers(1,&fbo); glDeleteTextures(1,&tex);
    eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
    eglDestroyContext(d,ctx); eglTerminate(d);
    gbm_device_destroy(gbm); close(fd);
    return 0;
}
