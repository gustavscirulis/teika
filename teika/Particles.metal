#include <metal_stdlib>
using namespace metal;

struct GPUParticle {
    float2 position;
    float size;
    float brightness;
};

struct Uniforms {
    float4 params;
    float4 color;
};

struct VertexOut {
    float4 position [[position]];
    float pointSize [[point_size]];
    float brightness;
};

vertex VertexOut particle_vertex(uint vid [[vertex_id]],
                                 const device GPUParticle *particles [[buffer(0)]],
                                 constant Uniforms &u [[buffer(1)]]) {
    float level = u.params.x;
    float expand = u.params.y;
    float aspect = u.params.z;

    GPUParticle p = particles[vid];
    VertexOut out;
    float2 pos = p.position;
    if (aspect < 1.0) {
        pos.y *= aspect;
    } else {
        pos.x /= max(aspect, 0.0001);
    }
    out.position = float4(pos, 0.0, 1.0);
    out.pointSize = clamp(p.size * (1.0 + level * expand), 1.0, 64.0);
    out.brightness = p.brightness;
    return out;
}

fragment float4 particle_fragment(VertexOut in [[stage_in]],
                                  float2 pc [[point_coord]],
                                  constant Uniforms &u [[buffer(0)]]) {
    float2 uv = pc * 2.0 - 1.0;
    float r2 = dot(uv, uv);
    if (r2 > 1.0) {
        discard_fragment();
    }
    float falloff = exp(-r2 * u.params.w);
    float a = falloff * in.brightness;
    return float4(u.color.rgb * a, a);
}

struct GlowUniforms {
    float4 params;
    float4 params2;
    float4 color;
};

struct GlowVertexOut {
    float4 position [[position]];
    float2 design;
};

vertex GlowVertexOut glow_vertex(uint vid [[vertex_id]],
                                 constant GlowUniforms &u [[buffer(2)]]) {
    float2 ndc = float2(float(vid & 1u), float((vid >> 1) & 1u)) * 2.0 - 1.0;
    float aspect = max(u.params2.z, 0.0001);
    float2 design = aspect < 1.0 ? float2(ndc.x, ndc.y / aspect)
                                 : float2(ndc.x * aspect, ndc.y);
    GlowVertexOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.design = design;
    return out;
}

inline float glow_dither(float2 p) {
    uint2 q = uint2(p);
    uint h = (q.x * 73856093u) ^ (q.y * 19349663u);
    h ^= h >> 13;
    h *= 0x5BD1E995u;
    h ^= h >> 15;
    return float(h & 0xFFFFu) / 65535.0 - 0.5;
}

fragment float4 glow_fragment(GlowVertexOut in [[stage_in]],
                              constant GlowUniforms &u [[buffer(2)]]) {
    float radius = max(u.params.y, 0.001);
    float2 d = in.design - u.params2.xy;
    float rn2 = dot(d, d) / (radius * radius);
    float core = exp(-rn2 * u.params.z);
    float halo = exp(-rn2 * u.params.z * 0.16);
    float a = u.params.x * mix(core, halo, u.params.w);
    a = max(a + glow_dither(in.position.xy) * u.params2.w, 0.0);
    return float4(u.color.rgb * a, a);
}

// Each grain keeps its own surface coordinates as the field moves.
struct FieldUniforms {
    float4 motion;   // clock, recording transition, voice level, syllable accent
    float4 shape;    // radius, folds, dispersion, particle size
    float4 view;     // aspect, short edge in pixels, tilt x/y
    float4 light;    // exposure, twinkle, expansion, glow
    float4 gesture;  // touch count, radius, strength, drift
};

inline float seed01(uint x) {
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    x ^= x >> 16;
    return float(x >> 8) * (1.0 / 16777216.0);
}

inline float2 rotate2(float2 p, float a) {
    float c = cos(a), s = sin(a);
    return float2(c*p.x - s*p.y, s*p.x + c*p.y);
}

