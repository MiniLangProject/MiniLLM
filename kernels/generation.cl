// SPDX-License-Identifier: Apache-2.0
// Stateless operators for the MiniLang graph. Offsets in the activation arena
// are 32-bit float indices. Only the first buffer contains packed file bytes.
#define OP(name) kernel void name(global const uchar *w, global float *a, int16 p)
#define INDEX int i=get_global_id(0); if(i>=p.s0) return
#define HALF(b) vload_half(0,(global const half*)(b))
inline float unpack(global const uchar *b,int t,int i) {
    if(t==0) return ((global const float*)b)[i];
    if(t==1) return HALF(b+i*2);
    if(t==30) return as_float(((uint)((global const ushort*)b)[i])<<16);
    if(t==40) {
        int u=b[i], e=(u>>3)&15;
        return (u&128?-1.f:1.f)*ldexp((float)((u&7)+(e?8:0)),max(e,1)-10);
    }
    int j=i%32;
    if(t==2) {
        b+=i/32*18;
        return HALF(b)*(((b[2+j%16]>>(j/16*4))&15)-8);
    }
    if(t==8) {
        b+=i/32*34;
        return HALF(b)*(char)b[2+j];
    }
    int l=i%256, g=l/32;
    if(t==10) {
        b+=i/256*84;
        int s=b[l/16], q=(b[16+l/128*32+j]>>(g%4*2))&3;
        return HALF(b+80)*(s&15)*q-HALF(b+82)*(s>>4);
    }
    if(t==12) {
        b+=i/256*144;
        int sc=g<4?b[4+g]&63:(b[8+g]&15)|((b[g]>>6)<<4);
        int mn=g<4?b[8+g]&63:(b[8+g]>>4)|((b[g+4]>>6)<<4);
        int q=(b[16+g/2*32+j]>>(g%2*4))&15;
        return HALF(b)*sc*q-HALF(b+2)*mn;
    }
    b+=i/256*210;
    int lo=(b[l/128*64+l%64]>>(g%4/2*4))&15;
    int hi=(b[128+l/128*32+j]>>(g%4*2))&3;
    return HALF(b+208)*(char)b[192+l/16]*(lo+16*hi-32);
}
OP(decode) {
    INDEX;
    int j=p.s3+i;
    if(p.s4) j=(int)a[p.s4+i/p.s5]*p.s5+i%p.s5;
    a[p.s1+i]=unpack(w,p.s2,j)*as_float(p.s6);
}
OP(moveRows) {
    INDEX;
    int r=i/p.s3,c=i%p.s3;
    a[p.s1+r*p.s4+c]=a[p.s2+r*p.s5+c];
}
OP(swiglu) {
    INDEX;
    int start=p.s2+i+i/p.s3*p.s3;
    float x=a[start];
    a[p.s1+i]=x/(1+exp(-x))*a[start+p.s3];
}
OP(point) {
    INDEX;
    int c=i%p.s5;
    float x=a[p.s2+i], y=p.s3?a[p.s3+i]:0, z=p.s4?a[p.s4+c]:0;
    switch(p.s6) {
    case 0:x+=y+z;break;
    case 1:x=x/(1+exp(-x));break;
    case 2:x=x*y;break;
    case 3:x=0.5f*x*(1+erf(0.70710678f*x));break;
    case 4:x=x/(1+exp(-1.702f*x));break;
    case 5:x=0.5f*x*(1+tanh(0.79788456f*x*(1+0.044715f*x*x)));break;
    case 6:x+=y*z;break;
    case 7:x=x*(1+z)+a[p.s7+c];break;
    case 8:x+=as_float(p.s7)*y;break;
    case 9:x=x*as_float(p.s7)+as_float(p.s8);break;
    case 10:x=x*sqrt(z+1e-4f)+a[p.s7+c];break;
    case 11:x=x/(1+exp(-x))*y;break;
    case 12:x=0;break;
    case 13:x=x/(1+exp(-y));break;
    }
    a[p.s1+i]=x;
}

// NVIDIA Ampere or newer. A warp consumes one contiguous 8 x 16 half
// fragment at a time. Each lane holds K pairs (2j,2j+1) and (2j+8,2j+9).
#ifdef MLLM_MMA
#define MMA_ROWS 4
#define MMA_COLS 8
inline uint pair16(float x,float y) {
    uint d;
    asm("cvt.rn.f16x2.f32 %0,%1,%2;" : "=r"(d) : "f"(y),"f"(x));
    return d;
}
inline float4 mma16(uint2 a, uint2 b, uint2 c, float4 sum) {
    float x=sum.x,y=sum.y,z=sum.z,w=sum.w;
    asm("mma.sync.aligned.m16n8k16.row.col.f32.f16.f16.f32 {%0,%1,%2,%3},{%4,%5,%6,%7},{%8,%9},{%0,%1,%2,%3};"
        : "+f"(x),"+f"(y),"+f"(z),"+f"(w)
        : "r"(a.x),"r"(b.x),"r"(a.y),"r"(b.y),"r"(c.x),"r"(c.y));
    return (float4)(x,y,z,w);
}
inline float2 readPair(global const uchar *w, global const float *a, int base, int kind, int at) {
    if(kind<0) return vload2(0,a+base+at);
    return (float2)(unpack(w,kind,at),unpack(w,kind,at+1));
}
OP(packMatrix) {
    INDEX;
    int k=p.s2,r=(i/(k*2))*8+(i/4)%8,col=(i/32)%(k/16)*16+(i%4)*2;
    uint2 packed=(uint2)(0);
    if(r<p.s1) {
        float2 lo=readPair(w,a,p.s3,p.s5,r*k+col);
        float2 hi=readPair(w,a,p.s3,p.s5,r*k+col+8);
        packed=(uint2)(pair16(lo.x,lo.y),pair16(hi.x,hi.y));
    }
    ((global uint2*)(a+p.s4))[i]=packed;
}
// Arrange both sides of the convolution with channels contiguous. Gather
// directly into the MMA layout instead of materialising FP32 im2col.
OP(packConv) {
    INDEX;
    int rows=p.s1,k=p.s2,channels=p.s3,depth=channels*k*k;
    int row=(i/(depth*2))*8+(i/4)%8,col=(i/32)%(depth/16)*16+(i%4)*2;
    int tap=col/channels,c=col%channels;
    uint2 packed=(uint2)(0);
    if(p.s6==0) {
        int at=p.s4+row*depth+c*k*k+tap;
        packed=(uint2)(pair16(a[at],a[at+k*k]),pair16(a[at+8*k*k],a[at+9*k*k]));
    } else if(row<rows) {
        int width=p.s6,scale=p.s8,pos=row+p.s9;
        int x=pos%width+tap%k-k/2,y=pos/width+tap/k-k/2;
        if(x>=0 && x<width && y>=0 && y<p.s7) {
            int at=p.s4+((y/scale)*(width/scale)+x/scale)*channels+c;
            packed=(uint2)(pair16(a[at],a[at+1]),pair16(a[at+8],a[at+9]));
        }
    }
    ((global uint2*)(a+p.s5))[i]=packed;
}
OP(tensorProduct) {
    int l=get_local_id(0),i=l/4,j=(l%4)*2;
    // Consecutive groups reuse the same packed weight tile across rows.
    int m=p.s0,n=p.s1,k=p.s2,r=get_group_id(0)*16*MMA_ROWS,c=get_group_id(1)*8*MMA_COLS;
    global const uint2 *A=(global const uint2*)(a+p.s3);
    global const uint2 *B=(global const uint2*)(a+p.s4);
    float4 sums[MMA_ROWS][MMA_COLS]={0};
    for(int h=0;h<k;h+=16) {
        uint2 ax[MMA_ROWS*2],bx[MMA_COLS];
        #pragma unroll
        for(int t=0;t<MMA_ROWS*2;t++) ax[t]=A[(r/8+t)*(k*2)+h*2+l];
        #pragma unroll
        for(int t=0;t<MMA_COLS;t++) bx[t]=B[(c/8+t)*(k*2)+h*2+l];
        #pragma unroll
        for(int y=0;y<MMA_ROWS;y++) {
            #pragma unroll
            for(int x=0;x<MMA_COLS;x++)
                sums[y][x]=mma16(ax[2*y],ax[2*y+1],bx[x],sums[y][x]);
        }
    }
    #pragma unroll
    for(int y=0;y<MMA_ROWS;y++) {
        #pragma unroll
        for(int x=0;x<MMA_COLS;x++) {
            int row=r+16*y+i,col=c+8*x+j;
            int dst=p.s5+row*n+col;
            float2 bias=p.s6?vload2(0,a+p.s6+col):(float2)(0);
            if(row<m) vstore2(sums[y][x].xy+bias,0,a+dst);
            if(row+8<m) vstore2(sums[y][x].zw+bias,0,a+dst+n*8);
        }
    }
}

