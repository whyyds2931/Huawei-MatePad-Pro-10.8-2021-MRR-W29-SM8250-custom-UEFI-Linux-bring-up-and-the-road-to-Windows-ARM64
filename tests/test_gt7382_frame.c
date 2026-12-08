/* Hardware input parser checks: build with gcc -Wall -Wextra -Werror. */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../drivers/mrr-gt7382/gt7382-frame.h"
static void checksum(unsigned char *b, unsigned int n)
{
    unsigned int sum = 0, len = 3 + 8 * n;
    b[len - 1] = 0;
    for (unsigned int i = 0; i < len - 1; i++) sum += b[i];
    b[len - 1] = -sum;
}
int main(void)
{
    unsigned char b[MRR_TOUCH_BYTES] = {0};
    struct mrr_contact c[MRR_TOUCH_MAX];
    unsigned int n = 999;
    assert(mrr_decode(b, 0, c, &n) == -1 && n == 0);
    assert(mrr_decode(b, sizeof(b), c, &n) == 1);
    b[0] = 0x80;
    assert(mrr_decode(b, sizeof(b), c, &n) == 0 && n == 0);
    b[0] = 0x81; b[1] = 77; b[2] = 0x3f; b[3] = 6;
    b[4] = 0xff; b[5] = 9; b[6] = 5;
    checksum(b, 1);
    assert(!mrr_decode(b, 11, c, &n) && n == 1);
    assert(c[0].id == 77 && c[0].x == 1599 && c[0].y == 2559 && c[0].width == 5);
    assert(mrr_decode(b, 10, c, &n) == -1);
    b[2] ^= 1;
    assert(mrr_decode(b, 11, c, &n) == -1); /* corrupt checksum */
    b[2] = 0x40; checksum(b, 1);
    assert(mrr_decode(b, 11, c, &n) == -1); /* out of range */
    b[2] = 0; b[3] = 0; b[1] = 128; checksum(b, 1);
    assert(mrr_decode(b, 11, c, &n) == -1); /* pen-style ID */
    b[1] = 77; b[0] = 0x82; memcpy(b + 9, b + 1, 8); checksum(b, 2);
    assert(mrr_decode(b, 19, c, &n) == -1); /* duplicate trace ID */
    b[9] = 2; checksum(b, 2);
    assert(!mrr_decode(b, 19, c, &n) && n == 2);
    b[0] = 0xa1;
    assert(mrr_decode(b, sizeof(b), c, &n) == 2);
    b[0] = 0x8f;
    assert(mrr_decode(b, sizeof(b), c, &n) == -1);
    memset(b, 0, sizeof(b)); b[0] = 0x8a;
    for (unsigned int i = 0; i < 10; i++) b[1 + i * 8] = 20 + i;
    checksum(b, 10);
    assert(!mrr_decode(b, sizeof(b), c, &n) && n == 10);
    puts("GT7382 parser checks passed");
    return 0;
}
