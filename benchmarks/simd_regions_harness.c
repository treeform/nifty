/* Template filled from verified Nifty IR and its storage metadata. */
#include <windows.h>
typedef void (*NativeEntry)(void*,void*,void*,void*);
typedef void (*PacketEntry)(SimdState*,unsigned,const Packet*,Packet*);
typedef struct { const char *name; int args, result, offset, map, dense; PacketEntry masked, fast; } Kernel;
$DECLARATIONS
static Context context;
static unsigned char camera[$CAM_BYTES];
static NativeEntry entries[$ENTRY_COUNT];
static volatile uint64_t consumed;
static uint64_t now_ns(void) {
  LARGE_INTEGER t,f; QueryPerformanceCounter(&t); QueryPerformanceFrequency(&f);
  return (uint64_t)(t.QuadPart/f.QuadPart)*1000000000ULL+
    (uint64_t)(t.QuadPart%f.QuadPart)*1000000000ULL/f.QuadPart;
}
static void initialize(void) {
  void *code=VirtualAlloc(0,sizeof(native_code),MEM_COMMIT|MEM_RESERVE,PAGE_READWRITE);
  if(!code) abort(); memcpy(code,native_code,sizeof(native_code));
  DWORD old; if(!VirtualProtect(code,sizeof(native_code),PAGE_EXECUTE_READ,&old)) abort();
  FlushInstructionCache(GetCurrentProcess(),code,sizeof(native_code));
  for(int i=0;i<$ENTRY_COUNT;i++) entries[i]=(NativeEntry)((unsigned char*)code+native_offsets[i]);
  $HOSTS
  context.globals=globals; context.hosts=hosts;
  entries[$CAM_ENTRY](&context,0,camera,0);
}
static void point_args(unsigned char *a,int index) {
  int64_t x=index%64, y=(index/64)%64;
  memcpy(a+$POINT_X,&x,8); memcpy(a+$POINT_Y,&y,8);
  memcpy(a+$POINT_CAM,camera,$CAM_BYTES);
}
static void fill_input(int kernel, unsigned char *input, int count) {
  unsigned char pa[$POINT_ARGS]={0}; float dir[3];
  Kernel k=kernels[kernel];
  for(int i=0;i<count;i++) {
    unsigned char *a=input+i*k.args;
    point_args(pa,i); entries[$POINT_ENTRY](&context,pa,dir,0);
    switch(kernel) {
    case 0: /* dot */
      memcpy(a+$DOT_A,dir,12);
      for(int j=0;j<3;j++) { float x=(float)((i*7+j*13)%101-50)*0.0625f; memcpy(a+$DOT_B+j*4,&x,4); }
      break;
    case 1: /* normalization: nonzero, finite ray-sized vectors */
      for(int j=0;j<3;j++) dir[j]*=1.0f+(float)(i%17)*0.25f;
      memcpy(a+$NORM_A,dir,12); break;
    case 2: memcpy(a,pa,$POINT_ARGS); break;
    case 3:
      memcpy(a+$HIT_RAY+$RAY_START,camera+$CAM_POS,12);
      memcpy(a+$HIT_RAY+$RAY_DIR,dir,12); break;
    }
  }
}
static void kernel_work(int kernel,int mode,int count,unsigned char *input,unsigned char *output) {
  Kernel k=kernels[kernel];
  if(mode==0) {
    /* Ordinary Nifty array loop, with helpers inlined by its optimizer. */
    uint64_t a[3]={(uintptr_t)input,(uintptr_t)output,(uint64_t)count};
    entries[k.map](&context,a,0,0);
  } else if(mode==2) {
    SimdState state={0}; Packet a[4]={0}, out[1]={0}; int i=0;
    for(int l=0;l<SIMD_LANES;l++) a[0].u[l]=(uintptr_t)&context;
    /* A selected loop calls its known vector helper directly. This lets C
       fold away the packet call ABI, as a native SIMD loop emitter would. */
    #define DENSE_LOOP(F) \
      for(;i+SIMD_LANES<=count;i+=SIMD_LANES) { \
        for(int l=0;l<SIMD_LANES;l++) { \
          a[1].u[l]=(uintptr_t)(input+(i+l)*k.args); \
          a[2].u[l]=(uintptr_t)(output+(i+l)*k.result); \
        } \
        F(&state,SIMD_FULL_MASK,a,out); \
      }
    switch(kernel) {
      case 0: DENSE_LOOP(simd_$DOT_IR); break;
      case 1: DENSE_LOOP(simd_$NORM_IR); break;
      case 2: DENSE_LOOP(simd_$POINT_IR); break;
      default: abort();
    }
    #undef DENSE_LOOP
    if(i<count) {
      unsigned mask=0;
      for(int l=0;l<SIMD_LANES;l++) {
        if(i+l<count) {
          a[1].u[l]=(uintptr_t)(input+(i+l)*k.args);
          a[2].u[l]=(uintptr_t)(output+(i+l)*k.result); mask|=1u<<l;
        } else a[1].u[l]=a[2].u[l]=0;
      }
      k.masked(&state,mask,a,out);
    }
    if(state.failed) abort();
  } else {
    PacketEntry f=mode==1?k.masked:k.fast;
    SimdState state={0}; Packet a[4]={0}, out[1]={0};
    for(int i=0;i<count;i+=SIMD_LANES) {
      unsigned mask=0;
      for(int l=0;l<SIMD_LANES;l++) {
        if(i+l<count) {
          a[0].u[l]=(uintptr_t)&context; a[1].u[l]=(uintptr_t)(input+(i+l)*k.args);
          a[2].u[l]=(uintptr_t)(output+(i+l)*k.result); mask|=1u<<l;
        } else { a[0].u[l]=a[1].u[l]=a[2].u[l]=0; }
      }
      f(&state,mask,a,out);
    }
    if(state.failed) abort();
  }
}
static void kernel_benchmark(int kernel,int count,int samples) {
  Kernel k=kernels[kernel];
  unsigned char *input=calloc(count,k.args), *reference=calloc(count,k.result), *output=calloc(count,k.result);
  if(!input || !reference || !output) abort();
  fill_input(kernel,input,count);
  kernel_work(kernel,0,count,input,reference);
  int modes=k.dense?3:2;
  int repeat=65536/count; if(repeat<1) repeat=1; if(repeat>50000) repeat=50000;
  double timings[3][64]={0};
  for(int sample=0;sample<=samples;sample++) {
    for(int step=0;step<modes;step++) {
      int mode=(sample+step)%modes;
      uint64_t start=now_ns();
      for(int r=0;r<repeat;r++) {
        /* Prevent repeated identical batches from being hoisted/eliminated. */
        __asm__ __volatile__("" ::: "memory");
        kernel_work(kernel,mode,count,input,output);
      }
      uint64_t end=now_ns();
      if(memcmp(output,reference,count*k.result)) { fprintf(stderr,"kernel mismatch %s mode %d\n",k.name,mode); exit(2); }
      if(sample) timings[mode][sample-1]=(double)(end-start)/repeat;
    }
  }
  printf("{\"kernel\":\"%s\",\"count\":%d,\"repeat\":%d,\"exact\":true,\"samplesNs\":[",k.name,count,repeat);
  for(int mode=0;mode<modes;mode++) {
    printf(mode?",[":"["); for(int s=0;s<samples;s++) printf(s?",%.3f":"%.3f",timings[mode][s]); printf("]");
  }
  puts("]}"); free(input); free(reference); free(output);
}
static void frame_work(int mode,unsigned char *pixels) {
  unsigned char point[SIMD_LANES][$POINT_ARGS]={0}, directions[SIMD_LANES][12]={0};
  unsigned char shade[$SHADE_ARGS]={0};
  memcpy(shade+$SHADE_CAM,camera,$CAM_BYTES);
  Packet a[4]={0}, out[1]={0}; SimdState state={0};
  for(int l=0;l<SIMD_LANES;l++) {
    memcpy(point[l]+$POINT_CAM,camera,$CAM_BYTES);
    a[0].u[l]=(uintptr_t)&context; a[1].u[l]=(uintptr_t)point[l]; a[2].u[l]=(uintptr_t)directions[l];
  }
  for(int p=0;p<4096;p+=SIMD_LANES) {
    for(int l=0;l<SIMD_LANES;l++) point_args(point[l],p+l);
    if(mode==0) {
      for(int l=0;l<SIMD_LANES;l++) entries[$PIXEL_ENTRY](&context,point[l],pixels+(p+l)*3,0);
    } else {
      if(mode==1) {
        for(int l=0;l<SIMD_LANES;l++) entries[$POINT_ENTRY](&context,point[l],directions[l],0);
      } else simd_$POINT_IR(&state,SIMD_FULL_MASK,a,out);
      for(int l=0;l<SIMD_LANES;l++) {
        memcpy(shade+$SHADE_DIR,directions[l],12);
        entries[$SHADE_ENTRY](&context,shade,pixels+(p+l)*3,0);
      }
    }
  }
  if(state.failed) abort();
  uint64_t checksum=0; for(int i=0;i<4096*3;i++) checksum+=pixels[i]; consumed+=checksum;
}
static void frame_benchmark(int samples,const char *path) {
  unsigned char reference[4096*3]={0}, pixels[4096*3]={0}; double timings[3][64]={0};
  frame_work(0,reference);
  FILE *f=fopen(path,"wb"); if(!f) abort(); fwrite(reference,1,sizeof(reference),f); fclose(f);
  for(int sample=0;sample<=samples;sample++) {
    for(int step=0;step<3;step++) {
      int mode=(sample+step)%3;
      uint64_t start=now_ns(); for(int r=0;r<8;r++) frame_work(mode,pixels); uint64_t end=now_ns();
      if(memcmp(reference,pixels,sizeof(pixels))) { fprintf(stderr,"frame mismatch %d\n",mode); exit(3); }
      if(sample) timings[mode][sample-1]=(double)(end-start)/8;
    }
  }
  printf("{\"kernel\":\"full-frame\",\"exact\":true,\"samplesNs\":[");
  for(int mode=0;mode<3;mode++) {
    printf(mode?",[":"["); for(int s=0;s<samples;s++) printf(s?",%.3f":"%.3f",timings[mode][s]); printf("]");
  }
  puts("]}");
}
static __attribute__((noinline)) int packet_main(int argc,char **argv) {
  if(argc<4) return 1;
  int kernel=atoi(argv[1]), count=atoi(argv[2]), samples=atoi(argv[3]);
  if(samples<1 || samples>64 || kernel < -1 || kernel>3 || count<1 || count>4099) return 1;
  initialize();
  if(kernel<0) { if(argc<5) return 1; frame_benchmark(samples,argv[4]); }
  else kernel_benchmark(kernel,count,samples);
  return 0;
}
