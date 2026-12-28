#ifndef SC_FILL_H
#define SC_FILL_H
#include <stdint.h>
/// Pictures are BGRA with `stride` bytes a row. A hole map has one byte for each pixel: 1 is missing, 0 is there, 2 was missing and has been filled.

/// Invents what belongs in the hole from the patterns around it.
void sc_fill(uint8_t *px, int w, int h, int stride, uint8_t *hole);
/// Fills the hole from another frame of the same scene. A point p of this frame is at R(turn)(p - centre) + centre + (dx, dy) in the other.
/// The two are lined up and matched in brightness along the edge of the hole. Returns how badly the edges fit (0...255), or -1 if nothing could be used; above `limit` nothing is changed.
float sc_borrow(uint8_t *px, uint8_t *hole, const uint8_t *src, const uint8_t *src_hole, int w, int h, int stride, float dx, float dy, float turn, float limit);
/// Fades the filled part into the original over `r` pixels inside the edge of the hole.
void sc_feather(uint8_t *px, const uint8_t *orig, const uint8_t *hole, int w, int h, int stride, int r);
#endif