#ifdef MLLM_INT8
// Symmetric per-row activation and per-output weight quantization. Rows are
// padded to 64 and each 8 x 32 fragment is contiguous for one warp load.
// Scales follow the signed bytes. SD stores its bias after the scales.
kernel void packInt8(global uchar *w, global float *a, int16 p) {
    int r=get_group_id(0),l=get_local_id(0),k=p.s1,padded=p.s2;
    global const float *src=a+p.s3;
    global uint *out=p.s5?(global uint*)w:(global uint*)(a+p.s4);
    local float peak[128];
    float maximum=0;
    if(r<p.s0) {
        for(int j=l;j<k/4;j+=128) {
            float4 v=fabs(vload4(j,src+r*k));
            maximum=fmax(maximum,fmax(fmax(v.x,v.y),fmax(v.z,v.w)));
        }
    }
    peak[l]=maximum;
    barrier(CLK_LOCAL_MEM_FENCE);
    for(int s=64;s;s/=2) {
        if(l<s) peak[l]=fmax(peak[l],peak[l+s]);
        barrier(CLK_LOCAL_MEM_FENCE);
    }
    float scale=peak[0]/127.f;
    float inv=scale>0?1.f/scale:0;
    if(!l) out[padded*k/4+r]=as_uint(scale);
    if(!l && p.s5==2) out[padded*k/4+padded+r]=as_uint(a[p.s6+r]);
    for(int j=l;j<k/4;j+=128) {
        float4 v=r<p.s0?vload4(j,src+r*k):(float4)(0);
        int dst=(r/8)*k*2+(j/8)*64+(r%8)*8+(j%4)*2+(j%8)/4;
        out[dst]=as_uint(convert_char4_sat_rte(v*inv));
    }
}

inline int4 mma8(uint2 a,uint2 b,uint2 c,int4 sum) {
    int x=sum.x,y=sum.y,z=sum.z,w=sum.w;
    asm("mma.sync.aligned.m16n8k32.row.col.s32.s8.s8.s32 {%0,%1,%2,%3},{%4,%5,%6,%7},{%8,%9},{%0,%1,%2,%3};"
        : "+r"(x),"+r"(y),"+r"(z),"+r"(w)
        : "r"(a.x),"r"(b.x),"r"(a.y),"r"(b.y),"r"(c.x),"r"(c.y));
    return (int4)(x,y,z,w);
}

// 64 x 64 result tile. For SwiGLU the right half holds the corresponding
// up projection, so the full pair never has to go through global memory.
inline void int8Product(global const uchar *w,global float *a,int16 p,int mode) {
    int gate=mode==1;
    int l=get_local_id(0),i=l/4,j=(l%4)*2;
    int m=p.s0,n=p.s1,k=p.s2,r=get_group_id(0)*64,c=get_group_id(1)*(gate?32:64);
    global const uint2 *A=(global const uint2*)(a+p.s3);
    global const uint2 *B=(global const uint2*)w;
    global const float *as=a+p.s3+get_num_groups(0)*64*k/4;
    global const float *bs=(global const float*)(w+n*k*(gate?2:1));
    int4 sums[4][8]={0};
    for(int h=0;h<k;h+=32) {
        uint2 ax[8],bx[8];
        #pragma unroll
        for(int t=0;t<8;t++) {
            ax[t]=A[(r/8+t)*k+h+l];
            bx[t]=B[(c/8+t+(gate && t>=4?n/8-4:0))*k+h+l];
        }
        #pragma unroll
        for(int y=0;y<4;y++) {
            #pragma unroll
            for(int x=0;x<8;x++)
                sums[y][x]=mma8(ax[2*y],ax[2*y+1],bx[x],sums[y][x]);
        }
    }
    #pragma unroll
    for(int y=0;y<4;y++) {
        int row=r+16*y+i;
        float4 scale=(float4)(as[row],as[row],as[row+8],as[row+8]);
        #pragma unroll
        for(int x=0;x<(gate?4:8);x++) {
            int col=c+8*x+j;
            float4 value=convert_float4(sums[y][x])*scale*vload2(0,bs+col).xyxy;
            if(gate) {
                float4 up=convert_float4(sums[y][x+4])*scale*vload2(0,bs+n+col).xyxy;
                value=value/(1.f+exp(-value))*up;
            } else if(mode>=2) {
                value+=vload2(0,bs+n+col).xyxy;
                if(mode==3) value=0.5f*value*(1.f+tanh(0.79788456f*value*(1.f+0.044715f*value*value)));
            }
            int dst=p.s4+row*n+col;
            if(row<m) vstore2(value.xy,0,a+dst);
            if(row+8<m) vstore2(value.zw,0,a+dst+n*8);
        }
    }
}
OP(linearInt8) { int8Product(w,a,p,0); }
OP(swigluInt8) { int8Product(w,a,p,1); }
OP(biasInt8) { int8Product(w,a,p,2); }
OP(geluInt8) { int8Product(w,a,p,3); }
#endif

