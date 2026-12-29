#include "tuning_core.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

#define NF 32768
#define MAXPK 80
#define PI 3.14159265358979323846

struct tc_ctx {
    double re[NF], im[NF], win[NF], cs[NF / 2], sn[NF / 2];
    float mag[NF / 2], bg[NF / 2];   // bg: slowly learned steady background (hum, fans)
    int warm;
};

typedef struct { double f, a; } peak;

static double clampd(double v, double a, double b) { return v < a ? a : (v > b ? b : v); }
static double et(int key, double a4) { return a4 * pow(2.0, (key - 48) / 12.0); }
static double cents_of(double f, double ref) { return 1200.0 * log2(f / ref); }
static double sig(double x) { return 1.0 / (1.0 + exp(-x)); }

tc_ctx *tc_create(void) {
    tc_ctx *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    for (int i = 0; i < NF; i++) c->win[i] = 0.5 - 0.5 * cos(2 * PI * i / NF);
    for (int i = 0; i < NF / 2; i++) { c->cs[i] = cos(2 * PI * i / NF); c->sn[i] = -sin(2 * PI * i / NF); }
    return c;
}
void tc_destroy(tc_ctx *c) { free(c); }

static void fft(tc_ctx *c) {
    double *re = c->re, *im = c->im;
    for (int i = 1, j = 0; i < NF; i++) {
        int bit = NF >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) { double t = re[i]; re[i] = re[j]; re[j] = t; t = im[i]; im[i] = im[j]; im[j] = t; }
    }
    for (int len = 2; len <= NF; len <<= 1) {
        int h = len / 2, st = NF / len;
        for (int i = 0; i < NF; i += len)
            for (int k = 0; k < h; k++) {
                double wr = c->cs[k * st], wi = c->sn[k * st];
                int a = i + k, b = a + h;
                double tr = re[b] * wr - im[b] * wi, ti = re[b] * wi + im[b] * wr;
                re[b] = re[a] - tr; im[b] = im[a] - ti; re[a] += tr; im[a] += ti;
            }
    }
}

static void spectrum(tc_ctx *c, const float *x) {   // x: NF samples
    for (int i = 0; i < NF; i++) { c->re[i] = x[i] * c->win[i]; c->im[i] = 0; }
    fft(c);
    for (int i = 0; i < NF / 2; i++) c->mag[i] = (float)(sqrt(c->re[i] * c->re[i] + c->im[i] * c->im[i]) * 4.0 / NF);
}

// ---- inharmonicity ---------------------------------------------------------
// Average-piano shape: a bass-bridge and a treble-bridge branch, both
// exponential in key number (form used by Rigaud, David & Daudet, 2013).
double tc_default_B(int key) {
    double m = key + 21;
    return exp(-0.0847 * m - 5.82) + exp(0.0926 * m - 13.64);
}

void tc_fill_B(const double *meas, double *out) {
    double base[TC_KEYS], smooth[TC_KEYS];
    for (int k = 0; k < TC_KEYS; k++) base[k] = log(tc_default_B(k));
    for (int k = 0; k < TC_KEYS; k++) {
        double sw = 0.02, sr = 0;                 // weak pull to the average piano
        for (int j = 0; j < TC_KEYS; j++) if (meas[j] > 0) {
            double d = (j - k) / 5.0, far = (j - k) / 18.0;
            double w = exp(-0.5 * d * d) + 0.05 * exp(-0.5 * far * far);
            sr += w * clampd(log(meas[j]) - base[j], -2.5, 2.5); sw += w;
        }
        smooth[k] = base[k] + sr / sw;
    }
    for (int k = 0; k < TC_KEYS; k++) {
        double v = smooth[k];
        // Keep a key's own value, unless it is implausibly far from its neighbours.
        if (meas[k] > 0) v += clampd(log(meas[k]) - smooth[k], -0.5, 0.5);
        out[k] = exp(v);
    }
}

static double inh(double B, int n) { return 600.0 * log2((1 + B * n * n) / (1 + B)); }

