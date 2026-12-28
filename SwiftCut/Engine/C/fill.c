#include "fill.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
#define P 3            // patches are 7 x 7
static inline int clampi(int v, int a, int b) { return v < a ? a : v > b ? b : v; }
static uint32_t rnd(uint32_t *s) { uint32_t x = *s; x ^= x << 13; x ^= x >> 17; x ^= x << 5; return *s = x; }

typedef struct { int w, h; uint8_t *c, *m, *bad; int *nx, *ny, *nd; } Level;     // c: colours, m: hole, bad: a patch centred here can't be a source

static void prepare(Level *l) {
    int w = l->w, h = l->h;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        int b = x < P || y < P || x >= w - P || y >= h - P;
        for (int j = -P; j <= P && !b; j++) for (int i = -P; i <= P; i++) if (l->m[(y + j) * w + x + i]) { b = 1; break; }
        l->bad[y * w + x] = (uint8_t)b;
    }
}
static int make(Level *l, int w, int h) {
    size_t n = (size_t)w * h; l->w = w; l->h = h;
    l->c = calloc(n, 3); l->m = calloc(n, 1); l->bad = calloc(n, 1); l->nx = calloc(n, sizeof(int)); l->ny = calloc(n, sizeof(int)); l->nd = calloc(n, sizeof(int));
    return l->c && l->m && l->bad && l->nx && l->ny && l->nd;
}
static void drop(Level *l) { free(l->c); free(l->m); free(l->bad); free(l->nx); free(l->ny); free(l->nd); memset(l, 0, sizeof *l); }