// Unmasked image self-attention. Store K and transposed V in the same
// 8 x 16 layout as the projections so a warp can stream both in order.
OP(packAttention) {
    INDEX;
    int rows=p.s1,d=p.s2,pad=p.s3,heads=p.s4,head=get_group_id(1);
    int lane=i%32,y=lane/4,x=2*(lane%4),block=i/32;
    int row=(block/(d/16))*8+y,col=block%(d/16)*16+x;
    int stride=d*heads,offset=row*stride+head*d+col;
    int dst=head*p.s0+i;
    uint2 q=(uint2)(0),k=(uint2)(0);
    if(row<rows) {
        global const float *qa=a+p.s5+offset,*ka=a+p.s6+offset;
        q=(uint2)(pair16(qa[0],qa[1]),pair16(qa[8],qa[9]));
        k=(uint2)(pair16(ka[0],ka[1]),pair16(ka[8],ka[9]));
    }
    ((global uint2*)(a+p.s8))[dst]=q;
    ((global uint2*)(a+p.s9))[dst]=k;
    row=block%(pad/16)*16+x;
    col=(block/(pad/16))*8+y;
    int start=p.s7+head*d+col+row*stride;
    uint lo=pair16(row<rows?a[start]:0,row+1<rows?a[start+stride]:0);
    uint hi=pair16(row+8<rows?a[start+8*stride]:0,row+9<rows?a[start+9*stride]:0);
    ((global uint2*)(a+p.sa))[dst]=(uint2)(lo,hi);
}

inline float exchange(float x,int delta) {
    float y;
    asm("shfl.sync.bfly.b32 %0,%1,%2,31,0xffffffff;" : "=f"(y) : "f"(x),"r"(delta));
    return y;
}
#ifdef MLLM_INT8
// Fuse FLUX's 128-wide RMS norms, rotary embedding and the attention
// layout conversion. A warp handles a row. Eight warps transpose V together.
inline float fluxScale(float4 x) {
    float2 s=x.xy*x.xy+x.zw*x.zw;
    #pragma unroll
    for(int delta=16;delta;delta/=2) {
        s.x+=exchange(s.x,delta);
        s.y+=exchange(s.y,delta);
    }
    return rsqrt((s.x+s.y)/128.f+1e-6f);
}
inline uint rotatedHalf(float2 x,float2 sc) {
    return pair16(x.x*sc.x-x.y*sc.y,x.x*sc.y+x.y*sc.x);
}
OP(fluxAttentionInput) {
    int t=get_local_id(0),l=t%32,warp=t/32,block=get_group_id(0);
    int head=get_group_id(1),row=block*8+warp,pad=p.s1;
    int offset=row*3072+head*128;
    float4 q=(float4)(0),k=q,v=q;
    if(row<p.s0) {
        q=(float4)(vload2(l,a+p.s2+offset),vload2(l,a+p.s2+offset+64));
        k=(float4)(vload2(l,a+p.s3+offset),vload2(l,a+p.s3+offset+64));
        v=vload4(l,a+p.s4+offset);
    }
    local float tile[8][129];
    vstore4(v,l,tile[warp]);
    barrier(CLK_LOCAL_MEM_FENCE);
    #pragma unroll
    for(int h=0;h<2;h++) {
        int col=t/4+h*64,j=2*(t%4);
        int dst=head*pad*32+(col/8)*pad*2+(block/2)*32+(col%8)*4+t%4;
        ((global uint*)(a+p.s9))[dst*2+block%2]=pair16(tile[j][col],tile[j+1][col]);
    }
    q*=fluxScale(q);
    k*=fluxScale(k);
    int pixel=row-p.sb;
    float freq=pow(10000.f,-(float)(l%16)/16);
    #pragma unroll
    for(int h=0;h<2;h++) {
        int axis=l/16+2*h;
        float pos=pixel<0?(axis==3?row:0):(axis==1?pixel/p.sa*0.5f:axis==2?pixel%p.sa*0.5f:0);
        float angle=pos*freq;
        float2 sc=(float2)(cos(angle),sin(angle));
        int dst=head*pad*32+block*256+(l/8)*32+warp*4+l%4+h*128;
        int word=dst*2+(l/4)%2;
        float2 qv=(h?q.zw:q.xy)*vload2(l+h*32,a+p.s5);
        float2 kv=(h?k.zw:k.xy)*vload2(l+h*32,a+p.s6);
        ((global uint*)(a+p.s7))[word]=rotatedHalf(qv,sc);
        ((global uint*)(a+p.s8))[word]=rotatedHalf(kv,sc);
    }
}
#endif
inline float rowMax(float x) {
    x=fmax(x,exchange(x,1));
    return fmax(x,exchange(x,2));
}
inline float rowSum(float x) {
    x+=exchange(x,1);
    return x+exchange(x,2);
}
// SD3.5 projects Q, K and V in one matrix. Split them and apply the two
// per-head RMS norms in one pass. Each warp handles one 64-channel head.
inline float headScale(float x,float y) {
    float sum=x*x+y*y;
    #pragma unroll
    for(int delta=16;delta;delta/=2) sum+=exchange(sum,delta);
    return rsqrt(sum/64.f+1e-6f);
}
#ifdef MLLM_INT8
// The joint attention can cross from text to image in the middle of
// an 8-row tile. Normalize each head with the corresponding stream's
// weights, then write Q/K and transposed V in the attention kernel layout.
OP(sdAttentionInput) {
    int t=get_local_id(0),l=t%32,warp=t/32,block=get_group_id(0);
    int head=get_group_id(1),row=block*8+warp,pad=p.s1;
    int text=row<p.s2;
    int src=(text?p.s3:p.s4)+(text?row:row-p.s2)*4608+head*64+l;
    int qw=(text?p.s5:p.s7)+l,kw=(text?p.s6:p.s8)+l;
    float q=0,qh=0,k=0,kh=0,v=0,vh=0;
    if(row<p.s0) {
        q=a[src]; qh=a[src+32]; k=a[src+1536]; kh=a[src+1568];
        v=a[src+3072]; vh=a[src+3104];
        float qs=headScale(q,qh),ks=headScale(k,kh);
        q=q*qs*a[qw]; qh=qh*qs*a[qw+32];
        k=k*ks*a[kw]; kh=kh*ks*a[kw+32];
    }
    // Even lanes write pairs from channels 0..31, odd lanes from 32..63.
    int odd=l%2,j=l/2+odd*16;
    float qPair=exchange(odd?q:qh,1),kPair=exchange(odd?k:kh,1);
    int word=(head*pad*16+block*128+(j/8)*32+warp*4+j%4)*2+(j/4)%2;
    ((global uint*)(a+p.s9))[word]=odd?pair16(qPair,qh):pair16(q,qPair);
    ((global uint*)(a+p.sa))[word]=odd?pair16(kPair,kh):pair16(k,kPair);
    local float tile[8][65];
    tile[warp][l]=v; tile[warp][l+32]=vh;
    barrier(CLK_LOCAL_MEM_FENCE);
    int col=t/4,y=(t%4)*2;
    int dst=head*pad*16+(col/8)*pad*2+(block/2)*32+(col%8)*4+t%4;
    ((global uint*)(a+p.sb))[dst*2+block%2]=pair16(tile[y][col],tile[y+1][col]);
}
#endif
OP(splitQkv) {
    int l=get_local_id(0),head=get_group_id(0),offset=head*64+l;
    int src=p.s0+offset+head/24*3072;
    float q=a[src],qh=a[src+32],k=a[src+1536],kh=a[src+1568];
    float qs=headScale(q,qh),ks=headScale(k,kh);
    a[p.s1+offset]=q*qs*a[p.s4+l];
    a[p.s1+offset+32]=qh*qs*a[p.s4+l+32];
    a[p.s2+offset]=k*ks*a[p.s5+l];
    a[p.s2+offset+32]=kh*ks*a[p.s5+l+32];
    a[p.s3+offset]=a[src+3072];
    a[p.s3+offset+32]=a[src+3104];
}
// One warp owns 16 query rows. Online softmax rescales accumulated values
// when a new block increases the row maximum. No quadratic score buffer.
inline void imageAttention(global float *a,int16 p,int d) {
    int l=get_local_id(0),i=l/4,j=(l%4)*2;
    int r=get_group_id(0)*16,head=get_group_id(1),rows=p.s0,pad=p.s1;
    int start=head*pad*d/4+l;
    global const uint2 *Q=(global const uint2*)(a+p.s3)+start+(r/8)*2*d;
    global const uint2 *K=(global const uint2*)(a+p.s4)+start;
    global const uint2 *V=(global const uint2*)(a+p.s5)+start;
    uint2 qa[8],qb[8];
    float4 out[16]={0};
    float2 peak=(float2)(-INFINITY),total=(float2)(0);
    #pragma unroll
    for(int h=0;h<d/16;h++) {
        qa[h]=Q[h*32];
        qb[h]=Q[h*32+2*d];
    }
    for(int t=0;t<pad;t+=128) {
        float4 s[16]={0};
        #pragma unroll
        for(int h=0;h<d/16;h++) {
            #pragma unroll
            for(int b=0;b<16;b++)
                s[b]=mma16(qa[h],qb[h],K[(t/8+b)*2*d+h*32],s[b]);
        }
        float2 mx=peak;
        #pragma unroll
        for(int b=0;b<16;b++) {
            int key=t+b*8+j;
            s[b]*=as_float(p.s7);
            if(t+128>rows) {
                if(key>=rows) s[b].xz=(float2)(-INFINITY);
                if(key+1>=rows) s[b].yw=(float2)(-INFINITY);
            }
            mx=fmax(mx,fmax(s[b].xz,s[b].yw));
        }
        mx=(float2)(rowMax(mx.x),rowMax(mx.y));
        float2 factor=native_exp2(peak-mx);
        peak=mx;
        total*=factor;
        #pragma unroll
        for(int b=0;b<16;b++) {
            s[b]=native_exp2(s[b]-mx.xxyy);
            total+=s[b].xz+s[b].yw;
        }
        #pragma unroll
        for(int b=0;b<d/8;b++) out[b]*=factor.xxyy;
        #pragma unroll
        for(int h=0;h<8;h++) {
            float4 f=s[2*h],g=s[2*h+1];
            uint2 top=(uint2)(pair16(f.x,f.y),pair16(g.x,g.y));
            uint2 bottom=(uint2)(pair16(f.z,f.w),pair16(g.z,g.w));
            #pragma unroll
            for(int b=0;b<d/8;b++)
                out[b]=mma16(top,bottom,V[b*pad*2+t*2+h*32],out[b]);
        }
    }
    float2 inv=1.f/(float2)(rowSum(total.x),rowSum(total.y));
    int row=r+i,stride=p.s2*d,dst=p.s6+row*stride+head*d+j;
    #pragma unroll
    for(int b=0;b<d/8;b++) {
        if(row<rows) vstore2(out[b].xy*inv.x,0,a+dst+b*8);
        if(row+8<rows) vstore2(out[b].zw*inv.y,0,a+dst+8*stride+b*8);
    }
}
OP(imageAttention64) { imageAttention(a,p,64); }
OP(imageAttention128) { imageAttention(a,p,128); }
#endif

