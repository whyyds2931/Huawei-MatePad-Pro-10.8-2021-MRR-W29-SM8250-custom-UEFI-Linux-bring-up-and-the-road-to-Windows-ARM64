/* Synthetic host-VM fixture only. No physical device access. */
#include <errno.h>
#include <fcntl.h>
#include <linux/fscrypt.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <unistd.h>

static const char *file = "/mnt/vendor/data.bin";
static const char label[] = "u:object_r:system_data_file:s0";
static const char value[] = "mrr-synthetic-xattr-v1";
static void fail(const char *what) { perror(what); exit(1); }
static void attr(const char *name, const char *expected, size_t size) {
    char buffer[256];
    ssize_t got = getxattr(file, name, buffer, sizeof(buffer));
    if (got != (ssize_t)size || memcmp(buffer, expected, size)) fail(name);
}
int main(int argc, char **argv) {
    struct fscrypt_policy_v1 policy = {
        .version = FSCRYPT_POLICY_V1,
        .contents_encryption_mode = FSCRYPT_MODE_AES_256_XTS,
        .filenames_encryption_mode = FSCRYPT_MODE_AES_256_CTS,
        .flags = FSCRYPT_POLICY_FLAGS_PAD_16,
        .master_key_descriptor = {0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88},
    };
    int create = argc == 2 && !strcmp(argv[1], "create");
    int vendor = argc == 2 && !strcmp(argv[1], "vendor-check");
    if (!create && !vendor && !(argc == 2 && !strcmp(argv[1], "mainline-check"))) return 2;
    if (create) {
        if (setxattr(file, "user.mrr", value, sizeof(value), XATTR_CREATE) ||
            setxattr(file, "security.selinux", label, sizeof(label), XATTR_CREATE) ||
            mkdir("/mnt/encrypted-empty", 0700)) fail("create metadata");
    }
    attr("user.mrr", value, sizeof(value));
    attr("security.selinux", label, sizeof(label));
    if (create || vendor) {
        int fd = open("/mnt/encrypted-empty", O_RDONLY | O_DIRECTORY);
        if (fd < 0) fail("open encrypted fixture");
        if (create && ioctl(fd, FS_IOC_SET_ENCRYPTION_POLICY, &policy)) fail("set encryption policy");
        struct fscrypt_policy_v1 actual = {0};
        if (ioctl(fd, FS_IOC_GET_ENCRYPTION_POLICY, &actual) ||
            memcmp(&actual, &policy, sizeof(policy))) fail("encryption policy mismatch");
        close(fd);
    }
    puts("MRR_METADATA_PASS");
    return 0;
}
