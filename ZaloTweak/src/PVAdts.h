// SPDX-License-Identifier: GPL-3.0-or-later
// The seven bytes before each packet of a bare AAC file. Written for Zalỏ Business by iOSVN.
#ifndef PVADTS_H
#define PVADTS_H
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
static inline int PVAdtsRate(double rate) {      // its number in the format's table, -1 for others
    static const int all[] = { 96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000 };
    for (int i = 0; i < 12; i++) if (rate > all[i] - 1 && rate < all[i] + 1) return i;
    return -1;
}
static inline bool PVAdtsHead(uint8_t h[7], int rate, int channels, size_t packet) {   // AAC-LC
    size_t n = packet + 7;
    if (!packet || n > 0x1fff || rate < 0 || rate > 11 || channels < 1 || channels > 2) return false;
    h[0] = 0xff; h[1] = 0xf1;
    h[2] = (uint8_t)(1 << 6 | rate << 2 | channels >> 2);
    h[3] = (uint8_t)((channels & 3) << 6 | n >> 11);
    h[4] = (uint8_t)(n >> 3); h[5] = (uint8_t)((n & 7) << 5 | 0x1f); h[6] = 0xfc;
    return true;
}
#endif