// 64 x 64 result tile, 16-deep shared tiles, register-blocked accumulators.
OP(product) {
    int u=get_local_id(0),v=get_local_id(1);
    int m=p.s0,n=p.s1,k=p.s2,r=get_group_id(1)*64,c=get_group_id(0)*64;
    // mode 0 is a linear projection, 1 computes Q.K^T and 2 computes P.V.
    // Row strides allow grouped-query attention without expanding K and V.
    int mode=p.s7,head=get_group_id(2),heads=mode?p.s8:1,kv=mode?p.s9:1;
    int startA=p.s3+head*k,startB=p.s4+head*kv/heads*(mode==2?n:k);
    local float A[16][65],B[16][65];
    float4 sums[4]={(float4)(0),(float4)(0),(float4)(0),(float4)(0)};
    for(int h=0;h<k;h+=16) {
        for(int t=0;t<64;t+=16) {
            A[u][v+t]=(r+v+t<m && h+u<k)?a[startA+(r+v+t)*k*heads+h+u]:0;
            if(mode==2)
                B[v][u+t]=(c+u+t<n && h+v<k)?a[startB+(h+v)*n*kv+c+u+t]:0;
            else
                B[u][v+t]=(c+v+t<n && h+u<k)?a[startB+(c+v+t)*k*kv+h+u]:0;
        }
        barrier(CLK_LOCAL_MEM_FENCE);
        for(int d=0;d<16;d++) {
            float4 b=vload4(0,&B[d][u*4]);
            for(int j=0;j<4;j++) sums[j]=fma((float4)(A[d][v+j*16]),b,sums[j]);
        }
        barrier(CLK_LOCAL_MEM_FENCE);
    }
    for(int j=0;j<4;j++) for(int t=0;t<4;t++) {
        int y=r+v+16*j,x=c+u*4+t;
        if(y<m && x<n) {
            float value=sums[j][t];
            if(mode==1) {
                int row=y+p.sa;
                value*=as_float(p.sb);
                if(p.sc && (x>row+p.sd || x>=p.sc)) value=-INFINITY;
                if(p.sf && x<=row-p.sf) value=-INFINITY;
                if(p.se) value+=a[p.se+(row*n+x)*heads+head];
            }
            a[p.s5+(y*heads+head)*n+x]=value+(p.s6?a[p.s6+x]:0);
        }
    }
}
#define REDUCE(op) barrier(CLK_LOCAL_MEM_FENCE); for(int s=64;s;s/=2){ if(l<s) buf[l]=op(buf[l],buf[l+s]); barrier(CLK_LOCAL_MEM_FENCE); }
#define PLUS(a,b) ((a)+(b))
// Decoder group norm spans up to a million pixels. Distribute each
// channel group over many workgroups, keeping both passes in FP32.
OP(groupSum) {
    int l=get_local_id(0),part=get_group_id(0),group=get_group_id(1);
    int width=p.s1/32,parts=get_num_groups(0);
    local float buf[128];
    float mean=p.s4?a[p.s4+group]:0.f;
    float sum=0;
    for(int i=part*128+l;i<p.s0*width;i+=parts*128) {
        int pos=p.s2+i/width*p.s1+group*width+i%width;
        float x=a[pos]-mean;
        sum+=p.s4?x*x:x;
    }
    buf[l]=sum; REDUCE(PLUS);
    if(!l) a[p.s3+group*parts+part]=buf[0];
}
OP(groupStat) {
    int l=get_local_id(0),group=get_group_id(0);
    local float buf[128];
    float sum=0;
    for(int i=l;i<p.s0;i+=128) sum+=a[p.s1+group*p.s0+i];
    buf[l]=sum; REDUCE(PLUS);
    if(!l) {
        float x=buf[0]/p.s3;
        a[p.s2+group]=p.s4?rsqrt(x+1e-6f):x;
    }
}
OP(groupApply) {
    INDEX;
    int c=i%p.s1,group=c/(p.s1/32);
    float x=(a[p.s2+i]-a[p.s4+group])*a[p.s5+group];
    x=x*a[p.s6+c]+a[p.s7+c];
    a[p.s3+i]=p.s8?x/(1+exp(-x)):x;
}
OP(norm) {
    int l=get_local_id(0),r=get_group_id(0),n=p.s0,step=p.s6;
    local float buf[128];
    int row=p.s1+r%step*n;
    int offset=row+(r/step)*step*n;
    int width=n*step;
    float x=0,avg=0;
    if(!p.s4) {
        for(int i=l;i<n*p.s7;i+=128) x+=a[offset+i/n*width+i%n];
        buf[l]=x; REDUCE(PLUS);
        avg=buf[0]/(n*p.s7); barrier(CLK_LOCAL_MEM_FENCE);
    }
    x=0;
    for(int i=l;i<n*p.s7;i+=128) {
        float v=a[offset+i/n*width+i%n]-avg;
        x+=v*v;
    }
    buf[l]=x; REDUCE(PLUS);
    float scale=rsqrt(buf[0]/(n*p.s7)+as_float(p.s5));
    for(int i=l;i<n*p.s7;i+=128) {
        int j=i/n*width+i%n, c=r%step*n+i%n;
        float z=(a[offset+j]-avg)*scale;
        if(p.s2) z*=a[p.s2+c]+p.s9;
        if(p.s3) z+=a[p.s3+c];
        a[p.s8+offset-p.s1+j]=z;
    }
}
inline void rotatePair(global float *x,global float *y,float f) {
    float u=*x,v=*y;
    *x=u*cos(f)-v*sin(f);
    *y=v*cos(f)+u*sin(f);
}
OP(rope) {
    INDEX;
    int row=i/p.s2,j=i%p.s2,base=p.s1+2*row*p.s2;
    int token=row/p.s3;
    // Keep split and adjacent layouts separate. Merging their indices
    // after pow() breaks the OpenCL compiler on some Radeon drivers.
    if(p.s4==0) {
        int pos=token>=p.s5?1:token;
        float f=pos*pow(5000000.f,-(float)j/p.s2);
        rotatePair(a+base+j,a+base+j+p.s2,f);
    } else {
        int axis=j/16,t=token-p.s5;
        float pos=t<0?(axis==3?token:0):(axis==1?t/p.s4*0.5f:axis==2?t%p.s4*0.5f:0);
        float f=pos*pow(10000.f,-(float)(j%16)/16);
        rotatePair(a+base+2*j,a+base+2*j+1,f);
    }
}
// Bounded query tiles. Grouped-query heads can share keys and values.
OP(scores) {
    int j=get_global_id(0),t=get_global_id(1),h=get_global_id(2);
    if(j>=p.s0) return;
    int row=t+p.s1,d=p.s2;
    int q=p.s3+(row*p.s6+h)*d,k=p.s4+(j*p.s7+h*p.s7/p.s6)*d;
    float sum=0;
    if(p.s8 && (j>row+p.sa || j>=p.s8)) sum=-INFINITY;
    else {
        for(int i=0;i<d;i+=4) sum+=dot(vload4(0,a+q+i),vload4(0,a+k+i));
        sum*=as_float(p.s9);
        if(p.sb) sum+=a[p.sb+(row*p.s0+j)*p.s6+h];
    }
    a[p.s5+(t*p.s6+h)*p.s0+j]=sum;
}
OP(softmax) {
    int l=get_local_id(0),base=p.s1+get_group_id(0)*p.s0;
    local float buf[128];
    float x=-INFINITY;
    for(int j=l;j<p.s0;j+=128) x=fmax(x,a[base+j]);
    buf[l]=x; REDUCE(fmax);
    float m=buf[0]; barrier(CLK_LOCAL_MEM_FENCE);
    x=0;
    for(int j=l;j<p.s0;j+=128) x+=(a[base+j]=exp(a[base+j]-m));
    buf[l]=x; REDUCE(PLUS);
    for(int j=l;j<p.s0;j+=128) a[base+j]/=buf[0];
}
OP(values) {
    int i=get_global_id(0),t=get_global_id(1),h=get_global_id(2);
    int src=p.s4+h*p.s7/p.s6*p.s2+i,prob=p.s5+(t*p.s6+h)*p.s0;
    float sum=0;
    for(int j=0;j<p.s0;j++) sum=fma(a[prob+j],a[src+j*p.s2*p.s7],sum);
    a[p.s3+((t+p.s1)*p.s6+h)*p.s2+i]=sum;
}
OP(timeVec) {
    int i=get_global_id(0);
    float f=as_float(p.s1)*1000*pow(10000.f,-(float)i/128);
    a[p.s0+i]=cos(f);a[p.s0+128+i]=sin(f);
}
inline uint mixbits(uint x) {
    x^=x>>16; x*=0x7feb352dU; x^=x>>15; x*=0x846ca68bU; return x^(x>>16);
}
OP(noise) {
    INDEX;
    uint s=mixbits(p.s2)+2*i;
    float u=(mixbits(s)+1.f)*0x1p-32f,v=mixbits(s+1)*0x1p-32f;
    a[p.s1+i]=sqrt(-2*log(u))*cos(6.28318531f*v);
}

