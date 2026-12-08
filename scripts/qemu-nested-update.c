/* Host VM only: model an editor's fsync + rename + parent-directory fsync. */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main(void)
{
    const char value[] = "MRR_DESKTOP_SETTINGS_V1\n";
    int dir = open("/nested", O_RDONLY | O_DIRECTORY);
    int fd = open("/nested/settings.tmp", O_WRONLY | O_CREAT | O_EXCL, 0640);
    if (dir < 0 || fd < 0 ||
        write(fd, value, sizeof(value)-1) != sizeof(value)-1 || fsync(fd) ||
        close(fd) || rename("/nested/settings.tmp", "/nested/settings.txt") || fsync(dir)) {
        perror("nested update");
        return 1;
    }
    return close(dir) != 0;
}
