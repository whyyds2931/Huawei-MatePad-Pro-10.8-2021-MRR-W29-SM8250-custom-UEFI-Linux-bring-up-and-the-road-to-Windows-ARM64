/* SPDX-License-Identifier: GPL-2.0-only */
/* GT7382 finger-only packet format from Huawei's published gtx8 driver.
 * Kept independent of I/O so malformed hardware packets can be tested. */
#ifndef MRR_GT7382_FRAME_H
#define MRR_GT7382_FRAME_H
#define MRR_TOUCH_MAX 10
#define MRR_TOUCH_BYTES (3 + 8 * MRR_TOUCH_MAX)
struct mrr_contact { unsigned int id, x, y, width; };
/* 0: valid, 1: not ready, 2: pen (unsupported), -1: malformed. */
static int mrr_decode(const unsigned char *b, unsigned int size,
                     struct mrr_contact *contacts, unsigned int *count)
{
    unsigned int n, len, sum = 0, i, j;
    *count = 0;
    if (!size) return -1;
    if (!(b[0] & 0x80)) return 1;
    if (b[0] & 0x20) return 2;
    n = b[0] & 15;
    if (n > MRR_TOUCH_MAX) return -1;
    len = 3 + 8 * (n ? n : 1);
    if (size < len) return -1;
    /* Vendor skips checksum for the empty release frame. */
    if (n) {
        for (i = 0; i < len; i++) sum += b[i];
        if (sum & 255) return -1;
    }
    for (i = 0; i < n; i++) {
        const unsigned char *p = b + 1 + 8 * i;
        contacts[i].id = p[0];
        contacts[i].x = p[1] | (p[2] << 8);
        contacts[i].y = p[3] | (p[4] << 8);
        contacts[i].width = p[5] | (p[6] << 8);
        if (contacts[i].id >= 128 || contacts[i].x > 1599 || contacts[i].y > 2559)
            return -1;
        for (j = 0; j < i; j++)
            if (contacts[j].id == contacts[i].id) return -1;
    }
    *count = n;
    return 0;
}
#endif
