#include "tuning_core.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
#define X(n) __attribute__((export_name(#n)))
typedef unsigned char u8;
extern u8 __heap_base; static u8 *top;
void *malloc(size_t n){ if(!top) top=(u8*)(((size_t)&__heap_base+15)&~15u); u8*p=top; top+=(n+15)&~15u;
  while((size_t)top>__builtin_wasm_memory_size(0)*65536u) if(__builtin_wasm_memory_grow(0,16)==(size_t)-1) return 0; return p; }
void *calloc(size_t a,size_t b){ void*p=malloc(a*b); if(p) memset(p,0,a*b); return p; }
void free(void*p){ if(p) top=p; }   // the engine frees strictly last-in, first-out
void *memcpy(void*d,const void*s,size_t n){ u8*a=d; const u8*b=s; while(n--) *a++=*b++; return d; }
void *memmove(void*d,const void*s,size_t n){ u8*a=d; const u8*b=s; if(a<b) while(n--) *a++=*b++; else while(n--) a[n]=b[n]; return d; }
void *memset(void*d,int c,size_t n){ u8*a=d; while(n--) *a++=(u8)c; return d; }
void qsort(void*v,size_t n,size_t w,int(*f)(const void*,const void*)){ u8*b=v;   // heapsort
  #define SW(i,j) for(size_t q=0;q<w;q++){u8 t=b[(i)*w+q];b[(i)*w+q]=b[(j)*w+q];b[(j)*w+q]=t;}
  if(n<2) return; size_t s=n/2,e=n;
  for(;;){ if(s) s--; else { if(--e==0) return; SW(0,e) }
    size_t r=s,c; while((c=2*r+1)<e){ if(c+1<e&&f(b+c*w,b+(c+1)*w)<0) c++; if(f(b+r*w,b+c*w)>=0) break; SW(r,c) r=c; } } }
static tc_ctx *C; static tc_tracker T; static float in[TC_FRAME], bands[240], zoom[241];
static double io[5][88], res[80]; static int has[88];
X(init) void init(void){ C=tc_create(); tc_tracker_reset(&T); }
X(in_ptr) float *in_ptr(void){ return in; }
X(io_ptr) double *io_ptr(int i){ return io[i]; }
X(res_ptr) double *res_ptr(void){ return res; }
X(bands_ptr) float *bands_ptr(void){ return bands; }
X(reset) void reset(void){ tc_tracker_reset(&T); }
// io[0]=measured B in, io[1]=B out, io[2]=curve out / target in, res[0..7]=style
X(model) void model(void){ tc_style s={res[0],res[1],res[2],res[3],res[4],res[5],res[6],res[7],res[8],res[9],res[10],res[11]}; tc_fill_B(io[0],io[1]); tc_curve(io[1],&s,io[2]); }
// io[3]=deviation (NaN = unknown) in, io[4]=overpull out
X(over) void over(double k,double cap,int wound){ for(int i=0;i<88;i++){ has[i]=io[3][i]==io[3][i]; if(!has[i]) io[3][i]=0; } tc_overpull(io[3],has,k,cap,wound,io[4]); }
X(partial) double partial(int k,int n,double a4,double c,double B){ return tc_partial_freq(k,n,a4,c,B); }
X(zoom_ptr) float *zoom_ptr(void){ return zoom; }
X(zoomed) double zoomed(double fs,double f0,double span){ return tc_zoom(in,fs,f0,span,zoom,241); }
X(tone) double tone(double fs,double g){ return tc_measure_tone(C,in,fs,g); }
X(analyze) int analyze(double fs,double a4,int lo,int hi,double range){
  tc_result r; double c=0,b=0; tc_analyze(C,in,fs,a4,io[2],io[1],lo,hi,range,&r);
  if(r.level_db<-65) r.key=-1;
  tc_spectrum(C,fs,25,12000,bands,240);
  int st=tc_tracker_push(&T,&r,&c,&b);
  double h[]={r.key,r.level_db,r.cents,r.beat_hz,r.main_partial,r.main_freq,r.B,r.count,c,b}; memcpy(res,h,sizeof h);
  for(int i=0;i<16;i++){ res[16+i]=r.pn[i]; res[32+i]=r.pf[i]; res[48+i]=r.pa[i]; }
  return st; }