double tc_partial_freq(int key, int n, double a4, double cents, double B) {
    return et(key, a4) * n * pow(2.0, (cents + inh(B, n)) / 1200.0);
}

// ---- stretch curve: weighted least squares over coincident partials ---------
static void add_pair(double A[TC_KEYS][TC_KEYS + 1], const double *B, int lo, int hi,
                     int p, int q, double w) {
    if (hi >= TC_KEYS || w < 1e-4) return;
    // cents gap between partial q of hi and partial p of lo, before offsets
    double g = 100.0 * (hi - lo) + 1200.0 * log2((double)q / p) + inh(B[hi], q) - inh(B[lo], p);
    A[hi][hi] += w; A[lo][lo] += w; A[hi][lo] -= w; A[lo][hi] -= w;
    A[hi][TC_KEYS] -= w * g; A[lo][TC_KEYS] += w * g;
}

void tc_curve(const double *B, const tc_style *s, double *c) {
    static const double lam = 12.0;
    double (*A)[TC_KEYS + 1] = calloc(TC_KEYS, sizeof *A);
    if (!A) { for (int k = 0; k < TC_KEYS; k++) c[k] = 0; return; }
    for (int k = 0; k < TC_KEYS; k++) {
        double mid = (k - 34) / 13.0;
        add_pair(A, B, k, k + 12, 2, 1, 0.02 + s->oct21 * sig((k - 44) / 4.0));
        add_pair(A, B, k, k + 12, 4, 2, s->oct42 * exp(-0.5 * mid * mid));
        add_pair(A, B, k, k + 12, 6, 3, s->oct63 * sig((26 - k) / 4.0));
        add_pair(A, B, k, k + 12, 10, 5, s->oct105 * sig((13 - k) / 3.0));
        add_pair(A, B, k, k + 19, 3, 1, s->twelfth31 * sig((k - 14) / 5.0));
        add_pair(A, B, k, k + 24, 4, 1, s->dbl41 * sig((k - 26) / 5.0));
        add_pair(A, B, k, k + 5, 4, 3, s->fourth43 * sig((k - 20) / 4.0));
        add_pair(A, B, k, k + 7, 3, 2, s->fifth32 * sig((k - 20) / 4.0));
        add_pair(A, B, k, k + 7, 6, 4, s->fifth32 * sig((32 - k) / 4.0));
        add_pair(A, B, k, k + 31, 6, 1, s->nineteenth61 * sig((k - 8) / 4.0));
        add_pair(A, B, k, k + 36, 8, 1, s->triple81 * sig((k - 8) / 4.0));
    }
    for (int k = 1; k < TC_KEYS - 1; k++) {       // smoothness
        int i[3] = {k - 1, k, k + 1}; double v[3] = {1, -2, 1};
        for (int a = 0; a < 3; a++) for (int b = 0; b < 3; b++) A[i[a]][i[b]] += lam * v[a] * v[b];
    }
    A[48][48] += 1e7;                             // A4 is fixed
    for (int i = 0; i < TC_KEYS; i++) {           // elimination (positive definite)
        double d = A[i][i];
        for (int r = i + 1; r < TC_KEYS; r++) {
            double m = A[r][i] / d;
            if (m == 0) continue;
            for (int j = i; j <= TC_KEYS; j++) A[r][j] -= m * A[i][j];
        }
    }
    for (int i = TC_KEYS - 1; i >= 0; i--) {
        double v = A[i][TC_KEYS];
        for (int j = i + 1; j < TC_KEYS; j++) v -= A[i][j] * c[j];
        c[i] = v / A[i][i];
    }
    double c0 = c[48];
    for (int k = 0; k < TC_KEYS; k++) {
        c[k] -= c0;
        if (k > 48) { double u = (k - 48) / 39.0; c[k] += s->extra_treble * u * u; }
        else { double u = (48 - k) / 48.0; c[k] -= s->extra_bass * u * u; }
    }
    free(A);
}