static int dist(const Level *l, int x, int y, int sx, int sy, int best) {
    int w = l->w, h = l->h, s = 0, n = 0;
    for (int j = -P; j <= P; j++) {
        int ty = y + j; if (ty < 0 || ty >= h) continue;
        for (int i = -P; i <= P; i++) {
            int tx = x + i; if (tx < 0 || tx >= w) continue;
            const uint8_t *a = l->c + 3 * (ty * w + tx), *b = l->c + 3 * ((sy + j) * w + sx + i);
            int d0 = a[0] - b[0], d1 = a[1] - b[1], d2 = a[2] - b[2], q = l->m[ty * w + tx] ? 1 : 3;      // real pixels count for more than guessed ones
            s += q * (d0 * d0 + d1 * d1 + d2 * d2); n += q;
        }
        if (s / 147 > best) return best + 1;
    }
    return n ? (int)((int64_t)s * 1 / n) : best + 1;
}
static void try_at(Level *l, int i, int x, int y, int sx, int sy) {
    if (sx < P || sy < P || sx >= l->w - P || sy >= l->h - P || l->bad[sy * l->w + sx]) return;
    int d = dist(l, x, y, sx, sy, l->nd[i]);
    if (d < l->nd[i]) { l->nd[i] = d; l->nx[i] = sx; l->ny[i] = sy; }
}
static void match(Level *l, const int *todo, int n, int rounds, uint32_t *seed) {
    int w = l->w, h = l->h, reach = w > h ? w : h;
    for (int k = 0; k < n; k++) { int i = todo[k]; l->nd[i] = 1 << 28; l->nd[i] = dist(l, i % w, i / w, l->nx[i], l->ny[i], 1 << 28); }
    for (int r = 0; r < rounds; r++) {
        int step = r % 2 ? -1 : 1;
        for (int q = 0; q < n; q++) {
            int i = todo[r % 2 ? n - 1 - q : q], x = i % w, y = i / w, a = x - step, b = y - step;
            if (a >= 0 && a < w && l->nd[y * w + a] >= 0) try_at(l, i, x, y, l->nx[y * w + a] + step, l->ny[y * w + a]);
            if (b >= 0 && b < h && l->nd[b * w + x] >= 0) try_at(l, i, x, y, l->nx[b * w + x], l->ny[b * w + x] + step);
            for (int R = reach; R >= 1; R /= 2) try_at(l, i, x, y, l->nx[i] + (int)(rnd(seed) % (2 * R + 1)) - R, l->ny[i] + (int)(rnd(seed) % (2 * R + 1)) - R);
        }
    }
}
/// Every hole pixel becomes the weighted average of what the patches over it would put there.
static void vote(Level *l, const int *todo, int n, float sharp) {
    int w = l->w, h = l->h; float *acc = calloc((size_t)w * h * 4, sizeof(float)); if (!acc) return;
    for (int k = 0; k < n; k++) {
        int i = todo[k], x = i % w, y = i / w, sx = l->nx[i], sy = l->ny[i]; float q = expf(-(float)l->nd[i] / sharp) + 1e-5f;
        for (int b = -P; b <= P; b++) for (int a = -P; a <= P; a++) {
            int tx = x + a, ty = y + b; if (tx < 0 || ty < 0 || tx >= w || ty >= h || !l->m[ty * w + tx]) continue;
            float g = q / (1 + a * a + b * b); const uint8_t *s = l->c + 3 * ((sy + b) * w + sx + a); float *o = acc + 4 * (ty * w + tx);
            o[0] += g * s[0]; o[1] += g * s[1]; o[2] += g * s[2]; o[3] += g;
        }
    }
    for (int i = 0; i < w * h; i++) if (l->m[i] && acc[4 * i + 3] > 0) for (int c = 0; c < 3; c++) l->c[3 * i + c] = (uint8_t)(acc[4 * i + c] / acc[4 * i + 3] + 0.5f);
    free(acc);
}
/// A smooth first guess: the edge colours spread inwards.
static void spread(Level *l) {
    int w = l->w, h = l->h, left = 1; uint8_t *known = malloc((size_t)w * h), *next = malloc((size_t)w * h); if (!known || !next) { free(known); free(next); return; }
    for (int i = 0; i < w * h; i++) known[i] = !l->m[i];
    for (int guard = 0; left && guard < w + h; guard++) {
        left = 0; memcpy(next, known, (size_t)w * h);
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { int i = y * w + x; if (known[i]) continue;
            int s[3] = {0, 0, 0}, n = 0;
            for (int b = -1; b <= 1; b++) for (int a = -1; a <= 1; a++) { int tx = x + a, ty = y + b; if (tx < 0 || ty < 0 || tx >= w || ty >= h || !known[ty * w + tx]) continue; const uint8_t *q = l->c + 3 * (ty * w + tx); s[0] += q[0]; s[1] += q[1]; s[2] += q[2]; n++; }
            if (n) { for (int c = 0; c < 3; c++) l->c[3 * i + c] = (uint8_t)(s[c] / n); next[i] = 1; } else left = 1; }
        memcpy(known, next, (size_t)w * h);
    }
    free(known); free(next);
}
void sc_fill(uint8_t *px, int w, int h, int stride, uint8_t *hole) {
    int x0 = w, y0 = h, x1 = -1, y1 = -1;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (hole[y * w + x] == 1) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
    if (x1 < 0) return;
    // Only the surroundings matter: as much again on every side.
    int mx = (x1 - x0 + 1) + 24, my = (y1 - y0 + 1) + 24, side = mx > my ? mx : my;
    x0 = clampi(x0 - side, 0, w - 1); x1 = clampi(x1 + side, 0, w - 1); y0 = clampi(y0 - side, 0, h - 1); y1 = clampi(y1 + side, 0, h - 1);
    Level L[12]; memset(L, 0, sizeof L); int n = 1, cw = x1 - x0 + 1, ch = y1 - y0 + 1; uint32_t seed = 2463534242u;
    if (cw < 4 * P || ch < 4 * P || !make(&L[0], cw, ch)) { drop(&L[0]); return; }
    for (int y = 0; y < ch; y++) for (int x = 0; x < cw; x++) { const uint8_t *s = px + (y + y0) * stride + 4 * (x + x0); memcpy(L[0].c + 3 * (y * cw + x), s, 3); L[0].m[y * cw + x] = hole[(y + y0) * w + x + x0] == 1; }
    while (n < 11 && (L[n - 1].w < L[n - 1].h ? L[n - 1].w : L[n - 1].h) > 44) {
        Level *a = &L[n - 1], *b = &L[n]; if (!make(b, a->w / 2, a->h / 2)) { drop(b); break; }
        for (int y = 0; y < b->h; y++) for (int x = 0; x < b->w; x++) {
            int s[3] = {0, 0, 0}, k = 0;
            for (int j = 0; j < 2; j++) for (int i = 0; i < 2; i++) { int q = (2 * y + j) * a->w + 2 * x + i; if (a->m[q]) continue; s[0] += a->c[3 * q]; s[1] += a->c[3 * q + 1]; s[2] += a->c[3 * q + 2]; k++; }
            int q = y * b->w + x; if (k) for (int c = 0; c < 3; c++) b->c[3 * q + c] = (uint8_t)(s[c] / k); else b->m[q] = 1;
        }
        n++;
    }
    int *todo = malloc((size_t)cw * ch * sizeof(int)), *good = malloc((size_t)cw * ch * sizeof(int));
    for (int v = n - 1; v >= 0 && todo && good; v--) {
        Level *l = &L[v]; int W = l->w, H = l->h, k = 0, g = 0; prepare(l);
        for (int i = 0; i < W * H; i++) if (!l->bad[i]) good[g++] = i;
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            int near = 0; for (int b = -P; b <= P && !near; b++) for (int a = -P; a <= P; a++) { int tx = x + a, ty = y + b; if (tx >= 0 && ty >= 0 && tx < W && ty < H && l->m[ty * W + tx]) { near = 1; break; } }
            l->nd[y * W + x] = near ? 0 : -1; if (near) todo[k++] = y * W + x;
        }
        if (!g) { spread(l); if (v > 0) { Level *f = &L[v - 1]; for (int y = 0; y < f->h; y++) for (int x = 0; x < f->w; x++) if (f->m[y * f->w + x]) memcpy(f->c + 3 * (y * f->w + x), l->c + 3 * (clampi(y / 2, 0, H - 1) * W + clampi(x / 2, 0, W - 1)), 3); } continue; }
        int first = v == n - 1 || (v + 1 < n && L[v + 1].nd == NULL);
        if (v == n - 1) spread(l);
        for (int q = 0; q < k; q++) {
            int i = todo[q], x = i % W, y = i / W, sx = -1, sy = -1;
            if (!first) { Level *u = &L[v + 1]; int j = clampi(y / 2, 0, u->h - 1) * u->w + clampi(x / 2, 0, u->w - 1); if (u->nd[j] >= 0 && u->nx[j] > 0) { sx = clampi(u->nx[j] * 2 + x % 2, P, W - P - 1); sy = clampi(u->ny[j] * 2 + y % 2, P, H - P - 1); if (l->bad[sy * W + sx]) sx = -1; } }
            if (sx < 0) { int r = good[rnd(&seed) % g]; sx = r % W; sy = r / W; }
            l->nx[i] = sx; l->ny[i] = sy;
        }
        int rounds = v == n - 1 ? 14 : v > 1 ? 6 : v == 1 ? 3 : 2;
        for (int r = 0; r < rounds; r++) { match(l, todo, k, v == 0 ? 1 : 3, &seed); vote(l, todo, k, v == 0 ? 60 : 200); }
        if (v > 0) { Level *f = &L[v - 1]; for (int y = 0; y < f->h; y++) for (int x = 0; x < f->w; x++) if (f->m[y * f->w + x]) memcpy(f->c + 3 * (y * f->w + x), l->c + 3 * (clampi(y / 2, 0, H - 1) * W + clampi(x / 2, 0, W - 1)), 3); }
    }
    if (todo && good) for (int y = 0; y < ch; y++) for (int x = 0; x < cw; x++) if (L[0].m[y * cw + x]) { memcpy(px + (y + y0) * stride + 4 * (x + x0), L[0].c + 3 * (y * cw + x), 3); hole[(y + y0) * w + x + x0] = 2; }
    free(todo); free(good); for (int i = 0; i < n; i++) drop(&L[i]);
}

