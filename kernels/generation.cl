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
OP(rope) {
    INDEX;
    int row=i/p.s2,j=i%p.s2,base=p.s1+2*row*p.s2;
    int token=row/p.s3, first=2*j,second=first+1;
    float f;
    if(p.s4==0) {
        int pos=token>=p.s5?1:token;
        first=j;second=j+p.s2;
        f=pos*pow(5000000.f,-(float)j/p.s2);
    } else {
        int axis=j/16,t=token-p.s5;
        float pos=t<0?(axis==3?token:0):(axis==1?t/p.s4*0.5f:axis==2?t%p.s4*0.5f:0);
        f=pos*pow(10000.f,-(float)(j%16)/16);
    }
    float x=a[base+first], y=a[base+second];
    a[base+first]=x*cos(f)-y*sin(f);
    a[base+second]=y*cos(f)+x*sin(f);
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
    int expert=p.s5?as_int(a[p.s5+e]):e;
    int start=(j+expert*p.s3+p.s7)*p.s2;
    local float buf[128];
    float sum=0;
    for(int i=l;i<p.s2;i+=128) sum=fma(a[input+i],unpack(w,p.s4,start+i),sum);
    buf[l]=sum; REDUCE(PLUS);
    if(!l) a[dst]=buf[0];
}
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