OP(columns) {
    INDEX;
    int k=p.s3, channels=p.s4, width=p.s5, height=p.s6, scale=p.s7;
    int t=i/(k*k*channels)+p.s8, c=i/(k*k)%channels;
    int x=t%width+i%k-k/2,y=t/width+i/k%k-k/2;
    a[p.s1+i]=(x<0||y<0||x>=width||y>=height)?0:a[p.s2+((y/scale)*(width/scale)+x/scale)*channels+c];
}
OP(unpatch) {
    INDEX;
    int d=p.s3,wid=p.s4,t=i/d,x=t%wid,y=t/wid,c=i%d;
    int patch=(y/2*(wid/2)+x/2)*4*d;
    int pixel=(y%2)*2+x%2;
    a[p.s1+i]=a[p.s2+patch+(p.s5?c*4+pixel:pixel*d+c)];
}
OP(rgb) {
    INDEX;
    global uchar *dst=(global uchar*)(a+p.s1);
    int line=p.s3*3, pos=i+i/line;
    if(i%line==0) dst[pos]=0;
    dst[pos+1]=convert_uchar_sat_rte((a[p.s2+i]+1)*127.5f);
}

OP(relativeBias) {
    INDEX;
    int dist=i/64%p.s3-i/64/p.s3;
    int j=abs(dist);
    int bucket=j<8?j:min(15,8+(int)(log2((float)j/8)*2));
    a[p.s1+i]=a[p.s2+((dist>0?16:0)+bucket)*64+i%64];
}
OP(patchInput) {
    INDEX;
    int j=i%64;
    a[p.s1+i]=a[p.s2+i/64*64+j%4*16+j/4];
}
OP(position) {
    INDEX;
    int x=i/1536%p.s3,y=i/1536/p.s3;
    int r=(384-p.s4)/2+y,c=(384-p.s3)/2+x;
    a[p.s1+i]+=vload_half(0,(global const half*)w+((r*384+c)*1536+i%1536));
}