// ---- frequency measurement --------------------------------------------------
// Compare the phase of one frequency in two overlapping windows ending at `end`.
static double refine(const float *end, int N, int H, double fs, double f, double *amp) {
    for (int it = 0; it < 2; it++) {
        double ph[2], a = 0;
        for (int s = 0; s < 2; s++) {
            const float *x = end - N - H + s * H;
            double w = 2 * PI * f / fs, cr = cos(w), ci = -sin(w);
            double p0 = -fmod(w * s * H, 2 * PI), r = cos(p0), i = sin(p0), sr = 0, si = 0;
            double hc = cos(2 * PI / N), hs = sin(2 * PI / N), wr = 1, wi = 0;
            for (int n = 0; n < N; n++) {
                double v = x[n] * (0.5 - 0.5 * wr);
                sr += v * r; si += v * i;
                double t = r * cr - i * ci; i = r * ci + i * cr; r = t;
                t = wr * hc - wi * hs; wi = wr * hs + wi * hc; wr = t;
            }
            ph[s] = atan2(si, sr); a = sqrt(sr * sr + si * si) * 4.0 / N;
        }
        double d = ph[1] - ph[0];
        while (d > PI) d -= 2 * PI;
        while (d < -PI) d += 2 * PI;
        f += d * fs / (2 * PI * H);
        *amp = a;
    }
    return f;
}

// Strongest frequency within +-tol cents of f in the single short window.
static double scan(const float *x, int N, double fs, double f, double tol, double *amp) {
    double lo = f * pow(2, -tol / 1200), hi = f * pow(2, tol / 1200), st = fs / N / 4, bf = 0, prev = 0, pp = 0;
    *amp = 0;
    for (double g = lo - st; g <= hi + 2 * st; g += st) {
        double w = 2 * PI * g / fs, k = 2 * cos(w), s1 = 0, s2 = 0;     // Goertzel
        double hc = cos(2 * PI / N), hs = sin(2 * PI / N), wr = 1, wi = 0;
        for (int n = 0; n < N; n++) {
            double s0 = x[n] * (0.5 - 0.5 * wr) + k * s1 - s2; s2 = s1; s1 = s0;
            double t = wr * hc - wi * hs; wi = wr * hs + wi * hc; wr = t;
        }
        double a = sqrt(fmax(0, s1 * s1 + s2 * s2 - k * s1 * s2)) * 4.0 / N;
        if (prev > pp && prev >= a && prev > *amp) { *amp = prev; bf = g - st; }
        pp = prev; prev = a;
    }
    return bf;
}

static double interp_peak(const tc_ctx *c, int i, double fs) {
    double a = log(c->mag[i - 1] + 1e-12), b = log(c->mag[i] + 1e-12), d = log(c->mag[i + 1] + 1e-12);
    double den = a - 2 * b + d, o = fabs(den) < 1e-12 ? 0 : 0.5 * (a - d) / den;
    return (i + clampd(o, -0.5, 0.5)) * fs / NF;
}

static int cmpf(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return (x > y) - (x < y); }
static int cmpp(const void *a, const void *b) { double x = ((const peak *)a)->a, y = ((const peak *)b)->a; return (x < y) - (x > y); }

static double median(const double *v, int n) {
    double t[64]; if (n > 64) n = 64; if (n < 1) return 0;
    memcpy(t, v, n * sizeof *t); qsort(t, n, sizeof *t, cmpf);
    return n & 1 ? t[n / 2] : 0.5 * (t[n / 2 - 1] + t[n / 2]);
}

// Noise floor around bin i: median of 33 sampled magnitudes.
static double floor_at(const tc_ctx *c, int i) {
    double v[33]; int n = 0;
    int step = i < 400 ? 2 : 6;
    for (int j = -16; j <= 16; j++) { int q = i + j * step; if (q > 3 && q < NF / 2) v[n++] = c->mag[q]; }
    return median(v, n) + 1e-9;
}

