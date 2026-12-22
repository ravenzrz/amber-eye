"""Generate SM5 shader source from the Metal shader. Keep the eye math shared."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
metal = (root/'macos/eye.metal').read_text()
src = metal[metal.index('constant float PI='):]
src = re.sub(r'^constexpr sampler.*$', '', src, flags=re.M)
src = src.replace('constant ', 'static const ')
src = src.replace('texture2d<float>', 'Texture2D<float4>')
src = src.replace('float2(96.)', 'float2(96.,96.)').replace('float2(.06)', 'float2(.06,.06)').replace('float2(1.)','float2(1.,1.)')
src = re.sub(r'\.sample\(sam,(\w+),level\(([.\d]+)\)\)', r'.SampleLevel(sam,\1,\2)', src)
for before, after in {
    'fract':'frac', 'mix':'lerp', 'dfdx':'ddx', 'dfdy':'ddy',
    'noise':'grain', 'size':'texSize', 'sampler':'sampleState',
    'shift':'drift', 'point':'pt', 'sample':'texel',
}.items():
    src = re.sub(r'\b'+before+r'\b', after, src)
entries = {
    'struct EV{': 'struct EV{float4 p:SV_Position;float2 uv:TEXCOORD0;float3 wp:TEXCOORD1;float4 bend:TEXCOORD2;nointerpolation float part:TEXCOORD3;};',
    'vertex EV surface(': 'EV surface(uint id:SV_VertexID,uint j:SV_InstanceID){',
    'fragment float4 tissue(': 'float4 tissue(EV i):SV_Target{',
    'struct V{': 'struct V{float4 p:SV_Position;float2 uv:TEXCOORD0;};',
    'vertex V screen(': 'V screen(uint id:SV_VertexID){',
    'fragment float4 finish(': 'float4 finish(V i):SV_Target{',
}
for start, replacement in entries.items():
    src, n = re.subn('^'+re.escape(start)+'.*$',replacement,src,flags=re.M)
    assert n == 1, start
# A global struct holds the same two 16-byte registers on each platform.
header = """struct Frame { float t,w,h,track,dx,dy,aux0,aux1; };
cbuffer Uniforms : register(b0) { Frame s; }
SamplerState sam : register(s0);
Texture2D<float4> eye : register(t0);
Texture2D<float4> shut : register(t1);
Texture2D<float4> sky : register(t2);
Texture2D<float4> clearEye : register(t3);
Texture2D<float4> composite : register(t4);
"""
a,b=src.split('float4 finish(')
src=a.replace('float3 s=src.SampleLevel','float3 soft=src.SampleLevel').replace('contrast*(c-s)','contrast*(c-soft)')+'float4 finish('+b.replace('src.SampleLevel','composite.SampleLevel')
out=root/'build/eye.hlsl'
out.parent.mkdir(exist_ok=True)
out.write_text(header+src)