// Single sequence matvec. One work group per output channel and selected expert.
OP(matvec) {
    int l=get_local_id(0),j=get_group_id(0),e=get_group_id(1);
    int input=p.s0+e*p.s6, dst=p.s1+j+e*p.s3;
    int start=j*p.s2;
    if(p.s5<0) {
        // Host-selected Q2_K slots, three projections per cached expert.
        w+=(size_t)(p[8+e]+p.s7)*(p.s3*p.s2/256*84);
    } else {
        int expert=p.s5?as_int(a[p.s5+e]):e;
        start+=(expert*p.s3+p.s7)*p.s2;
    }
    local float buf[128];
    float sum=0;
    for(int i=l;i<p.s2;i+=128) sum=fma(a[input+i],unpack(w,p.s4,start+i),sum);
    buf[l]=sum; REDUCE(PLUS);
    if(!l) a[dst]=buf[0];
}
// The audio backbone uses RMS normalization with a fixed 128-lane sum.
// Fetch the gain in place to avoid a separate decode per normalization.
OP(speechRms) {
    int r=get_group_id(0),l=get_local_id(0),n=p.s0;
    int x=p.s1+r*n,dst=p.s2+r*n;
    local float buf[128];
    float sum=0;
    for(int i=l;i<n;i+=128) {
        float v=a[x+i];
        sum+=v*v;
    }
    buf[l]=sum; REDUCE(PLUS);
    float scale=rsqrt(buf[0]/n+1e-6f);
    for(int i=l;i<n;i+=128)
        a[dst+i]=a[x+i]*scale*(unpack(w,p.s3,i)+p.s4);
}
#ifdef MLLM_MMA
// One warp per audio projection row. Four partial sums per lane retain
// exactly the reduction tree of the portable 128-thread work group.
OP(speechVector) {
    int l=get_local_id(0),j=get_group_id(0),e=get_group_id(1);
    int input=p.s0+e*p.s6, dst=p.s1+j+e*p.s3;
    int width=p.s2;
    float4 sums=0;
    if(p.s4==10) {
        int slot=p.s5<0?p[8+e]+p.s7:as_int(a[p.s5+e]);
        w+=((size_t)slot*p.s3+j)*(width/256*84);
        for(int i=0;i<width;i+=256,w+=84) {
            float d=HALF(w+80),m=HALF(w+82);
            #pragma unroll
            for(int t=0;t<2;t++) {
                int bits=w[16+t*32+l];
                #pragma unroll
                for(int r=0;r<4;r++) {
                    int s=w[t*8+r*2+l/16], q=(bits>>(2*r))&3;
                    float weight=d*(s&15)*q-m*(s>>4);
                    sums[r]=fma(a[input+i+t*128+r*32+l],weight,sums[r]);
                }
            }
        }
    } else if(p.s4==8) {
        w+=j*(width/32*34);
        for(int i=0;i<width;i+=128,w+=136) {
            #pragma unroll
            for(int r=0;r<4;r++)
                sums[r]=fma(a[input+i+r*32+l],HALF(w+r*34)*(char)w[r*34+2+l],sums[r]);
        }
    } else {
        w+=j*width*2;
        for(int i=0;i<width;i+=128) {
            #pragma unroll
            for(int r=0;r<4;r++)
                sums[r]=fma(a[input+i+r*32+l],HALF(w+(i+r*32+l)*2),sums[r]);
        }
    }
    float sum=(sums.x+sums.z)+(sums.y+sums.w);
    #pragma unroll
    for(int s=16;s;s/=2) sum+=exchange(sum,s);
    if(!l) {
        if(p.s4!=10 && p.s6) {
            float gate=a[dst];
            sum=gate/(1+exp(-gate))*sum;
        }
        a[dst]=sum;
    }
}
#endif
OP(topEight) {
    int l=get_local_id(0);
    local float buf[128];
    local int idx[128];
    float sum=0,peak=0;
    for(int i=0;i<8;i++){
        int id=a[p.s0+l]>a[p.s0+l+128]?l:l+128;
        idx[l]=id; buf[l]=a[p.s0+id]; barrier(CLK_LOCAL_MEM_FENCE);
        for(int s=64;s;s/=2) {
            if(l<s && buf[l+s]>buf[l]) {buf[l]=buf[l+s];idx[l]=idx[l+s];}
            barrier(CLK_LOCAL_MEM_FENCE);
        }
        if(!l) {
            if(!i) peak=buf[0];
            a[p.s1+i]=as_float(idx[0]);
            sum+=(a[p.s1+8+i]=exp(buf[0]-peak));
            a[p.s0+idx[0]]=-INFINITY;
        }
        barrier(CLK_LOCAL_MEM_FENCE|CLK_GLOBAL_MEM_FENCE);
    }
    if(!l) for(int i=0;i<8;i++) a[p.s1+8+i]/=sum;
}
OP(mixture) {
    INDEX;
    float sum=a[p.s3+i]/(1+exp(-a[p.s4]));
    for(int j=0;j<8;j++) sum+=a[p.s2+j*2048+i]*a[p.s5+8+j];
    a[p.s1+i]+=sum;
}
OP(causalFour) {
    INDEX;
    int history=p.s2+i*3;
    float v=a[p.s1+i], sum=v*unpack(w,1,i*4+3);
    for(int j=0;j<3;j++) sum+=a[history+j]*unpack(w,1,i*4+j);
    a[history]=a[history+1]; a[history+1]=a[history+2]; a[history+2]=v;
    a[p.s1+i]=sum/(1+exp(-sum));
}
OP(delta) {
    int h=get_group_id(0),l=get_local_id(0),start=p.s0+h/2*128;
    int base=p.s1+h*16384+l;
    local float buf[128],query[128],key[128];
    float q=a[start+l],k=a[start+2048+l];
    buf[l]=q*q; REDUCE(PLUS);
    query[l]=q*rsqrt(128*(buf[0]+1e-6f)); barrier(CLK_LOCAL_MEM_FENCE);
    buf[l]=k*k; REDUCE(PLUS);
    key[l]=k*rsqrt(buf[0]+1e-6f); barrier(CLK_LOCAL_MEM_FENCE);
    float t=a[p.s2+h]+a[p.s4+h];
    float decay=exp(-exp(a[p.s5+h])*(fmax(t,0.f)+log1p(exp(-fabs(t)))));
    float value=a[p.s0+4096+h*128+l],pred=0;
    for(int j=0;j<128;j++) pred+=a[base+128*j]*key[j];
    float change=(value-decay*pred)/(1+exp(-a[p.s3+h])),result=0;
    for(int j=0;j<128;j++) {
        float s=a[base+128*j]*decay+key[j]*change;
        a[base+128*j]=s;
        result+=query[j]*s;
    }
    a[p.s6+h*128+l]=result;
}
OP(partialRope) {
    INDEX;
    int j=i%32,base=p.s1+i/32*p.s4;
    int l=p.s3==0?j:2*j,r=p.s3==0?j+32:2*j+1;
    float angle=(p.s2+i/32/p.s5)*pow(as_float(p.s6),-(float)j/32);
    float x=a[base+l],y=a[base+r];
    a[base+l]=x*cos(angle)-y*sin(angle);
    a[base+r]=x*sin(angle)+y*cos(angle);
}
OP(sampleToken) {
    // Sample the smallest prefix containing the requested probability mass.
    int l=get_local_id(0);
    local float buf[128],mass[32];
    local int ids[128],candidates[32];
    float peak=0,total=0;
    for(int j=0;j<p.s2;j++) {
        float x=-INFINITY;
        int pos=0;
        for(int i=l;i<p.s0;i+=128) if(a[p.s1+i]>x) {x=a[p.s1+i];pos=i;}
        buf[l]=x;ids[l]=pos;
        barrier(CLK_LOCAL_MEM_FENCE);
        for(int s=64;s;s/=2) {
            if(l<s && buf[l+s]>buf[l]) {buf[l]=buf[l+s];ids[l]=ids[l+s];}
            barrier(CLK_LOCAL_MEM_FENCE);
        }
        if(l==0) {
            if(!j) peak=buf[0];
            candidates[j]=ids[0];
            total+=exp((buf[0]-peak)/as_float(p.s4));
            mass[j]=total;
            a[p.s1+ids[0]]=-INFINITY;
        }
        barrier(CLK_LOCAL_MEM_FENCE|CLK_GLOBAL_MEM_FENCE);
    }
    if(!l) {
        int last=0,id=0;
        while(last+1<p.s2 && mass[last]<total*as_float(p.s6)) last++;
        float u=mixbits((uint)p.s3)*0x1p-32f*mass[last];
        while(id<last && u>=mass[id]) id++;
        a[p.s5]=as_float(candidates[id]);
    }
}