// Falls at once, rises about 0.3 dB/s, so held notes barely affect it.
static void learn_background(tc_ctx *c) {
    for (int i = 0; i < NF / 2; i++) {
        float m = c->mag[i], b = c->bg[i] * 1.003f + 1e-9f;
        c->bg[i] = c->warm && b < m ? b : m;
    }
    c->warm = 1;
}
static int above_bg(const tc_ctx *c, int i) {
    float b = c->bg[i - 1] > c->bg[i + 1] ? c->bg[i - 1] : c->bg[i + 1];
    if (c->bg[i] > b) b = c->bg[i];
    return c->mag[i] > 3 * b;
}

static int find_peaks(const tc_ctx *c, double fs, peak *out) {
    peak *all = malloc(sizeof(peak) * (NF / 4)); if (!all) return 0;
    int n = 0, lo = (int)(24 * NF / fs), hi = (int)(fmin(12500, fs * 0.45) * NF / fs);
    double mx = 0;
    for (int i = lo; i < hi; i++) if (c->mag[i] > mx && above_bg(c, i)) mx = c->mag[i];
    for (int i = lo; i < hi; i++) {
        float m = c->mag[i];
        if (m > mx * 0.002 && m >= c->mag[i - 1] && m > c->mag[i + 1] && m >= c->mag[i - 2] && m > c->mag[i + 2]
            && above_bg(c, i) && m > 5 * floor_at(c, i) && n < NF / 4) { all[n].f = interp_peak(c, i, fs); all[n++].a = m; }
    }
    qsort(all, n, sizeof *all, cmpp);
    if (n > MAXPK) n = MAXPK;
    memcpy(out, all, n * sizeof *all); free(all);
    return n;
}

static int partial_limit(int key) { return key < 28 ? 16 : key < 40 ? 12 : key < 52 ? 8 : key < 64 ? 6 : 4; }

static double score(const peak *p, int np, double total, int key, double f1, double B, double fmax) {
    int lim = partial_limit(key); double got = 0, miss = 0, mw = 0;
    char used[MAXPK] = {0};
    for (int n = 1; n <= lim; n++) {
        double f = f1 * n * pow(2.0, inh(B, n) / 1200.0);
        if (f > fmax) break;
        double tol = 14 + 0.6 * inh(B, n), best = 0; int bi = -1;
        for (int i = 0; i < np; i++) if (!used[i]) {
            double d = fabs(cents_of(p[i].f, f));
            if (d < tol) { double v = sqrt(p[i].a) * (1 - 0.5 * d / tol); if (v > best) { best = v; bi = i; } }
        }
        double w = 1.0 / sqrt(n);
        if (key < 16 && n <= 2) w *= 0.15; else if (key < 28 && n == 1) w *= 0.3;
        mw += w;
        if (bi >= 0) { used[bi] = 1; got += best; } else miss += w;
    }
    return mw > 0 ? got / total - 0.65 * miss / mw : -1;
}

// Least squares of (f/n)^2 = F^2 (1 + B n^2), dropping outliers.
static int fit(int *pn, double *pf, double *pa, int *cnt, double *F, double *B) {
    int n = *cnt;
    for (;;) {
        double sw = 0, sx = 0, sy = 0, sxx = 0, sxy = 0, ref = pf[0] / pn[0]; ref *= ref;
        if (n < 2) return 0;
        for (int i = 0; i < n; i++) {
            double X = (double)pn[i] * pn[i], Y = pf[i] / pn[i]; Y = Y * Y / ref;
            double w = 0.15 + pow(pa[i], 0.3);
            sw += w; sx += w * X; sy += w * Y; sxx += w * X * X; sxy += w * X * Y;
        }
        double den = sw * sxx - sx * sx; if (den <= 0) return 0;
        double sl = (sw * sxy - sx * sy) / den, ic = (sy - sl * sx) / sw;
        if (ic <= 0) return 0;
        *F = sqrt(ic * ref); *B = sl / ic;
        double res[TC_MAXP]; int wi = 0;
        for (int i = 0; i < n; i++) {
            double m = 1 + *B * pn[i] * pn[i]; if (m <= 0) return 0;
            res[i] = fabs(cents_of(pf[i], *F * pn[i] * sqrt(m)));
            if (res[i] > res[wi]) wi = i;
        }
        if (n < 4 || res[wi] < 2.0 || res[wi] < 3 * median(res, n)) { *cnt = n; return 1; }
        for (int i = wi; i < n - 1; i++) { pn[i] = pn[i + 1]; pf[i] = pf[i + 1]; pa[i] = pa[i + 1]; }
        n--;
    }
}

