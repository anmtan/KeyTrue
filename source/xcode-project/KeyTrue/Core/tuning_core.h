// KeyTrue tuning engine: note detection, inharmonicity, stretch curve, tone.
// Plain C, no dependencies. Keys are 0...87 (A0...C8); A4 is key 48.
#ifndef TUNING_CORE_H
#define TUNING_CORE_H
#ifdef __cplusplus
extern "C" {
#endif

#define TC_KEYS 88
#define TC_MAXP 16
#define TC_FRAME 48000      // samples tc_analyze needs (newest last)

typedef struct tc_ctx tc_ctx;

typedef struct {
    int key;                // detected key, -1 when nothing usable was heard
    double confidence;      // 0...1
    double level_db;        // RMS level, dBFS
    double cents;           // deviation from target (+ = sharp)
    double beat_hz;         // measured minus target at the main partial
    int main_partial;       // the partial with the most weight in `cents`
    double main_freq;       // its measured frequency
    double f1;              // first partial frequency (from the fit)
    double B;               // inharmonicity, 0 when it could not be fitted
    int count;              // number of partials found
    int pn[TC_MAXP];        // partial numbers
    double pf[TC_MAXP];     // measured frequencies
    double pa[TC_MAXP];     // amplitudes relative to the strongest
} tc_result;

typedef struct {            // interval weights, 0...1 each
    double oct21, oct42, oct63, oct105, twelfth31, dbl41;
    double extra_treble;    // cents added gradually up to C8
    double extra_bass;      // cents subtracted gradually down to A0
    double fourth43, fifth32, nineteenth61, triple81;   // more interval weights, 0...1
} tc_style;

typedef struct {            // collects frames until a reading is steady
    int key, n, missed;
    double cents[24], lnB[24];
    int nB;
} tc_tracker;

tc_ctx *tc_create(void);
void tc_destroy(tc_ctx *c);

double tc_default_B(int key);
// Fill all 88 values from the measured ones (measured[k] <= 0 means unknown).
void tc_fill_B(const double *measured, double *out);
// Cents offset of each key's first partial from equal temperament.
void tc_curve(const double *B, const tc_style *s, double *cents);
double tc_partial_freq(int key, int partial, double a4, double cents, double B);

// Analyse TC_FRAME samples. target: cents per key. B: 88 values.
// lo/hi limit which keys may be detected. range: how many cents off to accept.
void tc_analyze(tc_ctx *c, const float *x, double fs, double a4,
                const double *target, const double *B,
                int lo, int hi, double range, tc_result *r);
// Peak spectrum in dB (0 = loudest), n log-spaced bands from f_lo to f_hi.
void tc_spectrum(const tc_ctx *c, double fs, double f_lo, double f_hi, float *out, int n);
// Fine spectrum around f0 (one partial), +-span cents, n points, dB below its peak.
// Each string of a unison shows as its own peak. Returns the peak amplitude.
double tc_zoom(const float *x, double fs, double f0, double span, float *out, int n);
// Exact frequency of a steady tone near `guess` Hz; 0 when absent.
double tc_measure_tone(tc_ctx *c, const float *x, double fs, double guess);

void tc_tracker_reset(tc_tracker *t);
// 1 when a steady reading is ready in *cents and *B (B is 0 if unknown).
int tc_tracker_push(tc_tracker *t, const tc_result *r, double *cents, double *B);

// Pitch raise: extra cents to aim sharp, from how flat each key was measured.
// has[k] != 0 marks measured keys. strength 1 = normal, cap limits the result.
// wound: the highest key with copper-wound strings (they need less overpull).
void tc_overpull(const double *dev, const int *has, double strength, double cap, int wound, double *out);

#ifdef __cplusplus
}
#endif
#endif
