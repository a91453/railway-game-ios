// Decision 2516: the station cutaway's one shader pair (Map3DStationCutawayView,
// as Android's map3d_cutaway.mat, decision 1853). Unlit: each face's shade is
// in its colour already (Map3DStationCutaway.Model). The map's own shaders,
// lights and fog have no part in it.

#include <metal_stdlib>
using namespace metal;

// Map3DStationCutaway.Vertex, 16 bytes.
struct Map3DCutawayVertexIn {
    packed_float3 position;
    uchar4 color;
};
static_assert(sizeof(Map3DCutawayVertexIn) == 16, "must match Map3DStationCutaway.Vertex");

// Map3DStationCutawayMetalView.Uniforms, 96 bytes.
struct Map3DCutawayUniforms {
    float4x4 viewProjection;
    // ClipPlane.vector: dot(clip, (p, 1)) >= 0 stays; (0, 0, 0, 1) cuts nothing.
    float4 clip;
    // Added to every position: how far its storey is lifted.
    float4 offset;
};
static_assert(sizeof(Map3DCutawayUniforms) == 96, "must match Map3DStationCutawayMetalView.Uniforms");

struct Map3DCutawayVertexOut {
    float4 position [[position]];
    float clip [[clip_distance]] [1];
    half4 color;
};

struct Map3DCutawayFragmentIn {
    float4 position [[position]];
    half4 color;
};

vertex Map3DCutawayVertexOut map3dCutawayVertex(uint index [[vertex_id]], const device Map3DCutawayVertexIn *vertices [[buffer(0)]],
                                                constant Map3DCutawayUniforms &uniforms [[buffer(1)]]) {
    Map3DCutawayVertexIn in = vertices[index];
    float4 at = float4(float3(in.position) + uniforms.offset.xyz, 1.0);
    float4 colour = float4(in.color) / 255.0;
    // The model's colours are sRGB; the target turns linear light back to it.
    float3 light = select(pow((colour.rgb + 0.055) / 1.055, 2.4), colour.rgb / 12.92, colour.rgb <= 0.04045);
    Map3DCutawayVertexOut out;
    out.position = uniforms.viewProjection * at;
    out.clip[0] = dot(uniforms.clip, at);
    // Premultiplied.
    out.color = half4(half3(light * colour.a), half(colour.a));
    return out;
}

fragment half4 map3dCutawayFragment(Map3DCutawayFragmentIn in [[stage_in]]) {
    return in.color;
}