// Which partials to listen to in each register when judging pitch.
static double partial_pref(int key, int n) {
    double centre = key < 12 ? 6 : key < 24 ? 5 : key < 34 ? 4 : key < 44 ? 3 : key < 56 ? 1.6 : 1;
    double d = log2(n / centre) / 0.55;
    return exp(-0.5 * d * d);
}

void tc_analyze(tc_ctx *c, const float *x, double fs, double a4, const double *target,
                const double *B, int lo, int hi, double range, tc_result *r) {
    memset(r, 0, sizeof *r); r->key = -1;
    const float *end = x + TC_FRAME;
    double e = 0;
    for (int i = TC_FRAME - 8192; i < TC_FRAME; i++) e += (double)x[i] * x[i];
    r->level_db = 10 * log10(e / 8192 + 1e-12);
    spectrum(c, end - NF);
    learn_background(c);
    peak pk[MAXPK]; int np = find_peaks(c, fs, pk);
    if (np == 0) return;
    double total = 0; for (int i = 0; i < np; i++) total += sqrt(pk[i].a);
    double fmax = fmin(12000, fs * 0.45);
    if (lo < 0) lo = 0;
    if (hi > TC_KEYS - 1) hi = TC_KEYS - 1;

    double best = -9, bf = 0; int bk = -1;
    int top = np < 14 ? np : 14;
    for (int k = lo; k <= hi; k++) {
        double t = et(k, a4) * pow(2, target[k] / 1200);
        int lim = partial_limit(k); if (lim > 10) lim = 10;
        for (int n = 1; n <= lim; n++) {
            double fn = t * n * pow(2, inh(B[k], n) / 1200);
            if (fn > fmax) break;
            for (int i = 0; i < top; i++) {
                double d = cents_of(pk[i].f, fn);
                if (fabs(d) > range) continue;
                double f1 = t * pow(2, d / 1200);
                double s = score(pk, np, total, k, f1, B[k], fmax) - 0.0006 * fabs(d);
                if (s > best) { best = s; bk = k; bf = f1; }
            }
        }
    }
    if (bk < 0 || best < 0.12) return;

    // Follow the partials upward, updating the fit on the way.
    int N = bk < 28 ? 32768 : bk < 52 ? 16384 : bk < 76 ? 8192 : 4096, H = N / 4;
    if (bk >= 72) {   // the top fades fast: measure right after the hammer strike
        double top_e = -1; const float *at = end - N - H;
        for (const float *q = end - NF; q + 512 <= end; q += 256) {
            double v = 0; for (int i = 0; i < 512; i++) v += (double)q[i] * q[i];
            if (v > top_e) { top_e = v; at = q + 512; }
        }
        if (at + N + H < end) end = at + N + H;
    }
    double F = bf / sqrt(1 + B[bk]), b = B[bk], amax = 0;
    int cnt = 0, lim = partial_limit(bk);
    for (int n = 1; n <= lim; n++) {
        double f = F * n * sqrt(1 + b * n * n);
        if (f > fmax) break;
        double tol = cnt >= 4 ? 12 : 16 + 0.5 * inh(b, n);
        int i0 = (int)ceil(f * pow(2, -tol / 1200) * NF / fs) - 1, i1 = (int)(f * pow(2, tol / 1200) * NF / fs) + 1, bi = -1;
        if (i0 < 3) i0 = 3;
        if (i1 > NF / 2 - 3) i1 = NF / 2 - 3;
        for (int i = i0; i <= i1; i++)
            if (c->mag[i] >= c->mag[i - 1] && c->mag[i] > c->mag[i + 1] && (bi < 0 || c->mag[i] > c->mag[bi])) bi = i;
        double a, g;
        if (bk >= 72) {
            g = scan(end - N - H, N, fs, f, 45, &a);
            if (g <= 0 || a < 8 * floor_at(c, (int)(g * NF / fs))) continue;
        } else {
            if (bi < 0 || !above_bg(c, bi) || c->mag[bi] < 4 * floor_at(c, bi)) continue;
            g = interp_peak(c, bi, fs);
        }
        double q = refine(end, N, H, fs, g, &a);
        if (fabs(q - g) > 1.2 * fs / N || a < 1e-6) continue;
        r->pn[cnt] = n; r->pf[cnt] = q; r->pa[cnt] = a; cnt++;
        if (a > amax) amax = a;
        if (cnt >= 4) {
            int tn[TC_MAXP], tc = cnt; double tf[TC_MAXP], ta[TC_MAXP], Fn, Bn;
            memcpy(tn, r->pn, sizeof tn); memcpy(tf, r->pf, sizeof tf); memcpy(ta, r->pa, sizeof ta);
            for (int i = 0; i < tc; i++) ta[i] /= amax;
            if (fit(tn, tf, ta, &tc, &Fn, &Bn) && Bn > 0.2 * B[bk] && Bn < 5 * B[bk]) { F = Fn; b = Bn; }
        }
    }
    // In the treble only the first partial gives a trustworthy pitch.
    if (cnt > 0 && bk >= 56 && r->pn[0] != 1) { r->count = 0; return; }
    if (cnt == 0 || (bk < 28 && cnt < 4)) return;   // hum has few partials, bass strings many
    for (int i = 0; i < cnt; i++) r->pa[i] /= amax;
    double Fn, Bn; int need = bk >= 70 ? 2 : 3;
    if (cnt >= need && fit(r->pn, r->pf, r->pa, &cnt, &Fn, &Bn) && cnt >= need
        && r->pn[cnt - 1] >= need && Bn > 0.15 * B[bk] && Bn < 7 * B[bk]) { r->B = Bn; F = Fn; b = Bn; }
    r->count = cnt; r->key = bk; r->f1 = F * sqrt(1 + b);
    r->confidence = clampd((best - 0.12) / 0.6, 0, 1);

    double sw = 0, sc = 0, wm = -1;
    for (int i = 0; i < cnt; i++) {
        double tf = tc_partial_freq(bk, r->pn[i], a4, target[bk], B[bk]);
        double w = partial_pref(bk, r->pn[i]) * sqrt(r->pa[i]) + 1e-6;
        sw += w; sc += w * cents_of(r->pf[i], tf);
        if (w > wm) { wm = w; r->main_partial = r->pn[i]; r->main_freq = r->pf[i]; }
    }
    r->cents = sc / sw;
    r->beat_hz = r->main_freq * (1 - pow(2, -r->cents / 1200));
}

