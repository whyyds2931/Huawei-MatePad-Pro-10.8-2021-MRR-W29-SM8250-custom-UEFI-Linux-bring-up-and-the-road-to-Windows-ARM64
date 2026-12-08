/* Inspect labels; only label the dedicated new Linux directory and image. */
#include <stdio.h>
#include <errno.h>
#include <string.h>
#include <sys/xattr.h>
int main(int argc, char **argv)
{
    char label[256];
    if (argc == 3 && !strcmp(argv[1], "read")) {
        ssize_t n = getxattr(argv[2], "security.selinux", label, sizeof(label)-1);
        if (n < 0) { perror("getxattr"); return 1; }
        label[n] = 0;
        puts(label);
        return 0;
    }
    if (argc == 3 && !strcmp(argv[1], "set") &&
        (!strcmp(argv[2], "/run/android-data-rw/mrr-linux") ||
         !strcmp(argv[2], "/run/android-data-rw/mrr-linux/desktop.img") ||
         !strcmp(argv[2], "/run/android-data-rw/mrr-linux/desktop.img.new"))) {
        const char value[] = "u:object_r:system_data_file:s0";
        if (setxattr(argv[2], "security.selinux", value, sizeof(value), 0)) {
            /* The diagnostic MRR F2FS modules may be built without xattr
             * support.  In that case the existing Android label is not
             * representable by this filesystem, but replacing the Linux
             * image is still safe and must not abort the atomic update. */
            if (errno == ENOTSUP || errno == EOPNOTSUPP)
                return 0;
            perror("setxattr"); return 1;
        }
        return 0;
    }
    return 2;
}