OP(timeColumns) {
    INDEX;
    int k=p.s3, channels=p.s4, r=i/(k*channels)+p.s6;
    int pos=r-(k-1-i%k)*p.s5;
    a[p.s1+i]=pos<0?0:a[p.s2+pos*channels+i/k%channels];
}
// Reorder transposed convolution into stride phases and input history taps.
OP(transposeWeights) {
    INDEX;
    int taps=p.s3,cin=p.s4,cout=p.s5,stride=p.s6;
    int c=i/taps%cin,channel=i/taps/cin%cout,phase=i/taps/cin/cout;
    int t=phase+(taps-1-i%taps)*stride;
    a[p.s1+i]=unpack(w,1,(c*cout+channel)*taps*stride+t);
}
OP(depthwise) {
    INDEX;
    int c=i%1024;
    float sum=a[p.s3+c];
    for(int j=0;j<7 && j<=i/1024;j++) sum+=a[p.s2+i-j*1024]*unpack(w,1,c*7+6-j);
    a[p.s1+i]=sum;
}
OP(snake) {
    INDEX;
    float x=a[p.s2+i],alpha=a[p.s3+i%p.s4],s=sin(alpha*x);
    a[p.s1+i]=x+s*s/(alpha+1e-9f);
}
OP(pcm) {
    INDEX;
    global short *dst=(global short*)(a+p.s1);
    dst[i]=convert_short_sat_rte(32767.f*tanh(a[p.s2+i]));
}
// Nemotron caches and activations use float word offsets. Weights retain the
// ONNX byte layout and affine scales, so the dense dot products accumulate
// integers before applying the scales.
__kernel void nem_quant(__global uchar *w, __global float *a, int16 p) {
    __local float lo[128], hi[128], scale, zero;
    uint lane = get_local_id(0);
    float l = 0.0f, h = 0.0f;
    for (int i = lane; i < p.s2; i += 128) {
        float x = a[p.s0 + i];
        l = fmin(l, x); h = fmax(h, x);
    }
    lo[lane] = l; hi[lane] = h;
    barrier(CLK_LOCAL_MEM_FENCE);
    for (int step = 64; step > 0; step >>= 1) {
        if (lane < step) {
            lo[lane] = fmin(lo[lane], lo[lane + step]);
            hi[lane] = fmax(hi[lane], hi[lane + step]);
        }
        barrier(CLK_LOCAL_MEM_FENCE);
    }
    if (lane == 0) {
        scale = (hi[0] - lo[0]) / 255.0f;
        if (scale == 0.0f) scale = 1.0f;
        zero = clamp(rint(-lo[0] / scale), 0.0f, 255.0f);
        a[p.s1 + p.s2] = scale;
    }
    barrier(CLK_LOCAL_MEM_FENCE);
    for (int i = lane; i < p.s2; i += 128) {
        float q = rint(a[p.s0 + i] / scale) + zero;
        ((__global int *)a)[p.s1 + i] = (int)clamp(q, 0.0f, 255.0f) - (int)zero;
    }
}

__kernel void nem_linear(__global uchar *w, __global float *a, int16 p) {
    int out = get_global_id(0), row = get_global_id(1);
    if (out >= p.s4 || row >= p.s5) return;
    int sum = 0;
    __global int *x = (__global int *)a + p.s0 + row * p.s3;
    // Both exported MatMul and pointwise Conv are used as affine projections.
    // Pointwise convolutions have output-major weights.
    if (p.s9 == 1) {
        __global uchar *b = w + p.s2 + out * p.s3;
        for (int k = 0; k < p.s3; ++k)
            sum += x[k] * ((int)b[k] - p.s7);
    } else {
        __global uchar *b = w + p.s2 + out;
        if (p.s9 == 2) {
            for (int k = 0; k < p.s3; ++k)
                sum += x[k] * ((int)as_char(b[k * p.s4]) - p.s7);
        } else {
            for (int k = 0; k < p.s3; ++k)
                sum += x[k] * ((int)b[k * p.s4] - p.s7);
        }
    }
    float y = (float)sum * (a[p.s0 + p.s3 * p.s5] * as_float(p.s6));
    if (p.s8 >= 0) y += ((__global float *)(w + p.s8))[out];
    a[p.s1 + row * p.s4 + out] = y;
}

__kernel void nem_norm(__global uchar *w, __global float *a, int16 p) {
    __local float sums[128], squares[128], mean, gain;
    int lane = get_local_id(0), row = get_group_id(0);
    int i = row * p.s2;
    float sum = 0.0f;
    for (int j = lane; j < p.s2; j += 128) sum += a[p.s0 + i + j];
    sums[lane] = sum;
    barrier(CLK_LOCAL_MEM_FENCE);
    for (int step = 64; step > 0; step >>= 1) {
        if (lane < step) sums[lane] += sums[lane + step];
        barrier(CLK_LOCAL_MEM_FENCE);
    }
    if (lane == 0) mean = sums[0] / p.s2;
    barrier(CLK_LOCAL_MEM_FENCE);
    float sq = 0.0f;
    for (int j = lane; j < p.s2; j += 128) {
        float v = a[p.s0 + i + j] - mean;
        sq += v * v;
    }
    squares[lane] = sq;
    barrier(CLK_LOCAL_MEM_FENCE);
    for (int step = 64; step > 0; step >>= 1) {
        if (lane < step) squares[lane] += squares[lane + step];
        barrier(CLK_LOCAL_MEM_FENCE);
    }
    if (lane == 0) gain = rsqrt(squares[0] / p.s2 + 1.0e-5f);
    barrier(CLK_LOCAL_MEM_FENCE);
    for (int j = lane; j < p.s2; j += 128)
        a[p.s1 + i + j] = ((a[p.s0 + i + j] - mean) * gain)
            * ((__global float *)(w + p.s3))[j] + ((__global float *)(w + p.s4))[j];
}