void tc_spectrum(const tc_ctx *c, double fs, double f0, double f1, float *out, int n) {
    double mx = 1e-9, step = pow(f1 / f0, 1.0 / n), f = f0;
    for (int i = 4; i < NF / 2; i++) if (c->mag[i] > mx) mx = c->mag[i];
    for (int b = 0; b < n; b++, f *= step) {
        int i = (int)(f * NF / fs), j = (int)(f * step * NF / fs);
        double m = 0;
        for (; i <= j && i < NF / 2; i++) if (i >= 0 && c->mag[i] > m) m = c->mag[i];
        out[b] = (float)(20 * log10(m / mx + 1e-6));
    }
}

double tc_zoom(const float *x, double fs, double f0, double span, float *out, int n) {
    enum { BL = 64, M = TC_FRAME / BL };
    double zr[M], zi[M], w = 2 * PI * f0 / fs, cr = cos(w), ci = -sin(w), r = 1, i = 0;
    for (int m = 0; m < M; m++) {                 // shift f0 to zero and thin out
        double a = 0, b = 0;
        for (int j = 0; j < BL; j++) {
            double v = x[m * BL + j]; a += v * r; b += v * i;
            double t = r * cr - i * ci; i = r * ci + i * cr; r = t;
        }
        double h = 0.5 - 0.5 * cos(2 * PI * (m + 0.5) / M); zr[m] = a * h; zi[m] = b * h;
        double g = 1 / sqrt(r * r + i * i); r *= g; i *= g;
    }
    double mx = 1e-12;
    for (int k = 0; k < n; k++) {
        double c = span * (2.0 * k / (n - 1) - 1), d = f0 * (pow(2, c / 1200) - 1);
        double u = 2 * PI * d * BL / fs, ur = cos(u), ui = -sin(u), pr = 1, pi = 0, sr = 0, si = 0;
        for (int m = 0; m < M; m++) {
            sr += zr[m] * pr - zi[m] * pi; si += zr[m] * pi + zi[m] * pr;
            double t = pr * ur - pi * ui; pi = pr * ui + pi * ur; pr = t;
        }
        double a = sqrt(sr * sr + si * si) * 4.0 / TC_FRAME; out[k] = (float)a; if (a > mx) mx = a;
    }
    for (int k = 0; k < n; k++) out[k] = (float)(20 * log10(out[k] / mx + 1e-6));
    return mx;
}

