#!/usr/bin/env python3
"""Run the literal matte kernel math on CPU with a bilinear texture shim.

This checks mask coordinates, nested alpha, invert/dilation ordering, and
scope products; it does not run Metal or emulate GPU pass scheduling.
"""
from pathlib import Path
import os
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
shader = (root / "Animuse/Render/Shaders.metal").read_text()
kernels = shader[shader.index("static inline float stencilAlpha("):shader.index("// Blend modes read the destination")]
kernels = (kernels.replace("constant ", "const ").replace("thread ", "")
           .replace(".xy", ".xy()").replace(".zw", ".zw()"))


CPP = r"""
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <iostream>
#include <vector>
using std::max;
struct eq2 { bool x,y; };
struct eq4 { bool x,y,z,w; };
bool all(eq2 x) { return x.x && x.y; }
bool any(eq4 x) { return x.x || x.y || x.z || x.w; }
struct float2 {
    float x,y;
    float2(float u=0):x(u),y(u){}
    float2(float u,float v):x(u),y(v){}
};
float2 operator+(float2 a,float2 b){return {a.x+b.x,a.y+b.y};}
float2 operator-(float2 a,float2 b){return {a.x-b.x,a.y-b.y};}
float2 operator/(float2 a,float2 b){return {a.x/b.x,a.y/b.y};}
float2 operator/(float2 a,float b){return a/float2(b);}
float2 operator*(float a,float2 b){return {a*b.x,a*b.y};}
float2 operator*(float2 a,float2 b){return {a.x*b.x,a.y*b.y};}
float2 min(float2 a,float2 b){return {std::min(a.x,b.x),std::min(a.y,b.y)};}
float2 saturate(float2 a){return {std::clamp(a.x,0.f,1.f),std::clamp(a.y,0.f,1.f)};}
eq2 operator>=(float2 a,float b){return {a.x>=b,a.y>=b};}
eq2 operator<=(float2 a,float b){return {a.x<=b,a.y<=b};}
struct float4 {
    float x,y,z,w;
    float4(float a=0):x(a),y(a),z(a),w(a){}
    float4(float a,float b,float c,float d):x(a),y(b),z(c),w(d){}
    float4(float2 a,float b,float c):x(a.x),y(a.y),z(b),w(c){}
    float2 xy() const {return {x,y};}
    float2 zw() const {return {z,w};}
};
eq4 operator!=(float4 a,float4 b){return {a.x!=b.x,a.y!=b.y,a.z!=b.z,a.w!=b.w};}
struct Matrix {
    // The screen matte supplies identity. Also probe a nonidentity local
    // translation in the ordinary per-sprite path.
    float x=0,y=0,kx=0,ky=0;
    float4 operator*(float4 v) const {return {v.x+x*v.w,v.y+y*v.w,v.z,v.w+kx*v.x+ky*v.y};}
};
struct StencilUniforms { Matrix matrix; float4 rect,settings,pixelAxes,screenSample; };
struct sampler {};
constexpr int W=160,H=96;
template<typename T> struct texture2d {
    std::vector<T>* texels;
    int get_width() const { return W; }
    int get_height() const { return H; }
    struct Sample { T a; };
    Sample sample(sampler,float2 uv) const {
        float x=uv.x*W-.5f,y=uv.y*H-.5f;
        int u=std::floor(x),v=std::floor(y);
        auto at=[&](int i,int j){return (*texels)[W*std::clamp(j,0,H-1)+std::clamp(i,0,W-1)];};
        auto lerp=[](float a,float b,float t){return a*(1-t)+b*t;};
        return {lerp(lerp(at(u,v),at(u+1,v),x-u),lerp(at(u,v+1),at(u+1,v+1),x-u),y-v)};
    }
};
""" + kernels + r"""
double box(int x,int y,int l,int t,int r,int b){return x>=l && x<r && y>=t && y<b ? 1 : 0;}
template<typename F> void raster(std::vector<float>& p,F fn) {
    for(int y=0;y<H;++y) for(int x=0;x<W;++x) p[y*W+x]=fn(x,y);
}
float apply(std::vector<float>& a,int x,int y,bool screen,float weight=1,bool invert=false,bool expand=false) {
    auto pixel=float2(x+.5f,y+.5f);
    auto world=pixel+float2(23,-9);
    StencilUniforms m{{},{0,0,W,H},{0,invert?1.f:0.f,weight,1},{},{}};
    // A resolved group ignores a normal layer's world/camera transform.
    if(screen) m.screenSample.x=1;
    else m.matrix={-23,9};
    if(expand) m.pixelAxes={1,0,0,1};
    float previous=1;
    return applyStencil(0,previous,world,pixel,m,{&a},{})*previous;
}
int main() {
    std::vector<float> rawA(W*H),rawB(W*H),a(W*H),b(W*H);
    raster(rawA,[](int x,int y){return box(x,y,16,8,140,72);});
    raster(rawB,[](int x,int y){return box(x,y,10,24,147,88);});
    size_t checked=0;
    double peak=0,first=0;
    for(int f:{0,6,12,0}){
        int slide=f*4/3;
        raster(a,[&](int x,int y){
            float left=.6*box(x,y,20+slide,16,78+slide,66);
            float right=.4*box(x,y,48,32,104,82);
            float shade=box(x,y,127,30,135,50); // known only-effect screen region
            float draw=right+left*(1-right);
            draw=shade+draw*(1-shade);
            return draw*.5*apply(rawA,x,y,false,.8);
        });
        raster(b,[&](int x,int y){
            return apply(a,x,y,true)*.9*.8*apply(rawB,x,y,false,.75);
        });
        auto oracle=[&](int x,int y){
            double l=.6*box(x,y,20+slide,16,78+slide,66);
            double r=.4*box(x,y,48,32,104,82);
            double s=box(x,y,127,30,135,50);
            return (1-(1-l)*(1-r)*(1-s))*.5*.8*box(x,y,16,8,140,72)*.9*.8*.75*box(x,y,10,24,147,88);
        };
        double digest=0;
        for(bool invert:{false,true}) for(bool grow:{false,true}) {
            for(int y=0;y<H;++y) for(int x=0;x<W;++x) {
                double expected=oracle(x,y);
                if(grow) for(int j=-1;j<=1;++j) for(int i=-1;i<=1;++i) {
                    expected=max(expected,oracle(x+i,y+j));
                }
                expected=.75*.9*(invert?1-expected:expected);
                double result=.75*apply(b,x,y,true,.9,invert,grow);
                double error=std::abs(expected-result);
                peak=max(peak,error); ++checked;
                digest+=result;
            }
        }
        if(f==0){ if(first!=0 && first!=digest) return 2; first=digest; }
    }
    // Product of two independently seeded expressions. The second
    // expression contains a union; flattening it into the first is wrong.
    StencilUniforms firstMatte{{},{0,0,W,H},{0,0,.4,1},{},{1,0,0,0}};
    StencilUniforms second=firstMatte;
    second.settings={3,0,.5,1};
    StencilUniforms third=firstMatte;
    third.settings={0,0,.3,1};
    const auto p=float2(52.5,40.5);
    float prior=1;
    float coverage=applyStencil(0,prior,p,p,firstMatte,{&rawA},{});
    coverage=applyStencil(coverage,prior,p,p,second,{&rawA},{});
    coverage=applyStencil(coverage,prior,p,p,third,{&rawB},{});
    if(std::abs(coverage*prior-.4*(.5+.5*.3))>1e-7) return 3;
    ++checked;
    if(peak>0.000015 || b[38*W+131]<.15f || b[14*W+52]>.0001f) return 1;
    // Atlas in its real fixed-size blur viewport, then center-cropped
    // recipient. Compare to direct lookup, including non-symmetric row data.
    raster(a,[](int x,int y){return ((x*43+y*67)%127)/126.f;});
    for(int margin:{0,8,24,40}){
        StencilUniforms over{{},{-float(margin),-float(margin),W,H},{0,0,1,1},{},{1,0,0,0}};
        for(int y=0;y<H-2*margin;++y) for(int x=0;x<W-2*margin;++x){
            auto p=float2(x+.5f,y+.5f);
            float preserved=1;
            auto sample=applyStencil(0,preserved,p+float2(141,-98),p,over,{&a},{});
            auto exact=a[(y+margin)*W+x+margin];
            auto error=std::abs(sample-exact);
            if(error>0.000015f) return 4;
            peak=max(peak,double(error)); ++checked;
        }
    }
    // Raw ink stencil mixed with a composited receiver. Inverse-project
    // EACH rotated canvas offset before bilinear sampling. The texture is
    // affine in UV so the independent oracle never needs a texture lookup.
    raster(a,[](int x,int y){return (.5*(x+.5)/W + .5*(y+.5)/H);});
    for(int sign:{-1,1}) for(int y=15;y<75;++y) for(int x=12;x<128;++x){
        auto pos=float2(x+.5f,y+.5f);
        StencilUniforms ink{{3,-2,sign*.0008f,.001f},{0,0,W,H},
                            {1,1,.7f,.85f},{.8f,.6f,-.6f,.8f},{}};
        float prev=1;
        auto actual=applyStencil(.65f,prev,pos+float2(11,-15),pos,ink,{&a},{});
        double high=0;
        for(int dx=-1;dx<=1;++dx) for(int dy=-1;dy<=1;++dy){
            double u=x+.5+.8*dx-.6*dy,v=y+.5+.6*dx+.8*dy;
            double d=1+sign*.0008*u+.001*v;
            high=max(high,.85*((u+3)/W+(v-2)/H)/2/d);
        }
        double error=std::abs(actual-.65*(1-.7*(1-high)));
        if (error>.000002) return 5;
        peak=max(peak,error); ++checked;
    }
    // Signed plate branch: rotate the canvas sampling axes, including
    // corners that are less than half a pixel outside the stored image.
    raster(a,[](int x,int y){return ((x*43+y*67+19)%127)/126.f;});
    StencilUniforms plate{{},{0,0,W,H},{1,1,.7f,.85f},{.8f,.6f,-.6f,.8f},{0,1,0,0}};
    for(int edgeX:{0,W}) for(int edgeY:{0,H}) {
        for(int i=-10;i<=10;++i) for(int j=-10;j<=10;++j) {
            float2 point(edgeX+i*.25f,edgeY+j*.25f);
            float prev=1;
            auto actual=applyStencil(.65f,prev,point,point,plate,{&a},{});
            double high=0;
            for(int dx=-1;dx<=1;++dx) for(int dy=-1;dy<=1;++dy){
                double x=point.x+.8*dx-.6*dy-.5, y=point.y+.6*dx+.8*dy-.5;
                int u=std::floor(x),v=std::floor(y);
                double alpha=0;
                for(int k=u;k<=u+1;++k) for(int l=v;l<=v+1;++l){
                    if(k>=0 && l>=0 && k<W && l<H)
                        alpha+=a[W*l+k]*(1-std::abs(x-k))*(1-std::abs(y-l));
                }
                high=max(high,.85*alpha);
            }
            double error=std::abs(actual-.65*(1-.7*(1-high)));
            if(error>.000015) return 6;
            peak=max(peak,error); ++checked;
        }
    }
    std::cout << "PASS " << checked << " CPU shade-kernel alpha samples; peak " << peak
              << "; two nested sources, orientation, padded viewport crop, inverted dilation, raw oblique homography, finite plate corners, random seek. Metal runtime not exercised.\n";
}
"""

with tempfile.TemporaryDirectory(prefix="animuse-matte-kernel-") as tmp:
    cpp = Path(tmp) / "kernel.cpp"
    output = Path(tmp) / "check"
    cpp.write_text(CPP)
    subprocess.run([os.environ.get("CXX", "c++"), "-O2", "-std=c++17", str(cpp), "-o", str(output)], check=True)
    subprocess.run([str(output)], check=True)