float sc_borrow(uint8_t *px, uint8_t *hole, const uint8_t *src, const uint8_t *src_hole, int w, int h, int stride, float dx, float dy, float turn, float limit) {
    int x0 = w, y0 = h, x1 = -1, y1 = -1;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (hole[y * w + x] == 1) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
    if (x1 < 0) return -1;
    float c = cosf(turn), s = sinf(turn), mx = w * 0.5f, my = h * 0.5f; const int R = 14;
    int a0 = clampi(x0 - R, 0, w - 1), a1 = clampi(x1 + R, 0, w - 1), b0 = clampi(y0 - R, 0, h - 1), b1 = clampi(y1 + R, 0, h - 1), n = 0, cap = 6000;
    int *rx = malloc(cap * sizeof(int)), *ry = malloc(cap * sizeof(int)); if (!rx || !ry) { free(rx); free(ry); return -1; }
    // The ring just outside the hole, thinned to a few thousand points.
    int peri = 2 * (a1 - a0 + b1 - b0) * R, skip = peri / cap + 1, q = 0;
    for (int y = b0; y <= b1; y++) for (int x = a0; x <= a1; x++) {
        if (hole[y * w + x]) continue; int ex = x < x0 ? x0 - x : x > x1 ? x - x1 : 0, ey = y < y0 ? y0 - y : y > y1 ? y - y1 : 0; if (!ex && !ey) { if (n >= cap || q++ % (skip * 4)) continue; } else if (n >= cap || q++ % skip) continue;
        rx[n] = x; ry[n] = y; n++;
    }
    float best = 1e9f, off[3] = {0, 0, 0}, bx = 0, by = 0;
    for (int pass = 0; pass < 2; pass++) {
        float cx = bx, cy = by; int span = pass ? 2 : 5; float unit = pass ? 0.34f : 1;
        for (int j = -span; j <= span; j++) for (int i = -span; i <= span; i++) {
            float ox = cx + i * unit, oy = cy + j * unit, sum[3] = {0, 0, 0}, sq = 0; int k = 0; const int hop = pass ? 1 : 3;
            for (int t = 0; t < n; t += hop) {
                float ux = rx[t] - mx, uy = ry[t] - my, fx = ux * c - uy * s + mx + dx + ox, fy = ux * s + uy * c + my + dy + oy; int ix = (int)floorf(fx), iy = (int)floorf(fy);
                if (ix < 0 || iy < 0 || ix >= w - 1 || iy >= h - 1 || src_hole[iy * w + ix] == 1 || src_hole[(iy + 1) * w + ix + 1] == 1) continue;
                float ax = fx - ix, ay = fy - iy; const uint8_t *p = src + iy * stride + 4 * ix, *d = px + ry[t] * stride + 4 * rx[t];
                for (int z = 0; z < 3; z++) { float v = (p[z] * (1 - ax) + p[4 + z] * ax) * (1 - ay) + (p[stride + z] * (1 - ax) + p[stride + 4 + z] * ax) * ay, e = d[z] - v; sum[z] += e; sq += e * e; }
                k++;
            }
            if (k * hop < n / 4 || k < 20) continue;
            float e = sq / k; for (int z = 0; z < 3; z++) { float m = sum[z] / k; e -= m * m; } e = sqrtf(e < 0 ? 0 : e / 3);
            if (e < best) { best = e; bx = ox; by = oy; for (int z = 0; z < 3; z++) off[z] = sum[z] / k; }
        }
        if (best > 1e8f) break;
    }
    free(rx); free(ry);
    if (best > 1e8f) return -1;
    if (best > limit) return best;
    for (int z = 0; z < 3; z++) off[z] = off[z] < -30 ? -30 : off[z] > 30 ? 30 : off[z];
    for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) {
        if (hole[y * w + x] != 1) continue;
        float ux = x - mx, uy = y - my, fx = ux * c - uy * s + mx + dx + bx, fy = ux * s + uy * c + my + dy + by; int ix = (int)floorf(fx), iy = (int)floorf(fy);
        if (ix < 0 || iy < 0 || ix >= w - 1 || iy >= h - 1 || src_hole[iy * w + ix] == 1 || src_hole[iy * w + ix + 1] == 1 || src_hole[(iy + 1) * w + ix] == 1 || src_hole[(iy + 1) * w + ix + 1] == 1) continue;
        float ax = fx - ix, ay = fy - iy; const uint8_t *p = src + iy * stride + 4 * ix; uint8_t *d = px + y * stride + 4 * x;
        for (int z = 0; z < 3; z++) { float v = (p[z] * (1 - ax) + p[4 + z] * ax) * (1 - ay) + (p[stride + z] * (1 - ax) + p[stride + 4 + z] * ax) * ay + off[z]; d[z] = (uint8_t)(v < 0 ? 0 : v > 255 ? 255 : v + 0.5f); }
        hole[y * w + x] = 2;
    }
    return best;
}