double tc_measure_tone(tc_ctx *c, const float *x, double fs, double guess) {
    spectrum(c, x + TC_FRAME - NF);
    int i0 = (int)(guess * 0.985 * NF / fs), i1 = (int)(guess * 1.015 * NF / fs) + 1, b = -1;
    if (i0 < 3 || i1 > NF / 2 - 3) return 0;
    for (int i = i0; i <= i1; i++) if (c->mag[i] >= c->mag[i - 1] && c->mag[i] > c->mag[i + 1] && (b < 0 || c->mag[i] > c->mag[b])) b = i;
    if (b < 0 || c->mag[b] < 10 * floor_at(c, b)) return 0;
    double a; return refine(x + TC_FRAME, NF, NF / 4, fs, interp_peak(c, b, fs), &a);
}

// ---- steady readings --------------------------------------------------------
void tc_tracker_reset(tc_tracker *t) { memset(t, 0, sizeof *t); t->key = -1; }

int tc_tracker_push(tc_tracker *t, const tc_result *r, double *cents, double *B) {
    if (r->key < 0) { if (++t->missed > (t->key >= 72 ? 30 : 2)) tc_tracker_reset(t); return 0; }
    t->missed = 0;
    if (r->key != t->key) { tc_tracker_reset(t); t->key = r->key; }
    if (t->n == 24) { memmove(t->cents, t->cents + 1, 23 * sizeof(double)); t->n--; }
    t->cents[t->n++] = r->cents;
    if (r->B > 0) {
        if (t->nB == 24) { memmove(t->lnB, t->lnB + 1, 23 * sizeof(double)); t->nB--; }
        t->lnB[t->nB++] = log(r->B);
    }
    int need = t->key >= 60 ? 3 : 5; if (t->n < need) return 0;
    const double *v = t->cents + t->n - need;
    double mn = v[0], mx = v[0];
    for (int i = 1; i < need; i++) { if (v[i] < mn) mn = v[i]; if (v[i] > mx) mx = v[i]; }
    if (mx - mn > (t->key < 12 || t->key > 72 ? 6 : 3)) return 0;
    *cents = median(v, need);
    *B = t->nB >= 3 ? exp(median(t->lnB, t->nB)) : 0;
    return 1;
}

void tc_overpull(const double *dev, const int *has, double strength, double cap, int wound, double *out) {
    for (int k = 0; k < TC_KEYS; k++) {
        double sw = 0, s = 0;
        for (int j = 0; j < TC_KEYS; j++) if (has[j]) {
            double d = (j - k) / 4.0, w = exp(-0.5 * d * d) + 1e-6; sw += w; s += w * dev[j];
        }
        double flat = sw > 0 ? -s / sw : 0;
        double frac = 0.10 + 0.22 * sig((k - wound - 2) / 4.0);   // wound bass needs least
        out[k] = clampd(flat * frac * strength, 0, cap);
    }
}
