// Independently written target runtime. This text is emitted verbatim; it
// neither includes nor extracts the bootstrap compiler's runtime.
fn runtime_source() -> const u8[:] {
    return """
    /* Goose-in-Goose experimental C backend. Generated from test/goose_in_goose/. */
    #include <stdint.h>
    #include <stddef.h>
    #include <stdio.h>
    #include <stdlib.h>
    #include <string.h>
    #include <math.h>
    #include <limits.h>
    #ifdef _MSC_VER
    #include <malloc.h>
    #endif
    #ifdef _WIN32
    #define WIN32_LEAN_AND_MEAN
    #include <windows.h>
    #else
    #include <sys/mman.h>
    #include <sys/stat.h>
    #include <unistd.h>
    #include <fcntl.h>
    #include <dirent.h>
    #include <time.h>
    #endif
    #include <errno.h>
    typedef struct { void *data; int64_t len; } gg_slice;
    typedef struct { unsigned char *base; int64_t len; } gg_header;
    typedef struct { unsigned char *base; size_t top, committed; } gg_stack;
    typedef struct { gg_header *header; gg_stack *stack; } gg_reference;
    #define GG_RESERVATION ((size_t)268435456)
    #define GG_STACK_COUNT 8192
    static gg_stack gg_stacks[GG_STACK_COUNT];
    static int gg_argc;
    static char **gg_argv;
    static void gg_fail(const char *message) {
        fprintf(stderr, "goose runtime error: %s\n", message); exit(1);
    }
    static gg_stack *gg_get_stack(int64_t id) {
        gg_stack *s;
        if (id < 0 || id >= GG_STACK_COUNT) gg_fail("data stack limit exceeded");
        s = &gg_stacks[id];
        if (!s->base) {
    #ifdef _WIN32
            s->base = VirtualAlloc(NULL, GG_RESERVATION + 65536, MEM_RESERVE, PAGE_NOACCESS);
    #else
            s->base = mmap(NULL, GG_RESERVATION + 65536, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (s->base == MAP_FAILED) s->base = NULL;
    #endif
            if (!s->base) gg_fail("cannot reserve data stack");
        }
        return s;
    }
    static void *gg_allocate(gg_stack *s, size_t size) {
        size_t end, committed;
        void *result;
        if (size > GG_RESERVATION - s->top) gg_fail("data stack reservation exceeded");
        result = s->base + s->top; end = s->top + size;
        if (end > s->committed) {
            committed = (end + 65535) & ~(size_t)65535;
    #ifdef _WIN32
            if (!VirtualAlloc(s->base + s->committed, committed - s->committed, MEM_COMMIT, PAGE_READWRITE)) gg_fail("cannot commit data stack");
    #else
            if (mprotect(s->base + s->committed, committed - s->committed, PROT_READ | PROT_WRITE)) gg_fail("cannot commit data stack");
    #endif
            s->committed = committed;
        }
        s->top = end; return result;
    }
    static gg_reference gg_ref(gg_header *h, gg_stack *s) { gg_reference r; r.header=h; r.stack=s; return r; }
    static gg_slice gg_view(void *p, int64_t n) { gg_slice v; v.data=p; v.len=n; return v; }
    static gg_slice gg_sub(gg_slice a, int64_t lo, int64_t hi, size_t element) {
        if (lo < 0 || hi < lo || hi > a.len) gg_fail("slice out of bounds");
        return gg_view((unsigned char *)a.data + (size_t)lo * element, hi - lo);
    }
    static int64_t gg_index(int64_t i, int64_t len) { if ((uint64_t)i >= (uint64_t)len) gg_fail("array index out of bounds"); return i; }
    static void gg_append(gg_reference a, const void *p, int64_t n, size_t element) {
        void *to;
        if (n < 0 || (uint64_t)n > GG_RESERVATION / (element ? element : 1)) gg_fail("invalid array size");
        to=gg_allocate(a.stack, (size_t)n * element);
        if (n && element) memmove(to, p, (size_t)n * element);
        a.header->len += n;
    }
    static void gg_resize(gg_reference a, int64_t n, size_t element, const void *fill) {
        int64_t old=a.header->len, i;
        if (n < 0) gg_fail("negative array length");
        if (n > old) {
            unsigned char *p;
            if (!fill) gg_fail("resize without fill may only shrink");
            if ((uint64_t)(n-old) > GG_RESERVATION / (element ? element : 1)) gg_fail("invalid array size");
            p=gg_allocate(a.stack, (size_t)(n-old)*element);
            for (i=0; i<n-old; i++) if(element) memcpy(p+(size_t)i*element, fill, element);
        } else { a.stack->top = (size_t)(a.header->base-a.stack->base) + (size_t)n*element; }
        a.header->len=n;
    }
    static int64_t gg_div(int64_t a, int64_t b) { if (!b) gg_fail("division by zero"); if (a==INT64_MIN && b==-1) gg_fail("division overflow"); return a/b; }
    static int64_t gg_mod(int64_t a, int64_t b) {
        int64_t r; if (!b) gg_fail("division by zero"); if (b==-1) return 0;
        r=a%b; if(r<0) return (int64_t)((uint64_t)r + (b<0 ? (uint64_t)0-(uint64_t)b : (uint64_t)b)); return r;
    }
    static uint64_t gg_udiv(uint64_t a,uint64_t b) { if(!b)gg_fail("division by zero");return a/b; }
    /* A float to an integer as goose defines it: toward zero, then modulo
       2^64; NaN and the infinities are 0. */
    static uint64_t gg_float_wrap(double x) { double m; if(x!=x||isinf(x))return 0; m=fmod(trunc(x),18446744073709551616.0); if(m<0)return (uint64_t)0-(uint64_t)(-m); return (uint64_t)m; }
    static uint64_t gg_umod(uint64_t a,uint64_t b) { if(!b)gg_fail("division by zero");return a%b; }
    static int gg_equal(gg_slice a, gg_slice b, size_t element) { return a.len==b.len && (!a.len || !memcmp(a.data,b.data,(size_t)a.len*element)); }
    static void gg_text(gg_reference out, gg_slice v) { gg_append(out,v.data,v.len,1); }
    static void gg_integer(gg_reference out,int64_t n) { char b[32]; int k=snprintf(b,sizeof b,"%lld",(long long)n);gg_append(out,b,k,1); }
    static void gg_unsigned(gg_reference out,uint64_t n) { char b[32]; int k=snprintf(b,sizeof b,"%llu",(unsigned long long)n);gg_append(out,b,k,1); }
    /* A float as goose prints it: the fewest significant digits that read
       back as the value (an f32's as an f32), the nearest such, laid out as
       %g lays them out at a precision of 15, or of their count where that
       is more: in exponent form below 1e-4 or from that power of ten up,
       else with a point, a whole number ending in ".0"; and nan, inf and
       -inf. Of p digits the correctly rounded ones are the nearest; where
       they do not read back (just above or below a power of two, where the
       gaps to the neighbours differ), the next p digits on the other side
       may. The digits are d[0..c), d[0].d[1]... times 10^x. */
    static int gg_float_reads(const char *d,int c,int x,double n,int single) {
        char s[48];int k=0,i;double v;
        s[k++]=d[0];s[k++]='.';for(i=1;i<c;i++)s[k++]=d[i];
        k+=snprintf(s+k,sizeof s-(size_t)k,"e%d",x);v=strtod(s,NULL);
        return single?(float)v==(float)n:v==n;
    }
    static void gg_float_step(char *d,int c,int *x,int up) {
        int i=c-1;
        if(up){while(i>=0&&d[i]=='9'){d[i]='0';i--;}if(i>=0)d[i]++;else{d[0]='1';for(i=1;i<c;i++)d[i]='0';++*x;}}
        else{while(i>=0&&d[i]=='0'){d[i]='9';i--;}if(i>=0)d[i]--;if(d[0]=='0'){for(i=0;i<c;i++)d[i]='9';--*x;}}
    }
    static void gg_float_digits(gg_reference out,double n,int single) {
        char e[64],d[24],b[64];int p,c=0,x=0,i,k=0;char *m;double a;
        if(n!=n){gg_append(out,"nan",3,1);return;}
        if(isinf(n)){if(n>0)gg_append(out,"inf",3,1);else gg_append(out,"-inf",4,1);return;}
        if(n==0){if(signbit(n))gg_append(out,"-0.0",4,1);else gg_append(out,"0.0",3,1);return;}
        if(n<0)b[k++]='-';
        a=fabs(n);
        for(p=1;p<=17;p++){
            snprintf(e,sizeof e,"%.*e",p-1,a);
            c=0;for(m=e;*m&&*m!='e';m++)if(*m!='.')d[c++]=*m;
            x=atoi(m+1);
            if(gg_float_reads(d,c,x,a,single))break;
            gg_float_step(d,c,&x,strtod(e,NULL)<a);
            if(gg_float_reads(d,c,x,a,single))break;
        }
        while(c>1&&d[c-1]=='0')c--;
        if(x<-4||x>=(c>15?c:15)){
            b[k++]=d[0];if(c>1)b[k++]='.';for(i=1;i<c;i++)b[k++]=d[i];
            b[k++]='e';b[k++]=x<0?'-':'+';if(x<0)x=-x;
            if(x>=100)b[k++]=(char)('0'+x/100);b[k++]=(char)('0'+x/10%10);b[k++]=(char)('0'+x%10);
        } else if(x<0){
            b[k++]='0';b[k++]='.';for(i=-1;i>x;i--)b[k++]='0';for(i=0;i<c;i++)b[k++]=d[i];
        } else {
            for(i=0;i<c||i<=x;i++){if(i==x+1)b[k++]='.';b[k++]=i<c?d[i]:'0';}
            if(c<=x+1){b[k++]='.';b[k++]='0';}
        }
        gg_append(out,b,k,1);
    }
    static void gg_float(gg_reference out,double n) { gg_float_digits(out,n,0); }
    static void gg_float32(gg_reference out,float n) { gg_float_digits(out,n,1); }
    static void gg_bool(gg_reference out,uint8_t n) { gg_append(out,n?"true":"false",n?4:5,1); }
    static void gg_write(FILE *file,gg_slice text) { if(text.len && fwrite(text.data,1,(size_t)text.len,file)!=(size_t)text.len)gg_fail("write failed"); }
    static char *gg_cstring(gg_slice path) {
        char *s=malloc((size_t)path.len+1); if(!s)gg_fail("out of memory in file shim");
        if(path.len)memcpy(s,path.data,(size_t)path.len);s[path.len]=0;return s;
    }
    /* What a path names, as goose's runtime has it: 0 nothing reachable, 1
       something other than a directory, 2 a directory. */
    static int gg_path_kind(gg_slice path) {
        char *p=gg_cstring(path); int k=0;
    #ifdef _WIN32
        { DWORD a=GetFileAttributesA(p); if(a!=INVALID_FILE_ATTRIBUTES)k=(a&FILE_ATTRIBUTE_DIRECTORY)?2:1; }
    #else
        { struct stat st; if(stat(p,&st)==0)k=S_ISDIR(st.st_mode)?2:1; }
    #endif
        free(p); return k;
    }
    /* The whole file appended; on a failure, nothing. */
    static uint8_t gs_os_read_file(gg_slice path,gg_reference out) {
        char *p=gg_cstring(path);FILE *f=fopen(p,"rb");unsigned char b[16384];size_t n;int64_t len=out.header->len;size_t top=out.stack->top;free(p);
        if(!f)return 0;while((n=fread(b,1,sizeof b,f))!=0)gg_append(out,b,(int64_t)n,1);
        if(ferror(f)){out.header->len=len;out.stack->top=top;fclose(f);return 0;}
        fclose(f);return 1;
    }
    static uint8_t gs_os_write_file(gg_slice path,gg_slice data) {
        char *p=gg_cstring(path);FILE *f=fopen(p,"wb");int ok;free(p);if(!f)return 0;
        ok=!data.len || fwrite(data.data,1,(size_t)data.len,f)==(size_t)data.len;if(fclose(f))ok=0;return (uint8_t)ok;
    }
    /* A file, not a directory. */
    static uint8_t gs_os_file_exists(gg_slice path) { return (uint8_t)(gg_path_kind(path)==1); }
    static void gs_os_write_stdout(gg_slice s) { gg_write(stdout,s); }
    static void gs_os_write_stderr(gg_slice s) { gg_write(stderr,s); }
    static void gs_os_flush_stdout(void) { fflush(stdout); }
    static int64_t gs_os_arg_count(void) { return gg_argc; }
    /* The functions goose's standard library names as externs (its std, os
       and math modules), written from what their declarations say: each
       takes its arguments as goose-goose's C passes them (a slice as a
       gg_slice, a growable u8 array as a gg_reference). */
    static int64_t gs_popcount(uint64_t x) { int64_t n=0; while(x){x&=x-1;n++;} return n; }
    static int64_t gs_clz(uint64_t x) { int64_t n=0; if(!x)return 64; while(!(x>>63)){x<<=1;n++;} return n; }
    static int64_t gs_ctz(uint64_t x) { int64_t n=0; if(!x)return 64; while(!(x&1)){x>>=1;n++;} return n; }
    static uint64_t gs_mul_wide(uint64_t a,uint64_t b,uint64_t *lo) {
    #if defined(__SIZEOF_INT128__)
        unsigned __int128 p=(unsigned __int128)a*b; *lo=(uint64_t)p; return (uint64_t)(p>>64);
    #else
        uint64_t al=a&0xffffffffu,ah=a>>32,bl=b&0xffffffffu,bh=b>>32,ll=al*bl,lh=al*bh,hl=ah*bl,hh=ah*bh;
        uint64_t mid=(ll>>32)+(lh&0xffffffffu)+(hl&0xffffffffu);
        *lo=(mid<<32)|(ll&0xffffffffu); return hh+(lh>>32)+(hl>>32)+(mid>>32);
    #endif
    }
    static uint64_t gs_mul_hi(uint64_t a,uint64_t b) { uint64_t lo; return gs_mul_wide(a,b,&lo); }
    static uint64_t gs_add_carry(uint64_t a,uint64_t b,uint64_t c,uint64_t *k) { uint64_t s=a+b,t=s+(c!=0); *k=(uint64_t)((s<a)|(t<s)); return t; }
    static uint64_t gs_sub_borrow(uint64_t a,uint64_t b,uint64_t c,uint64_t *k) { uint64_t d=a-b,e=d-(c!=0); *k=(uint64_t)((a<b)|(d<(uint64_t)(c!=0))); return e; }
    static uint32_t gs_rotl32(uint32_t x,int64_t n) { n&=31; return n?(x<<n)|(x>>(32-n)):x; }
    static uint32_t gs_rotr32(uint32_t x,int64_t n) { n&=31; return n?(x>>n)|(x<<(32-n)):x; }
    static uint64_t gs_rotl64(uint64_t x,int64_t n) { n&=63; return n?(x<<n)|(x>>(64-n)):x; }
    static uint64_t gs_rotr64(uint64_t x,int64_t n) { n&=63; return n?(x>>n)|(x<<(64-n)):x; }
    static uint16_t gs_byte_swap16(uint16_t x) { return (uint16_t)((x>>8)|(x<<8)); }
    static uint32_t gs_byte_swap32(uint32_t x) { return (x>>24)|((x>>8)&0xff00u)|((x<<8)&0xff0000u)|(x<<24); }
    static uint64_t gs_byte_swap64(uint64_t x) { return ((uint64_t)gs_byte_swap32((uint32_t)x)<<32)|gs_byte_swap32((uint32_t)(x>>32)); }
    static float gs_f32_from_bits(uint32_t b) { float f; memcpy(&f,&b,4); return f; }
    static double gs_f64_from_bits(uint64_t b) { double f; memcpy(&f,&b,8); return f; }
    static uint32_t gs_f32_to_bits(float f) { uint32_t b; memcpy(&b,&f,4); return b; }
    static uint64_t gs_f64_to_bits(double f) { uint64_t b; memcpy(&b,&f,8); return b; }
    static double gs_mul_add(double x,double y,double z) { return fma(x,y,z); }
    static float gs_mul_addf(float x,float y,float z) { return fmaf(x,y,z); }
    static double gs_sqrt(double x) { return sqrt(x); } static float gs_sqrtf(float x) { return sqrtf(x); }
    static double gs_sin(double x) { return sin(x); } static float gs_sinf(float x) { return sinf(x); }
    static double gs_cos(double x) { return cos(x); } static float gs_cosf(float x) { return cosf(x); }
    static double gs_tan(double x) { return tan(x); } static float gs_tanf(float x) { return tanf(x); }
    static double gs_asin(double x) { return asin(x); } static float gs_asinf(float x) { return asinf(x); }
    static double gs_acos(double x) { return acos(x); } static float gs_acosf(float x) { return acosf(x); }
    static double gs_atan(double x) { return atan(x); } static float gs_atanf(float x) { return atanf(x); }
    static double gs_atan2(double y,double x) { return atan2(y,x); } static float gs_atan2f(float y,float x) { return atan2f(y,x); }
    static double gs_exp(double x) { return exp(x); } static float gs_expf(float x) { return expf(x); }
    static double gs_log(double x) { return log(x); } static float gs_logf(float x) { return logf(x); }
    static double gs_log2(double x) { return log2(x); } static float gs_log2f(float x) { return log2f(x); }
    static double gs_log10(double x) { return log10(x); } static float gs_log10f(float x) { return log10f(x); }
    static double gs_pow(double x,double y) { return pow(x,y); } static float gs_powf(float x,float y) { return powf(x,y); }
    static double gs_hypot(double x,double y) { return hypot(x,y); } static float gs_hypotf(float x,float y) { return hypotf(x,y); }
    static double gs_cbrt(double x) { return cbrt(x); } static float gs_cbrtf(float x) { return cbrtf(x); }
    static double gs_exp2(double x) { return exp2(x); } static float gs_exp2f(float x) { return exp2f(x); }
    static double gs_expm1(double x) { return expm1(x); } static float gs_expm1f(float x) { return expm1f(x); }
    static double gs_log1p(double x) { return log1p(x); } static float gs_log1pf(float x) { return log1pf(x); }
    static double gs_sinh(double x) { return sinh(x); } static float gs_sinhf(float x) { return sinhf(x); }
    static double gs_cosh(double x) { return cosh(x); } static float gs_coshf(float x) { return coshf(x); }
    static double gs_tanh(double x) { return tanh(x); } static float gs_tanhf(float x) { return tanhf(x); }
    /* The shortest digits of a finite, nonzero x, as print writes them, into
       out: their count, x being 0.d1 d2 ... dn * 10^point. */
    static int64_t gs_f64_digits(double x,gg_slice out,int64_t *point) {
        char e[64],d[24];int p,c=0,k=0,i;char *m;double a=fabs(x);
        /* None for 0, NaN and the infinities; as many as out holds. */
        if(x!=x||isinf(x)||x==0)return 0;
        for(p=1;p<=17;p++){
            snprintf(e,sizeof e,"%.*e",p-1,a);
            c=0;for(m=e;*m&&*m!='e';m++)if(*m!='.')d[c++]=*m;
            k=atoi(m+1);
            if(gg_float_reads(d,c,k,a,0))break;
            gg_float_step(d,c,&k,strtod(e,NULL)<a);
            if(gg_float_reads(d,c,k,a,0))break;
        }
        while(c>1&&d[c-1]=='0')c--;
        if(c>out.len)c=(int)out.len;
        for(i=0;i<c;i++)((char*)out.data)[i]=d[i];
        *point=k+1; return c;
    }
    /* The first i with s[i] in a byte set (its 256 members first), -1 if none;
       of a pair, with s[i + d] in the second set too. */
    static int64_t gs_find_any(gg_slice s,const void *set) { const uint8_t *m=(const uint8_t*)set; int64_t i; for(i=0;i<s.len;i++)if(m[((uint8_t*)s.data)[i]])return i; return -1; }
    static int64_t gs_find_pair(gg_slice s,const void *a,int64_t d,const void *b) { const uint8_t *x=(const uint8_t*)a,*y=(const uint8_t*)b; int64_t i; for(i=0;i+d<s.len;i++)if(x[((uint8_t*)s.data)[i]]&&y[((uint8_t*)s.data)[i+d]])return i; return -1; }
    static uint8_t gs_trim_memory(void) { return 1; }
    static int64_t gs_os_time_ns(void) {
    #ifdef _WIN32
        FILETIME f; ULARGE_INTEGER u; GetSystemTimePreciseAsFileTime(&f); u.LowPart=f.dwLowDateTime; u.HighPart=f.dwHighDateTime; return (int64_t)((u.QuadPart-116444736000000000ULL)*100);
    #else
        struct timespec t; clock_gettime(CLOCK_REALTIME,&t); return (int64_t)t.tv_sec*1000000000+t.tv_nsec;
    #endif
    }
    static int64_t gs_os_clock_ns(void) {
    #ifdef _WIN32
        LARGE_INTEGER c,f; QueryPerformanceCounter(&c); QueryPerformanceFrequency(&f); return (int64_t)((double)c.QuadPart*1e9/(double)f.QuadPart);
    #else
        struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return (int64_t)t.tv_sec*1000000000+t.tv_nsec;
    #endif
    }
    static void gs_os_sleep_ms(int64_t ms) {
        if(ms<=0)return;
    #ifdef _WIN32
        Sleep((DWORD)ms);
    #else
        { struct timespec t; t.tv_sec=ms/1000; t.tv_nsec=(ms%1000)*1000000; nanosleep(&t,NULL); }
    #endif
    }
    static uint8_t gs_os_random_bytes(gg_slice out) {
    #ifdef _WIN32
        (void)out; return 0;
    #else
        FILE *f=fopen("/dev/urandom","rb"); size_t n; if(!f)return 0; n=out.len?fread(out.data,1,(size_t)out.len,f):0; fclose(f); return (uint8_t)(n==(size_t)out.len);
    #endif
    }
    static uint64_t gs_os_random_u64(void) { uint64_t v=0; if(!gs_os_random_bytes(gg_view(&v,8)))v=(uint64_t)gs_os_time_ns()^(uint64_t)gs_os_clock_ns(); return v; }
    /* One line of stdin, without its newline or a carriage return just
       before that newline; false at end of input. */
    static uint8_t gs_os_read_line(gg_reference out) {
        int c=getchar(); int64_t start; if(c==EOF)return 0; start=out.header->len;
        while(c!=EOF&&c!='\n'){ unsigned char b=(unsigned char)c; gg_append(out,&b,1,1); c=getchar(); }
        if(c=='\n'&&out.header->len>start&&((unsigned char*)out.header->base)[out.header->len-1]=='\r'){ out.header->len--; out.stack->top--; }
        return 1;
    }
    static void gs_os_read_stdin(gg_reference out) { unsigned char b[16384]; size_t n; while((n=fread(b,1,sizeof b,stdin))!=0)gg_append(out,b,(int64_t)n,1); }
    static uint8_t gs_os_read_stdin_max(gg_reference out,int64_t max) { unsigned char b[16384]; size_t n,want; int64_t got=0; while(got<max){ want=(size_t)(max-got<(int64_t)sizeof b?max-got:(int64_t)sizeof b); n=fread(b,1,want,stdin); if(!n)break; gg_append(out,b,(int64_t)n,1); got+=(int64_t)n; } return (uint8_t)(got>0); }
    static uint8_t gs_os_append_file(gg_slice path,gg_slice data) {
        char *p=gg_cstring(path);FILE *f=fopen(p,"ab");int ok;free(p);if(!f)return 0;
        ok=!data.len || fwrite(data.data,1,(size_t)data.len,f)==(size_t)data.len;if(fclose(f))ok=0;return (uint8_t)ok;
    }
    /* A file, never a directory (remove would take an empty one). */
    static uint8_t gs_os_remove_file(gg_slice path) { char *p=gg_cstring(path); int ok;
    #ifdef _WIN32
        ok=DeleteFileA(p)!=0;
    #else
        ok=unlink(p)==0;
    #endif
        free(p); return (uint8_t)ok; }
    /* Replaces `to` where it exists, in one step. */
    static uint8_t gs_os_rename_file(gg_slice from,gg_slice to) { char *a=gg_cstring(from),*b=gg_cstring(to); int ok;
    #ifdef _WIN32
        ok=MoveFileExA(a,b,MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)!=0;
    #else
        ok=rename(a,b)==0;
    #endif
        free(a); free(b); return (uint8_t)ok; }
    static uint64_t gs_os_random_u64(void);
    /* The data in a new file beside path, created only where nothing has its
       name (path, a random tag and .tmp), flushed to the disk and renamed
       over path, which holds its old contents or all the new ones; on a
       failure the new file is removed. The file keeps the mode of the one it
       replaces. */
    static uint8_t gs_os_write_file_atomic(gg_slice path,gg_slice data) {
        char *p=gg_cstring(path), *t=malloc((size_t)path.len+24); int tries,s,k,ok=0; uint64_t tag;
        if(!t){free(p);return 0;}
        for(tries=0;tries<8;tries++){
            tag=gs_os_random_u64(); memcpy(t,p,(size_t)path.len); k=(int)path.len; t[k++]='.';
            for(s=60;s>=0;s-=4)t[k++]="0123456789abcdef"[(tag>>s)&15];
            memcpy(t+k,".tmp",5);
    #ifdef _WIN32
            { FILE *f; if(GetFileAttributesA(t)!=INVALID_FILE_ATTRIBUTES)continue; f=fopen(t,"wb"); if(!f)break;
              ok=!data.len||fwrite(data.data,1,(size_t)data.len,f)==(size_t)data.len; if(fflush(f))ok=0; if(fclose(f))ok=0;
              if(ok)ok=MoveFileExA(t,p,MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)!=0; if(!ok)DeleteFileA(t); break; }
    #else
            { int fd=open(t,O_WRONLY|O_CREAT|O_EXCL,0666); const unsigned char *d=(const unsigned char*)data.data; int64_t left=data.len; struct stat st;
              if(fd<0){ if(errno==EEXIST)continue; break; }
              ok=1; if(stat(p,&st)==0)ok=fchmod(fd,st.st_mode&0777)==0;
              while(ok&&left>0){ ssize_t w=write(fd,d,left>(1<<30)?(size_t)1<<30:(size_t)left); if(w<0&&errno==EINTR)continue; ok=w>0; if(ok){d+=w;left-=w;} }
              ok=ok&&fsync(fd)==0; if(close(fd)!=0)ok=0;
              ok=ok&&rename(t,p)==0; if(!ok)unlink(t); break; }
    #endif
        }
        free(p); free(t); return (uint8_t)ok;
    }
    /* Up to max bytes from offset appended, their count; -1 on a failure,
       which appends nothing. */
    static int64_t gs_os_read_file_range(gg_slice path,int64_t offset,int64_t max,gg_reference out) {
        char *p; FILE *f; unsigned char b[16384]; size_t n,want; int64_t got=0,len=out.header->len; size_t top=out.stack->top; int seek;
        if(offset<0||max<0)return -1;
        p=gg_cstring(path); f=fopen(p,"rb"); free(p); if(!f)return -1;
    #ifdef _WIN32
        seek=_fseeki64(f,offset,SEEK_SET)==0;
    #else
        seek=(int64_t)(off_t)offset==offset&&fseeko(f,(off_t)offset,SEEK_SET)==0;
    #endif
        if(!seek){ fclose(f); return -1; }
        while(got<max){ want=(size_t)(max-got<(int64_t)sizeof b?max-got:(int64_t)sizeof b); n=fread(b,1,want,f); if(!n)break; gg_append(out,b,(int64_t)n,1); got+=(int64_t)n; }
        if(ferror(f)){ out.header->len=len; out.stack->top=top; fclose(f); return -1; } fclose(f); return got;
    }
    /* True where path is a directory afterwards, one already there included. */
    static uint8_t gs_os_make_dir(gg_slice path) { char *p=gg_cstring(path); int ok;
    #ifdef _WIN32
        ok=CreateDirectoryA(p,NULL)!=0;
    #else
        ok=mkdir(p,0777)==0;
    #endif
        free(p); return (uint8_t)(ok||gg_path_kind(path)==2); }
    static uint8_t gs_os_is_dir(gg_slice path) { return (uint8_t)(gg_path_kind(path)==2); }
    /* An empty directory. */
    static uint8_t gs_os_remove_dir(gg_slice path) { char *p=gg_cstring(path); int ok;
    #ifdef _WIN32
        ok=RemoveDirectoryA(p)!=0;
    #else
        ok=rmdir(p)==0;
    #endif
        free(p); return (uint8_t)ok; }
    static int gg_name_order(const void *a,const void *b) { return strcmp(*(const char *const *)a,*(const char *const *)b); }
    /* The name of every entry but . and .. appended, in bytewise order, each
       with a newline after it (a name holding one is left out); on a failure,
       nothing. */
    static uint8_t gs_os_list_dir(gg_slice path,gg_reference out) {
        char *p=gg_cstring(path), **v=NULL; size_t count=0,cap=0,i; int ok=1;
    #ifdef _WIN32
        { char *pattern=malloc(strlen(p)+3); WIN32_FIND_DATAA e; HANDLE h; size_t n=strlen(p);
          if(!pattern){free(p);return 0;} memcpy(pattern,p,n); if(n&&p[n-1]!='/'&&p[n-1]!='\\'&&p[n-1]!=':')pattern[n++]='\\'; pattern[n++]='*'; pattern[n]=0;
          h=FindFirstFileA(pattern,&e); free(pattern);
          if(h==INVALID_HANDLE_VALUE){ free(p); return 0; }
          do { const char *w=e.cFileName; if(w[0]=='.'&&(!w[1]||(w[1]=='.'&&!w[2])))continue; if(strchr(w,'\n'))continue;
               if(count==cap){ char **g=realloc(v,(cap=cap?cap*2:64)*sizeof *v); if(!g){ok=0;break;} v=g; }
               if(!(v[count]=malloc(strlen(w)+1))){ok=0;break;} strcpy(v[count++],w); } while(FindNextFileA(h,&e));
          FindClose(h); }
    #else
        { DIR *d=opendir(p); struct dirent *e;
          if(!d){ free(p); return 0; }
          for(;;){ errno=0; e=readdir(d); if(!e){ ok=errno==0; break; }
               { const char *w=e->d_name; if(w[0]=='.'&&(!w[1]||(w[1]=='.'&&!w[2])))continue; if(strchr(w,'\n'))continue;
                 if(count==cap){ char **g=realloc(v,(cap=cap?cap*2:64)*sizeof *v); if(!g){ok=0;break;} v=g; }
                 if(!(v[count]=malloc(strlen(w)+1))){ok=0;break;} strcpy(v[count++],w); } }
          closedir(d); }
    #endif
        if(ok){ qsort(v,count,sizeof *v,gg_name_order); for(i=0;i<count;i++){ gg_append(out,v[i],(int64_t)strlen(v[i]),1); gg_append(out,"\n",1,1); } }
        for(i=0;i<count;i++)free(v[i]); free(v); free(p); return (uint8_t)ok;
    }
    static uint8_t gs_os_resource_dir(gg_reference out) { (void)out; return 0; }
    /* Before gs_os_arg, which ends the runtime: difftest takes what follows it as the C's types. */
    static uint8_t gs_os_getenv(gg_slice name,gg_reference out) { char*n=gg_cstring(name);const char*v=getenv(n);free(n);if(!v)return 0;gg_append(out,v,(int64_t)strlen(v),1);return 1; }
    static void gs_os_arg(int64_t i,gg_reference out) { if(i>=0 && i<gg_argc)gg_append(out,gg_argv[i],(int64_t)strlen(gg_argv[i]),1); }
    """;
}