__kernel void nem_point(__global uchar *w, __global float *a, int16 p) {
    int at = get_global_id(0);
    if (at >= p.s2) return;
    float x = a[p.s0 + at];
    if (p.s3 == 0) x = fmax(0.0f, x);
    if (p.s3 == 1) x = x / (1.0f + exp(-x));
    if (p.s3 == 2) x += as_float(p.s4) * a[p.s1 + at];
    if (p.s3 == 3) x = a[p.s1 + at];
    a[p.s0 + at] = x;
}

// Convolution subsampling uses an implicit 2/1 pad over time and frequency.
// The activation layout is time, frequency, channel.
__kernel void nem_subsample(__global uchar *w, __global float *a, int16 p) {
    int at = get_global_id(0);
    int time = p.s5 / 2 + 1, frequency = p.s6 / 2 + 1;
    if (at >= time * frequency * 256) return;
    int c = at % 256, t = at / (frequency * 256), f = (at / 256) % frequency;
    int input_channels = p.s7;
    __global int *x = (__global int *)a + p.s0;
    int sum = 0;
    for (int y = 0; y < 3; ++y) {
        int j = t * 2 + y - 2;
        if (j < 0 || j >= p.s5) continue;
        for (int z = 0; z < 3; ++z) {
            int k = f * 2 + z - 2;
            if (k < 0 || k >= p.s6) continue;
            sum += x[(j * p.s6 + k) * input_channels + (input_channels == 1 ? 0 : c)]
                 * ((int)w[p.s2 + c * 9 + y * 3 + z] - p.s4);
        }
    }
    float y = (float)sum * (a[p.s0 + p.s5 * p.s6 * input_channels] * as_float(p.s3));
    a[p.s1 + at] = y + ((__global float *)(w + p.s8))[c];
}

__kernel void nem_reorder(__global uchar *w, __global float *a, int16 p) {
    int at = get_global_id(0);
    if (at >= p.s2 * p.s3 * p.s4) return;
    int f = at % p.s3, c = (at / p.s3) % p.s4, t = at / (p.s3 * p.s4);
    a[p.s1 + at] = a[p.s0 + (t * p.s3 + f) * p.s4 + c];
}

__kernel void nem_attend(__global uchar *w, __global float *a, int16 p) {
    __local float weights[64], reduction[64];
    int lane = get_local_id(0), q = get_group_id(0) % 2, h = get_group_id(0) / 2;
    int start = 56 - p.s7;
    float score = -INFINITY;
    if (lane >= start && lane < 58) {
        __global float *u = (__global float *)(w + p.s5) + h * 128;
        __global float *v = (__global float *)(w + p.s6) + h * 128;
        __global float *query = a + p.s0 + q * 1024 + h * 128;
        __global float *key = a + p.s1 + lane * 1024 + h * 128;
        __global float *rel = a + p.s3 + (lane + 1 - q) * 1024 + h * 128;
        float dot = 0.0f;
        for (int i = 0; i < 128; ++i)
            dot += (query[i] + u[i]) * key[i] + (query[i] + v[i]) * rel[i];
        score = dot * 0.08838834765f;
    }
    reduction[lane] = score;
    barrier(CLK_LOCAL_MEM_FENCE);
    for (int step = 32; step > 0; step >>= 1) {
        if (lane < step) reduction[lane] = fmax(reduction[lane], reduction[lane + step]);
        barrier(CLK_LOCAL_MEM_FENCE);
    }
    weights[lane] = exp(score - reduction[0]);
    barrier(CLK_LOCAL_MEM_FENCE);
    reduction[lane] = weights[lane];
    barrier(CLK_LOCAL_MEM_FENCE);
    for (int step = 32; step > 0; step >>= 1) {
        if (lane < step) reduction[lane] += reduction[lane + step];
        barrier(CLK_LOCAL_MEM_FENCE);
    }
    for (int i = lane; i < 128; i += 64) {
        float sum = 0.0f;
        for (int j = start; j < 58; ++j)
            sum += weights[j] * a[p.s2 + j * 1024 + h * 128 + i];
        a[p.s4 + q * 1024 + h * 128 + i] = sum / reduction[0];
    }
}

__kernel void nem_glu(__global uchar *w, __global float *a, int16 p) {
    int at = get_global_id(0);
    if (at >= 2048) return;
    int i = p.s0 + (at / 1024) * 2048 + at % 1024;
    a[p.s1 + at] = a[i] / (1.0f + exp(-a[i + 1024]));
}

__kernel void nem_depth(__global uchar *w, __global float *a, int16 p) {
    int at = get_global_id(0);
    if (at >= 2048) return;
    int c = at % 1024, frame = at / 1024;
    int sum = 0;
    for (int j = 0; j < 9; ++j)
        sum += ((__global int *)a)[p.s0 + (frame + j) * 1024 + c]
             * ((int)w[p.s2 + c * 9 + j] - p.s4);
    a[p.s1 + at] = (float)sum * (a[p.s0 + 10240] * as_float(p.s3));
}

__kernel void nem_prompt(__global uchar *w, __global float *a, int16 p) {
    int at = get_global_id(0);
    if (at >= 2 * 1152) return;
    int c = at % 1152;
    a[p.s1 + at] = c < 1024 ? a[p.s0 + (at / 1152) * 1024 + c] : (float)(c - 1024 == p.s2);
}

__kernel void nem_embedding(__global uchar *w, __global float *a, int16 p) {
    int i = get_global_id(0);
    if (i < 640) a[p.s0 + i] = ((int)w[p.s1 + p.s2 * 640 + i] - p.s3) * as_float(p.s4);
}

__kernel void nem_lstm(__global uchar *w, __global float *a, int16 p) {
    int i = get_global_id(0);
    if (i >= 640) return;
    __global float *b = (__global float *)(w + p.s4);
    float z[4];
    for (int g = 0; g < 4; ++g) {
        int j = i + g * 640;
        z[g] = a[p.s0 + j] + a[p.s1 + j] + b[j] + b[j + 2560];
    }
    float cell = a[p.s3 + i] / (1.0f + exp(-z[2])) + tanh(z[3]) / (1.0f + exp(-z[0]));
    a[p.s3 + i] = cell;
    a[p.s2 + i] = tanh(cell) / (1.0f + exp(-z[1]));
}

__kernel void nem_argmax(__global uchar *w, __global float *a, int16 p) {
    __local float scores[128];
    __local int indices[128];
    int lane = get_local_id(0);
    float maxval = -INFINITY;
    int index = 0;
    for (int j = lane; j < p.s2; j += 128) {
        float value = a[p.s0 + j];
        if (value > maxval) { maxval = value; index = j; }
    }
    scores[lane] = maxval; indices[lane] = index;
    barrier(CLK_LOCAL_MEM_FENCE);
    for (int step = 64; step > 0; step >>= 1) {
        if (lane < step && (scores[lane + step] > scores[lane]
            || (scores[lane + step] == scores[lane] && indices[lane + step] < indices[lane]))) {
            scores[lane] = scores[lane + step];
            indices[lane] = indices[lane + step];
        }
        barrier(CLK_LOCAL_MEM_FENCE);
    }
    if (lane == 0) ((__global int *)a)[p.s1] = indices[0];
}