void sc_feather(uint8_t *px, const uint8_t *orig, const uint8_t *hole, int w, int h, int stride, int r) {
    if (r < 1) return;
    uint8_t *d = malloc((size_t)w * h); if (!d) return;       // distance to the nearest untouched pixel, up to r + 1
    for (int i = 0; i < w * h; i++) d[i] = hole[i] ? (uint8_t)(r + 1) : 0;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { int i = y * w + x; if (x && d[i - 1] + 1 < d[i]) d[i] = d[i - 1] + 1; if (y && d[i - w] + 1 < d[i]) d[i] = d[i - w] + 1; }
    for (int y = h - 1; y >= 0; y--) for (int x = w - 1; x >= 0; x--) { int i = y * w + x; if (x < w - 1 && d[i + 1] + 1 < d[i]) d[i] = d[i + 1] + 1; if (y < h - 1 && d[i + w] + 1 < d[i]) d[i] = d[i + w] + 1; }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { int k = d[y * w + x]; if (!k || k > r) continue; uint8_t *p = px + y * stride + 4 * x; const uint8_t *o = orig + y * stride + 4 * x; for (int z = 0; z < 3; z++) p[z] = (uint8_t)((p[z] * k + o[z] * (r + 1 - k)) / (r + 1)); }
    free(d);
}
