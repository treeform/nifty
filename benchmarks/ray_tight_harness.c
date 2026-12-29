/* Native scalar outside, generated SIMD inside a fixed four-light island. */
#include <windows.h>
typedef void (*Entry)(void*,void*,void*,void*);
$DECLARATIONS
static Entry native_entries[6], hybrid_entries[6], control_entries[6];
static Context native_context, hybrid_context, control_context;
static float camera[12];
static volatile uint64_t consumed;
static const float light_positions[4][3]={{-2.0f,2.5f,0.0f},{1.5f,2.5f,1.5f},
  {1.5f,2.5f,-1.5f},{0.0f,3.5f,0.0f}};

static void scalar_batch(const void *pos,const void *normal,const void *reflect,void *output,int original) {
  float args[9]; memcpy(args,pos,12); memcpy(args+3,normal,12); memcpy(args+6,reflect,12);
  control_entries[original?3:2](&control_context,args,output,0);
}
static void original_batch(const void *p,const void *n,const void *r,void *o) { scalar_batch(p,n,r,o,1); }
static void condensed_batch(const void *p,const void *n,const void *r,void *o) { scalar_batch(p,n,r,o,0); }
static void vector_batch(const void *pos,const void *normal,const void *reflect,void *output) {
  float inputs[SIMD_LANES][12], terms[SIMD_LANES][3];
  Packet args[4]={0}, out[1]={0}; SimdState state={0};
  for(int l=0;l<SIMD_LANES;l++) {
    memcpy(inputs[l],pos,12); memcpy(inputs[l]+3,normal,12); memcpy(inputs[l]+6,reflect,12);
    /* The AVX2 comparison duplicates four lights in the upper half. It does
       not claim eight useful work items when the scene contains only four. */
    memcpy(inputs[l]+9,light_positions[l%4],12);
    args[1].u[l]=(uintptr_t)inputs[l]; args[2].u[l]=(uintptr_t)terms[l];
  }
  simd_$KERNEL(&state,SIMD_FULL_MASK,args,out);
  if(state.failed) abort();
  memcpy(output,terms,4*3*sizeof(float));
}
static void direct_batch(const void *pos,const void *normal,const void *reflect,void *output) {
  float inputs[SIMD_LANES][12], terms[SIMD_LANES][3];
  Packet args[4]={0}, out[1]={0}; SimdState state={0};
  /* Constant lane addresses expose the shared inputs to GCC, allowing it to
     broadcast each component instead of constructing/scattering a packet. */
  $UNROLLED
  simd_$KERNEL(&state,SIMD_FULL_MASK,args,out);
  if(state.failed) abort();
  memcpy(output,terms,4*3*sizeof(float));
}
static void load_native(const unsigned char *bytes,size_t size,const int *offsets,Entry *entries) {
  void *code=VirtualAlloc(0,size,MEM_COMMIT|MEM_RESERVE,PAGE_READWRITE);
  if(!code) abort(); memcpy(code,bytes,size); DWORD old;
  if(!VirtualProtect(code,size,PAGE_EXECUTE_READ,&old)) abort();
  FlushInstructionCache(GetCurrentProcess(),code,size);
  for(int i=0;i<6;i++) entries[i]=(Entry)((unsigned char*)code+offsets[i]);
}
static void initialize(void) {
  load_native(code0,sizeof(code0),offsets0,native_entries);
  load_native(code1,sizeof(code1),offsets1,hybrid_entries);
  load_native(code2,sizeof(code2),offsets2,control_entries);
  $HOSTS
  native_context=(Context){globals0,hosts0}; hybrid_context=(Context){globals1,hosts1};
  control_context=(Context){globals2,hosts2};
  native_entries[1](&native_context,0,camera,0);
}
static uint64_t now_ns(void) {
  LARGE_INTEGER t,f; QueryPerformanceCounter(&t); QueryPerformanceFrequency(&f);
  return (uint64_t)(t.QuadPart/f.QuadPart)*1000000000ULL+
    (uint64_t)(t.QuadPart%f.QuadPart)*1000000000ULL/f.QuadPart;
}
static void render(int mode,unsigned char *pixels) {
  unsigned char args[56]; uintptr_t address=(uintptr_t)pixels;
  memcpy(args,&address,8); memcpy(args+8,camera,48);
  if(mode==0) native_entries[0](&native_context,args,0,0);
  else {
    hosts1[BATCH_HOST]=(void*)(mode==1?original_batch:mode==2?condensed_batch:mode==3?vector_batch:direct_batch);
    hybrid_entries[0](&hybrid_context,args,0,0);
  }
  uint64_t checksum=0; for(int i=0;i<$SIZE*$SIZE*3;i++) checksum+=pixels[i]; consumed+=checksum;
}
static int validate(const char *path) {
  /* Include surfaces, misses, inside-sphere points and zero-length light rays.
     Colors use normal source arithmetic; comparisons tolerate only NaN payloads. */
  for(int i=0;i<4096;i++) {
    float p[3], n[3], r[3], original[12], condensed[12], vector[12], direct[12];
    for(int j=0;j<3;j++) {
      p[j]=(float)((i*(7+j*4)+j*19)%129-64)*0.0625f;
      n[j]=(float)((i*(3+j*2)+j*7)%33-16)*0.0625f;
      r[j]=(float)((i*(5+j*2)+j*5)%35-17)*0.0625f;
    }
    if(i<4) memcpy(p,light_positions[i],12);
    original_batch(p,n,r,original); condensed_batch(p,n,r,condensed); vector_batch(p,n,r,vector);
    direct_batch(p,n,r,direct);
    for(int j=0;j<12;j++) {
      if((float_bits(original[j])!=float_bits(condensed[j]) && !(isnan(original[j])&&isnan(condensed[j]))) ||
         (float_bits(original[j])!=float_bits(vector[j]) && !(isnan(original[j])&&isnan(vector[j]))) ||
         (float_bits(original[j])!=float_bits(direct[j]) && !(isnan(original[j])&&isnan(direct[j])))) {
        fprintf(stderr,"light mismatch case %d item %d: %08x %08x %08x\n",i,j,
          float_bits(original[j]),float_bits(condensed[j]),float_bits(vector[j])); return 2;
      }
    }
  }
  unsigned char reference[$SIZE*$SIZE*3], actual[$SIZE*$SIZE*3];
  render(0,reference);
  for(int mode=1;mode<5;mode++) {
    render(mode,actual);
    if(memcmp(reference,actual,sizeof(actual))) {
      for(int i=0;i<sizeof(actual);i++) if(actual[i]!=reference[i]) {
        fprintf(stderr,"frame mismatch mode %d byte %d: %u != %u\n",mode,i,actual[i],reference[i]); break;
      }
      return 3;
    }
  }
  FILE *file=fopen(path,"wb"); if(!file) return 4;
  fwrite(reference,1,sizeof(reference),file); fclose(file);
  puts("4096 light inputs and all scalar/SIMD images agree"); return 0;
}
static int benchmark(int samples) {
  if(samples<1||samples>64) return 1;
  unsigned char reference[$SIZE*$SIZE*3], actual[$SIZE*$SIZE*3]; double times[5][64];
  render(0,reference);
  for(int sample=0;sample<=samples;sample++) for(int step=0;step<5;step++) {
    int mode=(sample+step)%5;
    uint64_t start=now_ns();
    for(int r=0;r<8;r++) render(mode,actual);
    uint64_t end=now_ns();
    if(memcmp(reference,actual,sizeof(actual))) return 3;
    if(sample) times[mode][sample-1]=(double)(end-start)/8;
  }
  printf("{\"samplesNs\":[");
  for(int mode=0;mode<5;mode++) {
    printf(mode?",[":"["); for(int s=0;s<samples;s++) printf(s?",%.3f":"%.3f",times[mode][s]); printf("]");
  }
  puts("]}"); return 0;
}
static __attribute__((noinline)) int packet_main(int argc,char **argv) {
  if(argc<3) return 1;
  initialize();
  if(!strcmp(argv[1],"validate")) return validate(argv[2]);
  if(!strcmp(argv[1],"bench")) return benchmark(atoi(argv[2]));
  return 1;
}