vertex VertexOut field_vertex(uint i [[vertex_id]],
                              constant FieldUniforms &u [[buffer(0)]],
                              constant float4 *touches [[buffer(1)]]) {
    const float tau = 6.2831853;
    float t = u.motion.x, live = u.motion.y, voice = u.motion.z;
    float wave = u.shape.y;
    float a = seed01(i*7+1)*tau;
    float v = seed01(i*7+2);
    float h = seed01(i*7+3);
    float k = seed01(i*7+4);
    float dust = pow(seed01(i*7+5), 9.0);
    float sparkle = seed01(i*7+6);
    float3 pos;
    float light;
    float2 wander = float2(cos(t*0.41 + k*tau), sin(t*0.53 + h*tau));
    // Pleated veil rolled into a torus, with counter-rotating folds.
    float b = tau*v;
    float lane = mix(b, round(b*6.0)/6.0, 0.965);
    a += t*(0.23 + 0.045*cos(lane));
    float bend = sin(2*a - t*0.37) + 0.45*sin(3*a + t*0.69);
    float twist = lane + 1.55*bend + t*0.4;
    float pleat = sin(5*a + 3*lane - t*1.15);
    float width = 0.28 + 0.055*sin(3*a+t*0.4) + wave*0.33;
    float r = 0.715 + width*cos(twist) + 0.065*bend + 0.05*pleat;
    r += wave*(0.35*sin(4*a-1.6*t+lane) + 0.25*cos(7*a+t));
    // A brief crest travels through the filaments on a new syllable.
    float crest = sin(6*a + 2*lane - 3.2*t);
    r += u.motion.w * (0.035 + 0.032*crest);
    pos = float3(r*cos(a), r*sin(a), width*sin(twist) + 0.29*bend);
    pos.yz = rotate2(pos.yz, 0.47 + 0.18*sin(0.35*t) - 0.33*live);
    pos.xy = rotate2(pos.xy, -0.5+0.12*t);
    light = 0.64 + 0.55*pow(abs(cos(twist)), 3.0) + 0.35*pleat;
    light *= 1.0 + u.motion.w * (0.18 + 0.36*crest);
    pos.xy += wander*(0.002 + dust*(0.31+0.15*live))*u.shape.z*u.gesture.w;
    pos.xy *= 1.0+0.09*pos.z;
    float2 p = pos.xy*u.shape.x + u.view.zw*(0.68+0.45*pos.z);
    for (uint j=0; j<uint(u.gesture.x); ++j) {
        float2 delta = p-touches[j].xy;
        float d2 = dot(delta,delta);
        float influence = exp(-d2/max(0.0001, u.gesture.y*u.gesture.y*0.34));
        p += delta*rsqrt(max(d2,0.003))*influence*u.gesture.z*touches[j].z;
    }
    float depth = clamp(0.65+0.58*pos.z,0.15,1.2);
    float glint = pow(k, 16.0);
    float size = (1.0+1.35*h+1.8*glint)*u.shape.w*(0.7+0.45*depth);
    float flash = 1.0+u.light.y*(0.24+0.76*live)*sin(t*(1.2+h)+sparkle*tau);
    light *= (0.285+0.29*glint)*depth*flash*(1.0-0.75*dust);
    if (i%29 == 0) {
        p += wander*(0.09 + 0.84*v*v)*u.gesture.w;
        light = (0.08+0.4*glint)*(1.0-v*0.8)*flash;
        size *= 1.35;
    }
    size *= 1.48;
    if (i%5 == 0) {
        size *= 4.5;
        light *= 0.064*u.light.w;
    }
    float aspect = u.view.x;
    p *= float2(min(1.0,1.0/aspect),min(aspect,1.0));
    VertexOut out;
    out.position = float4(p,0.0,1.0);
    out.pointSize = clamp(size*u.view.y/1170.0*(1.0+voice*u.light.z*0.32),1.0,32.0);
    out.brightness = light*u.light.x;
    return out;
}
