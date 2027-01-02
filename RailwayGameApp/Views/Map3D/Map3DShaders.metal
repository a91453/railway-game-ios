// ARCHITECTURE decision 229: the native 3D map's one pipeline. Every
// vertex carries its own colour (the art direction's "one material for the
// whole city", docs/art/3d-style-2026-10-13/README.md), lit by the sun and
// a sky-to-ground ambient light, and fading into the sky with distance.
// Decision 231: a vertex may also name a layer of one array of textures
// (Map3DSurface) and where in it it falls; the layer tints with the colour.

#include <metal_stdlib>
using namespace metal;

// Compile-time specialization constants (MTLFunctionConstantValues, Decision 1211).
// Helper declarations guard missing values with safe defaults so specialized and
// unspecialized builds behave consistently.
constant bool kEnableSunShadowRaw [[function_constant(0)]];
constant bool kShadowSingleTapRaw [[function_constant(1)]];
constant bool kEnableReflectionsRaw [[function_constant(2)]];
constant bool kEnableDetailTexRaw [[function_constant(3)]];
constant bool kEnableSurfaceArrayRaw [[function_constant(4)]];
constant bool kEnableAlphaDiscardRaw [[function_constant(5)]];
constant bool kEnableRevealDitherRaw [[function_constant(6)]];
constant bool kEnableSeeThroughRaw [[function_constant(7)]];
constant bool kEnableShadowHeightGuardRaw [[function_constant(8)]];
constant bool kBackfaceTintRaw [[function_constant(9)]];

constant bool kEnableSunShadow = is_function_constant_defined(kEnableSunShadowRaw) ? kEnableSunShadowRaw : true;
constant bool kShadowSingleTap = is_function_constant_defined(kShadowSingleTapRaw) ? kShadowSingleTapRaw : false;
constant bool kEnableReflections = is_function_constant_defined(kEnableReflectionsRaw) ? kEnableReflectionsRaw : true;
constant bool kEnableDetailTex = is_function_constant_defined(kEnableDetailTexRaw) ? kEnableDetailTexRaw : true;
constant bool kEnableSurfaceArray = is_function_constant_defined(kEnableSurfaceArrayRaw) ? kEnableSurfaceArrayRaw : true;
constant bool kEnableAlphaDiscard = is_function_constant_defined(kEnableAlphaDiscardRaw) ? kEnableAlphaDiscardRaw : false;
constant bool kEnableRevealDither = is_function_constant_defined(kEnableRevealDitherRaw) ? kEnableRevealDitherRaw : false;
constant bool kEnableSeeThrough = is_function_constant_defined(kEnableSeeThroughRaw) ? kEnableSeeThroughRaw : false;
constant bool kEnableShadowHeightGuard = is_function_constant_defined(kEnableShadowHeightGuardRaw) ? kEnableShadowHeightGuardRaw : false;
constant bool kBackfaceTint = is_function_constant_defined(kBackfaceTintRaw) ? kBackfaceTintRaw : false;

struct Map3DVertexIn {
    float3 position [[attribute(0)]];
    float3 normal [[attribute(1)]];
    float4 color [[attribute(2)]];
    float3 texture [[attribute(3)]];
};

// Track 4a packed vertex of the models drawn as instances (32 bytes, down
// from 40 bytes, -20%):
// position float3 (0), 16-bit octahedral normal short2Normalized (12),
// RGBA8 color uchar4Normalized (16), Float32 UV float2 (20), short layer (28).
struct Map3DPackedVertexIn {
    float3 position [[attribute(0)]];
    float2 octNormal [[attribute(1)]];
    float4 color [[attribute(2)]];
    float2 uv [[attribute(3)]];
    short layer [[attribute(4)]];
};

// Decision 2302: a scene chunk's vertex (Map3DCompactVertex), the same less
// its place on a texture. Decision 2530: 20 bytes, the rest in one word: the
// octahedral normal's two 11-bit signed numbers (bits 0-10 and 11-21, of
// 1023), the layer's code (22-29) and whether it has a place (30).
struct Map3DCompactVertexIn {
    float3 position [[attribute(0)]];
    float4 color [[attribute(1)]];
    uint packed [[attribute(2)]];
};

static inline float3 map3dDecodeOctNormal(float2 e) {
    float3 n = float3(e.x, e.y, 1.0 - abs(e.x) - abs(e.y));
    if (n.z < 0.0) {
        float2 s = float2(n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
        n.xy = (1.0 - abs(n.yx)) * s;
    }
    return normalize(n);
}

// Decision 242: the first of the materials (Map3DSurface.materials, from
// layer 18 on).
constant uint firstMaterial = 18;

// Decision 2530: Map3DCompactVertex.packed taken apart, as its Swift
// properties do. extract_bits of a signed number carries its sign up.
static inline int2 map3dUnpackCompactOct(uint packed) {
    int bits = as_type<int>(packed);
    return int2(extract_bits(bits, 0u, 11u), extract_bits(bits, 11u, 11u));
}

static inline float3 map3dUnpackCompactNormal(uint packed) {
    return map3dDecodeOctNormal(float2(map3dUnpackCompactOct(packed)) / 1023.0);
}

// A code from 192 on is a layer below 0, less 256; one under it the surface
// in its low 5 bits and, over them, which material it has (0: none).
static inline float map3dUnpackCompactLayer(uint packed) {
    uint code = extract_bits(packed, 22u, 8u);
    if (code >= 192u) { return float(int(code) - 256); }
    uint material = code >> 5u;
    return float((code & 31u) + (material > 0u ? (firstMaterial + material) * 64u : 0u));
}

static inline bool map3dUnpackCompactTextured(uint packed) {
    return extract_bits(packed, 30u, 1u) != 0u;
}

// Laid out as Map3DRenderer.uniforms writes it: a matrix, then eight
// four-float rows (decision 232's shade: the shadows' strength in x; decision
// 229 續: how far the city's lights are on in y; decision 349: the fog's
// z and w, the ground haze's density and height), then the night windows'
// rules (Map3DLighting.nightWindowRows: per surface layer, two to a row, the
// share lit and the brightest glass), then decision 356's reflections
// (Map3DReflection.rows): the strength (0 leaves them out), the ripples'
// seconds and how much of the sun shows; the zenith; the glint's colour
// (decision 2259: the two rows' w the level way toward a low sun, x and z).
// Decision 357: then the sun's shadow map (Map3DSunShadow.rows): from the
// scene to the map, then its strength (0 leaves it out), a texel of it, the
// normal's offset in metres and the depth's bias.
struct Map3DUniforms {
    float4x4 viewProjection;
    float4 sunDirection;
    float4 sunColor;
    float4 ambientSky;
    float4 ambientGround;
    float4 fogColor;
    float4 eye;
    float4 fog;
    float4 shade;
    float4 nightWindows[16];
    float4 mirror;
    float4 zenith;
    float4 glint;
    float4x4 sunMatrix;
    float4 sunShadow;
    // Decision 1285: what the weather has left on the surfaces
    // (Map3DSurfaceWeather.rows): how wet they are (x), how much fresh snow
    // lies on them (y), and how far the depth map is trusted as the rain's
    // shelter (z: the map is then drawn from straight above, not from the
    // sun, and sunShadow.x is 0). Decision 2419: w is 1 on a map that lies
    // under snow all winter (Rovaniemi's), 0 on any other.
    float4 surface;
    // Decision 1285: for a draw of trees (Map3DFoliage.rows), how far its
    // top sways now, in metres (x), the sway's seconds (y), the model's
    // height (z) and the share of it its crown starts at (w); all 0 for
    // any other draw.
    float4 foliage;
    // Decision 1285: for a draw of trees, the season's leaf colour at a
    // brightness of 1 (rgb) and how far the crown turns toward it (a).
    float4 leafTint;
    // Decision 1083 (SMALLSF-NIGHT-GLOW): global RGB colour temperature
    // multiplier (xyz) and warm-amber ground glow intensity (w).
    float4 colourGrade;
    // Decision 1233: where the frame's positions are counted from, the eye's
    // own place (Map3DCamera.Relative.origin): viewProjection is for a
    // position less this, so 300 km from the map's origin a corner keeps a
    // float's whole seven digits for what is near the eye.
    // Decision 1909: w, how far round the camera's target the ground is
    // built, in metres (Map3DGrade.edgeReach; 0: no fade at its edge).
    float4 cameraOrigin;
    // Decision 1233: xy, that place's x and z less whole patternWrap metres
    // (Map3DCamera.Relative.wrapped), for the ground's repeating patterns.
    // Decision 1909: zw, from the eye to the camera's target, x and z.
    float4 patternOrigin;
    // Decision 1605 (Isometric Ink photo filter, Decision 1589 uniforms):
    // inkOutline = (thicknessPx [0 when standard], depthEdgeThreshold, normalEdgeThreshold, celBands)
    // inkColour  = (inkR, inkG, inkB, warmShadowLift)
    float4 inkOutline;
    float4 inkColour;
    // Decision 1651 (YEO-4, Architectural Clay / Transit Overview mode):
    // clayOverview = (strength [0 when off], clayTintR, clayTintG, clayTintB)
    float4 clayOverview;
    // Decision 1966 (Map3DSpeedSense.trackRow): the followed train's speed
    // in metres a second (x), how long the shutter stands open in seconds
    // (y), how strong the track's rhythm is (z; 0: none, the track as it
    // was) and how much stronger with the eye low over the rails (w).
    float4 trackSpeed;
    // Decision 2326 (Map3DStreetLight.row): the light the region's street
    // lights give its roads this night, dry, wet or under snow (rgb), and
    // how much of a lamp a wet road mirrors (w; 0 dry and under snow).
    float4 streetLamp;
    // Decision 1233 (nearTreeClearance): for a draw of trees, how near the
    // eye a tree is gone (x) and from how far it stands whole (y), in metres
    // from its trunk, and the model's height (z); all 0 for any other draw.
    float4 nearTree;
};

// FP16 (2026-12-03, Map3D phone performance step 2): the colour travels to
// the fragment in half precision. The normal stays float: the detail
// textures are laid along it in the scene's metres (map3dShade's `facing`),
// where half's 1/2048 would move them by metres from pixel to pixel; so do
// where things are, their depth and the textures' coordinates.
struct Map3DVertexOut {
    float4 position [[position]];
    half3 color;
    float3 normal;
    float3 world;
    float2 surfaceAt;
    // Decision 1233: where it is on the ground's repeating patterns (x and
    // z, a whole number of patternWrap metres from where it is), to under
    // a millimetre anywhere: `world` holds a place to 3 cm 300 km out,
    // which striped the ripples, the road's grain and the lights' pools.
    float2 wrapped;
    float layer [[flat]];
    // The face's plane (its distance along its normal), the same over the
    // face, to tell one face's windows from another's.
    float plane [[flat]];
    // Decision 721: 1 for a train (Map3DInstance.lit), which the night
    // does not dim; 0 for anything else.
    // Decision 2357: skylineLit for a landmark of the skyline.
    // Decision 2365: mountainLit for the mountains round the map.
    float lit [[flat]];
};

constant float skylineLit = -1.0;
constant float mountainLit = -2.0;
// Decision 2365: how far into the fog the ink look takes a mountain to be:
// wholly, as all else that far off is. Less, and its few steps of brightness
// cut the soft slopes into dark patches.
constant float mountainInkFog = 1.0;
static inline bool map3dIsSkyline(float lit) { return lit < -0.5 && lit > -1.5; }
static inline bool map3dIsMountain(float lit) { return lit < -1.5; }

// Decision 1233: where `world` of the scene falls in the view, counted
// from the eye: less the eye's place first (a float takes one near it from
// another with nothing lost), then through the matrix worked out for that.
static inline float4 map3dClip(constant Map3DUniforms &uniforms, float3 world) {
    return uniforms.viewProjection * float4(world - uniforms.cameraOrigin.xyz, 1.0);
}

// Decision 1233: Map3DVertexOut.wrapped for `world`.
static inline float2 map3dWrapped(constant Map3DUniforms &uniforms, float3 world) {
    return (world - uniforms.cameraOrigin.xyz).xz + uniforms.patternOrigin.xy;
}

// Decision 1233: every how many metres the ground's patterns repeat
// (Map3DCamera.patternWrap): whole pools' squares, lights' squares and
// grain tiles; and a cell's own number among those of one repeat, so its
// hash is the same whichever repeat the eye is in.
constant float patternWrap = 7488.0;
static inline float2 map3dWrappedCell(float2 cell, float cellsARepeat) {
    return cell - cellsARepeat * floor(cell / cellsARepeat);
}

// Opt-in native glass only. Existing trainGlass/steel retain their old pass.
static bool map3dIsTransparentGlass(float layer) { return layer < -15.5 && layer > -17.5; }

// Decision 1299: Reversed-Z clip-space depth bias for road carriageways and
// markings (Map3DRoadPresentation): fractional eye-distance slope and hard cap
// in world metres so tightened physical lifts never Z-fight yet stay far below
// vehicle tyres and bridge decks.
constant float2 roadDepthBias = {0.0005, 0.14};
constant float2 markingDepthBias = {0.0012, 0.30};

static inline float map3dRoadDepthPushMetres(float layer, float eyeDistance) {
    float d = max(eyeDistance, 0.0);
    if (layer < -20.5 && layer > -21.5) { return min(d * markingDepthBias.x, markingDepthBias.y); }
    if (layer >= 0.0) {
        uint surface = uint(layer + 0.5) % 64u;
        if (surface == 22u || surface == 23u) { return min(d * markingDepthBias.x, markingDepthBias.y); }
    }
    if (layer < -10.5 && layer > -11.5) { return min(d * roadDepthBias.x, roadDepthBias.y); }
    return 0.0;
}

// Decision 2570: only a vertex inside the near plane (clip.z < clip.w) is
// pushed. One between the eye and the near plane (0 < clip.w < near) already
// has clip.z > clip.w: min(clip.w, ...) would pull it back, and interpolation
// would sink the whole of a long road quad under the sidewalk.
// Map3DRoadPresentation.biasedClipZ is the same sum in Swift.
static inline float4 map3dApplyRoadDepthBias(float4 clip, float layer) {
    float push = map3dRoadDepthPushMetres(layer, clip.w);
    if (push > 0.0 && clip.w > 0.0 && clip.z > 0.0 && clip.z < clip.w) {
        clip.z = min(clip.w, clip.z + clip.z * (push / max(clip.w, 1.0)));
    }
    return clip;
}

vertex Map3DVertexOut map3dVertex(Map3DVertexIn in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]]) {
    Map3DVertexOut out;
    out.position = map3dClip(uniforms, in.position);
    out.position = map3dApplyRoadDepthBias(out.position, in.texture.z);
    out.color = half3(in.color.rgb);
    out.normal = in.normal;
    out.world = in.position;
    out.wrapped = map3dWrapped(uniforms, in.position);
    out.surfaceAt = in.texture.xy;
    out.layer = in.texture.z;
    out.plane = dot(in.position, normalize(in.normal));
    out.lit = 0.0;
    return out;
}

// Decision 2302: a chunk's meshes. The places on a texture are a table of
// the first so many vertices' (Map3DCompactMesh.places), read by the
// vertex's own number; a vertex without one is at (0, 0) and reads nothing.
// Decision 2530: packed_float2, for after an odd number of 20-byte vertices
// the table starts on 4 bytes, not the 8 a float2 must.
vertex Map3DVertexOut map3dCompactVertex(Map3DCompactVertexIn in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                         const device packed_float2 *places [[buffer(4)]], uint number [[vertex_id]]) {
    float3 normal = map3dUnpackCompactNormal(in.packed);
    float layer = map3dUnpackCompactLayer(in.packed);
    Map3DVertexOut out;
    out.position = map3dClip(uniforms, in.position);
    out.position = map3dApplyRoadDepthBias(out.position, layer);
    out.color = half3(in.color.rgb);
    out.normal = normal;
    out.world = in.position;
    out.wrapped = map3dWrapped(uniforms, in.position);
    out.surfaceAt = map3dUnpackCompactTextured(in.packed) ? float2(places[number]) : float2(0.0);
    out.layer = layer;
    out.plane = dot(in.position, normal);
    out.lit = 0.0;
    // Decision 2357: a landmark of the skyline (Map3DSkylineBeacons.mark, an
    // alpha of 254 of 255; every other vertex of a chunk is opaque).
    if (in.color.a > 0.9941 && in.color.a < 0.9980) { out.lit = skylineLit; }
    // Decision 2365: a mountain (Map3DHorizonRings.marker, 253 of 255).
    if (in.color.a > 0.9902 && in.color.a < 0.9941) { out.lit = mountainLit; }
    return out;
}

// Decision 230 + Track 4a: packed model instance (56 bytes, down from 80 bytes,
// -30%): 3×4 affine transform (bottom row is always 0,0,0,1) + RGBA8 stripe/lit
// + 32-bit flags (Decision 1214: bits 0..11 LUT offset, 12..15 swap count,
// 16..19 material flags, 20..31 reserved).
struct Map3DInstance {
    packed_float3 c0;
    packed_float3 c1;
    packed_float3 c2;
    packed_float3 c3;
    uint stripeRGBA;
    uint flags;
};
static_assert(sizeof(Map3DInstance) == 56, "Map3DInstance must match Map3DPackedInstance (56 bytes)");

// Decision 1214 (PR 2A): GPU Paint LUT entry (32 bytes), matching Swift
// Map3DPaintSwap (`fromRGBMinZ`, `toRGBMaxZ`).
struct Map3DPaintSwap {
    float4 fromRGBMinZ;
    float4 toRGBMaxZ;
};
static_assert(sizeof(Map3DPaintSwap) == 32, "Map3DPaintSwap must match Swift Map3DPaintSwap (32 bytes)");

constant uint kPaintTableOffsetMask = 0x0FFFu;
constant uint kPaintSwapCountShift = 12u;
constant uint kPaintSwapCountMask = 0xFu;
constant uint kMaterialFlagsShift = 16u;
constant uint kMaterialFlagsMask = 0xFu;
constant uint kMaterialFlagProtectSkinHair = 0x1u;
constant uint kMaterialFlagForcePlainSteel = 0x2u;

static inline bool map3dMatchShade(float3 c255, float3 base255, thread float &factorOut) {
    float size = base255.x * base255.x + base255.y * base255.y + base255.z * base255.z;
    if (size <= 0.0) { return false; }
    float factor = (c255.x * base255.x + c255.y * base255.y + c255.z * base255.z) / size;
    float brightest = max(base255.x, max(base255.y, base255.z));
    constexpr float tolerance = 1.5;
    constexpr float darkest = 8.0;
    if (factor * brightest < darkest || factor > 1.0 + tolerance / brightest) { return false; }
    float3 diff = abs(c255 - factor * base255);
    if (max(diff.x, max(diff.y, diff.z)) > tolerance) { return false; }
    factorOut = min(factor, 1.0);
    return true;
}

static inline bool map3dIsProtectedPedestrianPart(float3 c255) {
    float factor = 0.0;
    // Matches Map3DPaintLUT.protectedPedestrianColours:
    // skin (237, 196, 160), hair (44, 42, 48), tankSteel (200, 205, 210), tyre (43, 46, 52).
    if (map3dMatchShade(c255, float3(237.0, 196.0, 160.0), factor)) { return true; }
    if (map3dMatchShade(c255, float3(44.0, 42.0, 48.0), factor)) { return true; }
    if (map3dMatchShade(c255, float3(200.0, 205.0, 210.0), factor)) { return true; }
    if (map3dMatchShade(c255, float3(43.0, 46.0, 52.0), factor)) { return true; }
    return false;
}

static inline float3 map3dInstancePoint(Map3DInstance inst, float3 p) {
    return float3(inst.c0) * p.x + float3(inst.c1) * p.y + float3(inst.c2) * p.z + float3(inst.c3);
}

static inline float3 map3dInstanceNormal(Map3DInstance inst, float3 n) {
    return float3(inst.c0) * n.x + float3(inst.c1) * n.y + float3(inst.c2) * n.z;
}

// Decision 1285: the trees in the wind, as Map3DFoliage holds the same
// numbers: the sway's clock runs round every foliageClock seconds and each
// motion a whole number of times in it (the sway, the gust over it, the
// leaves' tremble), so nothing jumps when it starts again; how much of the
// gust is laid over the sway and how large the tremble is beside it; the
// level way the wind blows; and how the phase runs over the ground (turns
// a metre), so a wood's trees lean one after another.
constant float foliageClock = 60.0;
constant float3 foliageTurns = {9.0, 17.0, 50.0};
constant float foliageGust = 0.5;
constant float foliageFlutter = 0.2;
constant float2 foliageWind = {0.8, 0.6};
constant float2 foliagePhaseRuns = {0.0137, 0.0091};

vertex Map3DVertexOut map3dInstancedVertex(Map3DPackedVertexIn in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                           const device Map3DInstance *instances [[buffer(2)]],
                                           const device Map3DPaintSwap *paintLUT [[buffer(3)]],
                                           uint instance [[instance_id]]) {
    Map3DInstance car = instances[instance];
    float3 world = map3dInstancePoint(car, in.position);
    // Decision 1285: a draw of trees (foliage.z, the model's height, is set
    // for no other) sways in the wind, here in the vertex stage, so no
    // mesh is rebuilt and nothing but the trees moves: the foot stays, the
    // top leans most (the square of how far up), and the leaves tremble.
    // Paused or with Reduce Motion the sway (foliage.x) eases to 0. `leaf`
    // is how much of a leaf the corner is, for the season's tint below: the
    // corners that take the instance's colour (alpha 0), or for a model
    // whose leaves are its own colours, those in its crown.
    float leaf = 0.0;
    if (uniforms.foliage.z > 0.0) {
        float up = saturate(in.position.z / uniforms.foliage.z);
        leaf = in.color.a < 0.5 ? 1.0 : smoothstep(uniforms.foliage.w, uniforms.foliage.w + 0.25, up);
        if (uniforms.foliage.x > 0.0) {
            float3 stands = float3(car.c3);
            float turn = 2.0 * M_PI_F / foliageClock;
            float phase = fract(dot(stands.xz, foliagePhaseRuns)) * 2.0 * M_PI_F;
            float t = uniforms.foliage.y * turn;
            float lean = sin(t * foliageTurns.x + phase) + foliageGust * sin(t * foliageTurns.y + phase * 1.6);
            float tremble = sin(t * foliageTurns.z + phase * 3.1 + in.position.x * 2.3 + in.position.y * 1.9) * up * foliageFlutter;
            float reach = uniforms.foliage.x * length(float3(car.c0));
            world.xz += (foliageWind * (lean * up * up) + float2(-foliageWind.y, foliageWind.x) * tremble) * reach;
        }
    }
    // Decision 1233 (nearTreeClearance): a tree right by the eye filled the
    // view with leaves. Here, in the vertex stage (no discard in the
    // fragment's, so the early depth test stays), it draws in to its foot
    // as the eye comes within nearTree.y metres of its trunk and is gone,
    // every corner at the one point, within nearTree.x
    // (Map3DCamera.nearTreeShare).
    if (uniforms.nearTree.y > 0.0) {
        float3 foot = float3(car.c3);
        float3 toEye = uniforms.eye.xyz - foot;
        float tall = uniforms.nearTree.z * length(float3(car.c0));
        toEye.y -= clamp(toEye.y, 0.0, tall);
        float kept = smoothstep(uniforms.nearTree.x, uniforms.nearTree.y, length(toEye));
        world = foot + (world - foot) * kept;
    }
    float3 normal = map3dDecodeOctNormal(in.octNormal);
    float4 stripe = unpack_unorm4x8_to_float(car.stripeRGBA);
    Map3DVertexOut out;
    out.position = map3dClip(uniforms, world);
    float3 rgb = mix(stripe.rgb, in.color.rgb, in.color.a);
    // Decision 1285: a tree's crown turned toward the season's colour at
    // the leaf's own brightness (Map3DSeason.tintRow), so it is never
    // brighter than it was; a pale leaf's (blossom) dimmed where the
    // season's colour would pass what the screen shows.
    if (uniforms.leafTint.a > 0.0 && leaf > 0.0) {
        float3 turned = uniforms.leafTint.rgb * dot(rgb, float3(0.2126, 0.7152, 0.0722));
        turned /= max(1.0, max(turned.r, max(turned.g, turned.b)));
        rgb = mix(rgb, turned, uniforms.leafTint.a * leaf);
    }
    out.normal = map3dInstanceNormal(car, normal);
    out.world = world;
    out.wrapped = map3dWrapped(uniforms, world);
    // Decision 229 續: a street light's head glows (Map3DVertex.glowing).
    // Decision 450: a train's glass, stainless body or lit glass
    // (Map3DVertex.trainGlass, trainSteel, trainGlassLit), its u the shade
    // decision 439 baked into it.
    float layer = float(in.layer);
    bool isPlain = layer > -1.5 && layer < -0.5;
    bool isSteel = layer > -14.5 && layer < -13.5;
    bool glowing = layer < -1.5 && layer > -2.5;
    bool material = layer < -12.5 && layer > -15.5;
    bool transparent = map3dIsTransparentGlass(layer);
    float2 surfaceAt = transparent ? in.uv : material ? float2(in.uv.x, 0.0) : float2(0.0);
    float outLayer = (glowing || material || transparent) ? layer : -1.0;

    uint paintOffset = car.flags & kPaintTableOffsetMask;
    uint paintCount = (car.flags >> kPaintSwapCountShift) & kPaintSwapCountMask;
    uint materialFlags = (car.flags >> kMaterialFlagsShift) & kMaterialFlagsMask;
    if ((materialFlags & kMaterialFlagForcePlainSteel) != 0u && isSteel) {
        outLayer = -1.0;
        surfaceAt.x = 0.0;
    }
    if (paintCount > 0u && in.color.a > 0.998 && (isPlain || isSteel)) {
        float3 c255 = round(in.color.rgb * 255.0);
        bool protect = ((materialFlags & kMaterialFlagProtectSkinHair) != 0u) && map3dIsProtectedPedestrianPart(c255);
        if (!protect) {
            for (uint i = 0u; i < paintCount; ++i) {
                Map3DPaintSwap swap = paintLUT[paintOffset + i];
                if (in.position.z < swap.fromRGBMinZ.w || in.position.z > swap.toRGBMaxZ.w) { continue; }
                float3 base255 = round(swap.fromRGBMinZ.rgb * 255.0);
                float factor = 0.0;
                if (map3dMatchShade(c255, base255, factor)) {
                    rgb = clamp(swap.toRGBMaxZ.rgb * factor, float3(0.0), float3(1.0));
                    if (isSteel) {
                        outLayer = -1.0;
                        surfaceAt.x = 0.0;
                    }
                    break;
                }
            }
        }
    }

    out.color = half3(rgb);
    out.surfaceAt = surfaceAt;
    out.layer = outLayer;
    out.plane = 0.0;
    out.lit = stripe.a;
    return out;
}

// Decision 242: how many metres one repeat of each material covers, from
// firstMaterial on (Map3DSurface.detailRepeat).
constant float detailRepeat[4] = {3.6, 1.8, 1.8, 1.8};

// Decision 231: where a texel's alpha (its mask) is 1 it is a brightness
// around mid grey that scales the vertex's colour (walls keep the
// palette's colours); where 0 it keeps its own colour (glass, shutters).
// Decision 242: a vertex's layer may also name a material (in steps of
// 64), a fine grey pattern laid in the scene's metres over the tinted
// part, fading out from 200 m to 600 m away.
// Decision 229 續: a number from 0 to 1 for a point, the same every time
// (Web/CityView's hash12, MIT).
float hash12(float2 p) {
    float3 q = fract(float3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

// Decision 349: the picture's finish, as Map3DGrade works it out (the
// web view's Neutral tone mapping's shoulder and its Picture at its
// defaults, Web/CityView/src/world/atmosphere.js, MIT), and fog.js's haze
// lying on the ground. Change both together.
float map3dHaze(float eyeHeight, float3 way, float far, float density, float height) {
    float start = max(eyeHeight / height, 0.0);
    float k = way.y * far / height;
    float end = max(start + k, -8.0);
    float through = abs(k) > 1e-3 ? (exp(-start) - exp(-end)) / k : exp(-start);
    return 1.0 - exp(-density * far * through);
}

// Decision 1651 (YEO-1): far-horizon atmospheric fade constants matching
// Map3DGrade (horizonStartFloor, horizonDefaultEnd, horizonMinSpan,
// horizonNearReach, horizonFarShare, horizonSlopeRange, horizonColourMatchRange,
// horizonGlowFadeRange). Change both together.
constant float4 horizonFadeDistances = {800.0, 3200.0, 900.0, 2200.0};
constant float3 horizonFadeParams = {0.85, 0.06, 0.30};
constant float4 horizonFadeTail = {0.60, 1.0, 0.75, 1.0};

static inline float map3dHorizonFade(float far, float fogNear, float fogFar, float rayY) {
    float start = max(fogNear, horizonFadeDistances.x);
    float rawEnd = min(fogFar * horizonFadeParams.x, max(fogNear + horizonFadeDistances.w, horizonFadeDistances.y));
    float end = max(start + horizonFadeDistances.z, rawEnd);
    float farShare = smoothstep(start, end, far);
    float grazing = 1.0 - smoothstep(horizonFadeParams.y, horizonFadeParams.z, abs(rayY));
    return farShare * grazing;
}

// Decision 2357: the fog on a landmark of the skyline, seen past the built
// ground: `land`, what anything else there has, or where that is less the
// air's alone. Matches Map3DSkylineBeacons.fog (clearTo, airScale,
// fadesFrom, farthest; mistSlope, ownAir) and Android's
// Map3DSkylineBeaconsEngine; change the three together. `visibility` is
// the day's (shade.w), 0 where the layer is off.
constant float4 skylineAir = {1500.0, 7250.0, 11000.0, 12000.0};
constant float3 skylineFoot = {0.03, 1000.0, 2500.0};

static inline float map3dSkylineFog(float land, float far, float rayY, float visibility) {
    if (visibility <= 0.0) { return land; }
    float seen = far / visibility;
    float clear = exp(-max(seen - skylineAir.x, 0.0) / skylineAir.y) * (1.0 - smoothstep(skylineAir.z, skylineAir.w, seen));
    clear *= 1.0 - smoothstep(0.0, skylineFoot.x, -rayY);
    return land - max(land - (1.0 - clear), 0.0) * smoothstep(skylineFoot.y, skylineFoot.z, far);
}

// Decision 2259: the air toward a low sun, as Map3DWaterAtmosphereOptical
// holds the same numbers: the sine of the sun's height up to which it glows
// whole and from which not at all; the lobe's power and strength, the wide
// one of the sky's own round its sun (map3dSkyFragment), so the far ground
// and the sky behind it meet; its colour.
constant float2 sunScatterHeights = {0.12, 0.34};
constant float2 sunScatterLobe = {12.0, 0.18};
constant float3 sunScatterColour = {1.0, 0.82, 0.60};

// The level way toward `sun`, as long as the air toward it glows.
static inline float2 map3dSunScatterWay(float3 sun, float shown) {
    float level = length(sun.xz);
    if (level <= 1e-4 || shown <= 0.0) { return float2(0.0); }
    float low = 1.0 - smoothstep(sunScatterHeights.x, sunScatterHeights.y, sun.y);
    return sun.xz / level * (min(shown, 1.0) * low * pow(level, sunScatterLobe.x));
}

// What it adds to the fog's colour along `way`.
static inline float3 map3dSunScatter(float3 way, float2 toward) {
    float strength = length(toward);
    if (strength <= 1e-4) { return float3(0.0); }
    float facing = max(dot(way.xz, toward) / strength, 0.0);
    return sunScatterColour * (pow(facing, sunScatterLobe.x) * sunScatterLobe.y * strength);
}

// Decision 1909 (YEO-1): the last fifth of the ground built round the
// camera's target dissolves too, at slopes map3dHorizonFade leaves alone
// (a leaning view from high up sees that edge 14 degrees down). Matches
// Map3DGrade.edgeFade (edgeStartShare, edgeSlopeRange); change both together.
constant float3 horizonEdgeFade = {0.80, 0.42, 0.55};

static inline float map3dEdgeFade(float3 world, float far, float rayY, constant Map3DUniforms &uniforms) {
    float reach = uniforms.cameraOrigin.w;
    if (reach <= 0.0) { return 0.0; }
    float out = distance(world.xz - uniforms.eye.xz, uniforms.patternOrigin.zw);
    float edge = smoothstep(reach * horizonEdgeFade.x, reach, out);
    float clearOfEye = smoothstep(horizonFadeDistances.x, horizonFadeDistances.x + horizonFadeDistances.z, far);
    return edge * clearOfEye * (1.0 - smoothstep(horizonEdgeFade.y, horizonEdgeFade.z, abs(rayY)));
}

// FP16 (2026-12-03): in half precision, and without its two pow() where
// the shoulder leaves the colour alone. Taken into linear light (2.2),
// tinted and taken back (1 / 2.2), a colour comes out as itself times the
// tint through 1 / 2.2 (finishGain), so a colour whose brightest channel
// is under the shoulder's start taken back to the screen (finishBelow,
// 0.76 ^ (1 / 2.2)) skips both: the same picture, as
// Map3DGrade.finishGain and finishBelow check.
constant float3 finishGain = {0.9942987, 1.0055215, 0.9942987};
constant float finishBelow = 0.8827228;

half3 map3dFinish(half3 colour) {
    half3 positive = max(colour, 0.0h);
    half3 g;
    if (max(positive.r, max(positive.g, positive.b)) < half(finishBelow)) {
        g = positive * half3(finishGain);
    } else {
        half3 c = pow(positive, 2.2h);
        half peak = max(c.r, max(c.g, c.b));
        const half start = 0.8h - 0.04h;
        if (peak >= start) {
            const half d = 1.0h - start;
            half newPeak = 1.0h - d * d / (peak + d - start);
            c *= newPeak / peak;
            half w = 1.0h - 1.0h / (0.15h * (peak - newPeak) + 1.0h);
            c = mix(c, half3(newPeak), w);
        }
        c *= half3(1.0h, 1.025h, 1.0h) * 0.9875h;
        g = pow(c, 1.0h / 2.2h);
    }
    half l = dot(g, half3(0.2126h, 0.7152h, 0.0722h));
    g += g * (0.009h * (1.0h - smoothstep(0.0h, 0.5h, l)) * (1.0h - l) / max(l, 0.05h) * 0.5h) + 0.045h * smoothstep(0.5h, 1.0h, l) * l;
    return clamp(g, 0.0h, 1.0h);
}

// `base` lit by the sun and the sky on a face looking along `normal` at
// `world`, then what it mirrors laid over it by its share (`mirrored`'s
// alpha, decision 356), its own light `glow` added, faded into the fog,
// and finished. Decision 352: the signs end the same way.
// Decision 357: how much of the sun reaches `world` on a face looking
// along `normal`, 0 to 1: the sun's shadow map (Map3DSunShadow) looked up
// a texel out along the normal and a little nearer the sun, a tent filter
// of four taps, faded out at the square's edge.
// The map is 16-bit depth (about 12 cm a step over its 8 km): the 0.3 m
// depth bias in `sunShadow.w` clears the rounding, so none is added here.
static inline float map3dSunSeenImpl(float3 world, float3 normal, constant Map3DUniforms &uniforms, depth2d<float> sunShadow,
                                     bool enableSunShadow, bool shadowSingleTap) {
    if (!enableSunShadow) { return 1.0; }
    float strength = uniforms.sunShadow.x;
    float ndl = max(dot(normal, uniforms.sunDirection.xyz), 0.0);
    if (strength <= 0.0 || ndl <= 0.0) { return 1.0; }
    // Decision 1211: wall-only slope-aware normal offset so horizontal ground keeps
    // zero offset (preventing rail/platform/pedestrian contact gaps) while vertical
    // walls offset proportionally to grazing sun angle.
    float slope = sqrt(saturate(1.0 - ndl * ndl)) * saturate(1.0 - normal.y * normal.y);
    float4 at = uniforms.sunMatrix * float4(world + normal * (uniforms.sunShadow.z * slope), 1.0);
    float edge = max(abs(at.x), abs(at.y));
    if (edge >= 1.0 || at.z <= 0.0 || at.z >= 1.0) { return 1.0; }
    constexpr sampler s(coord::normalized, filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float2 uv = float2(at.x * 0.5 + 0.5, 0.5 - at.y * 0.5);
    float texel = abs(uniforms.sunShadow.y), depth = at.z - uniforms.sunShadow.w;
    float fade = strength * (1.0 - smoothstep(0.85, 1.0, edge));
    // Map3D phone performance, step 5 (2026-12-03): a negative texel is
    // Automatic over its budget (Map3DSunShadow.loweredTaps): one compare,
    // the sampler's own two-by-two, a harder edge.
    if (shadowSingleTap || uniforms.sunShadow.y < 0.0) { return mix(1.0, sunShadow.sample_compare(s, uv, depth), fade); }
    // Tent PCF, four bilinear compares weighted to a 3x3 tent (Castano,
    // The Witness; after ImmersiveMap's shadowWindowVisibility in
    // Render/Shaders/Shared/RenderUniforms.h, MIT, Copyright (c) 2025-2026
    // ImmersiveMap contributors): the edge ramps over the same two texels at
    // every angle, not in steps along the grid.
    float2 coords = uv / texel;
    float2 base = floor(coords + 0.5);
    float2 f = coords + 0.5 - base;
    float2 baseUV = (base - 0.5) * texel;
    float2 w0 = 3.0 - 2.0 * f, w1 = 1.0 + 2.0 * f;
    float2 o0 = (2.0 - f) / w0 - 1.0, o1 = f / w1 + 1.0;
    float seen = 0.0;
    seen += w0.x * w0.y * sunShadow.sample_compare(s, baseUV + float2(o0.x, o0.y) * texel, depth);
    seen += w1.x * w0.y * sunShadow.sample_compare(s, baseUV + float2(o1.x, o0.y) * texel, depth);
    seen += w0.x * w1.y * sunShadow.sample_compare(s, baseUV + float2(o0.x, o1.y) * texel, depth);
    seen += w1.x * w1.y * sunShadow.sample_compare(s, baseUV + float2(o1.x, o1.y) * texel, depth);
    seen *= 1.0 / 16.0;
    return mix(1.0, seen, fade);
}

float map3dSunSeen(float3 world, float3 normal, constant Map3DUniforms &uniforms, depth2d<float> sunShadow) {
    return map3dSunSeenImpl(world, normal, uniforms, sunShadow, kEnableSunShadow, kShadowSingleTap);
}

// Decision 1285: how much of the rain or the snow reaches `world`, 0 (under
// a roof, a canopy, a viaduct) to 1 (open to the sky). While it rains or
// snows, and until the ground has dried, the sun's shadow map is drawn from
// straight above instead (Map3DShelter): an overcast sky casts no hard
// shadows, so the one map serves, and what stands over a place is what
// keeps it dry. One compare, the sampler's own two-by-two, faded out at the
// square's edge as the shadows are; `surface.z` is how far the map is
// trusted (0 while it is the sun's, or none is drawn: everything open).
static inline float map3dOpenSky(float3 world, constant Map3DUniforms &uniforms, depth2d<float> shelter, bool enableSunShadow) {
    float trusted = uniforms.surface.z;
    if (!enableSunShadow || trusted <= 0.0) { return 1.0; }
    float4 at = uniforms.sunMatrix * float4(world, 1.0);
    float edge = max(abs(at.x), abs(at.y));
    if (edge >= 1.0 || at.z <= 0.0 || at.z >= 1.0) { return 1.0; }
    constexpr sampler s(coord::normalized, filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float2 uv = float2(at.x * 0.5 + 0.5, 0.5 - at.y * 0.5);
    float reached = shelter.sample_compare(s, uv, at.z - uniforms.sunShadow.w);
    return mix(1.0, reached, trusted * (1.0 - smoothstep(0.85, 1.0, edge)));
}

// Decision 1299: dim night road street-light pools beneath low bridges and
// viaducts (<= 16 m clearance), smoothly restoring open lighting by 26 m.
constant float3 roadPoolBridgeHeight = {1.5, 16.0, 26.0};
constant float shelterDepthSpan = 8000.0;

static inline float map3dRoadPoolOverhead(float3 world, constant Map3DUniforms &uniforms, depth2d<float> shelter, bool enableSunShadow) {
    float trusted = uniforms.surface.z;
    if (!enableSunShadow || trusted <= 0.0) { return 1.0; }
    float4 at = uniforms.sunMatrix * float4(world, 1.0);
    float edge = max(abs(at.x), abs(at.y));
    if (edge >= 1.0 || at.z <= 0.0 || at.z >= 1.0) { return 1.0; }
    constexpr sampler s(coord::normalized, filter::nearest, address::clamp_to_edge);
    float2 uv = float2(at.x * 0.5 + 0.5, 0.5 - at.y * 0.5);
    float topDepth = shelter.sample(s, uv, level(0));
    float overheadM = (at.z - topDepth) * shelterDepthSpan;
    if (overheadM <= roadPoolBridgeHeight.x) { return 1.0; }
    float open = smoothstep(roadPoolBridgeHeight.y, roadPoolBridgeHeight.z, overheadM);
    return mix(1.0, open, trusted * (1.0 - smoothstep(0.85, 1.0, edge)));
}

// Decision 721: the night. As the city's lights come on (shade.y) the
// model look's light falls to nightDim of itself, so the lit windows and
// the street lights' pools are what shows; the ballast of a track bed and
// the trains keep their light and are lit a little more (trackLit,
// stockLit of their colour), so the player's line is the lightest thing
// on the dark ground. Map3DNight in GamePresentation holds the same
// numbers; tools/map3d-preview draws the same.
// Decision 2419: on a map under snow what faces the sky falls to
// nightDimSnow only (snow gives the sky and the town their light back);
// the walls to nightDim as everywhere.
constant float nightDim = 0.42;
constant float nightDimSnow = 0.52;
constant float trackLit = 0.30;
constant float stockLit = 0.30;
// The dimming and the track's and trains' light come in together and
// fast, between these two shares of the city's lights (some eight minutes
// of dusk): the track turns from darker than the ground to lighter than
// it, and for the moment between the two it is neither.
constant float2 nightFall = {0.45, 0.60};
float map3dNightFall(float lights) { return smoothstep(nightFall.x, nightFall.y, lights); }

// Decision 1083 (SMALLSF-NIGHT-GLOW): global colour temperature & warm amber
// ground glow constants (Map3DNightGlow in GamePresentation holds the same
// numbers; tools/map3d-preview draws the same).
constant float keptGradeMix = 0.45;
constant float fogGradeMix = 0.50;
constant float3 amberPoolTint = {1.0, 0.72, 0.34};
constant float poolAmberMix = 0.55;
constant float poolAlphaBoost = 0.18;
// Decision 2326 (Map3DStreetLight.amberShare): only a warm light turns amber
// late at night; one with more blue than red (Japan's 4500 K) stays white.
static inline half map3dAmberShare(half3 light) { return light.b > light.r ? 0.0h : 1.0h; }

// Decision 357: `sunSeen` the share of the sun that reaches it.
// Decision 370: `soft`, the model look's light (the city, its trains and
// vehicles): mostly sky, a little sun, its shadows at 55 %, following the
// time of day (1 at 14:00, darker and warmer at dusk and night); the signs
// keep the sun and sky as they were.
// Decision 721: `kept`, the share of it the night does not dim (the
// player's track bed, a train).
// FP16 (2026-12-03): the colours, the light and the fog's mix in half
// precision; the fog's distances in metres and the haze's exponentials in
// float, the share of fog they come to then taken to half.
static inline half3 map3dApplyIsometricInk(half3 finalColour, float3 world, float3 normal, float fogFactor, constant Map3DUniforms &uniforms) {
    float thickness = uniforms.inkOutline.x;
    if (thickness <= 0.0) { return finalColour; }

    float bands = max(2.0, floor(uniforms.inkOutline.w + 0.5));
    float lift = clamp(uniforms.inkColour.w, 0.0, 0.5);
    float luma = clamp(dot(float3(finalColour), float3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
    float band = min(floor(luma * bands), bands - 1.0);
    float quantizedLuma = lift + (1.0 - lift) * (band / (bands - 1.0));
    half3 scaled = finalColour * half(quantizedLuma / max(luma, 0.06));
    half3 shadowFloor = max(finalColour, half3(lift * 0.85, lift * 0.82, lift * 0.78));
    half3 celColour = luma < 0.06 ? mix(finalColour, shadowFloor, 0.45h) : clamp(scaled, 0.0h, 1.0h);
    half3 flatColour = mix(finalColour, celColour, half(0.75 * (1.0 - fogFactor * 0.8)));

    float dist = max(distance(world, uniforms.eye.xyz), 1.0);
    float depthDelta = length(float2(dfdx(dist), dfdy(dist))) / dist;
    // Decision 1678: a degenerate triangle's normal has no length, and
    // normalize() of it is a division by zero whose NaN the derivatives
    // below would spread to the whole quad; it is drawn with no crease.
    float normalLength = length(normal);
    float3 unitNormal = normalLength > 1e-5 ? normal / normalLength : float3(0.0, 1.0, 0.0);
    float3 dndx = dfdx(unitNormal);
    float3 dndy = dfdy(unitNormal);
    float normalCrease = clamp(0.5 * (dot(dndx, dndx) + dot(dndy, dndy)), 0.0, 2.0);
    float widthScale = clamp(thickness / 1.5, 0.5, 2.0);
    float depthStart = max(uniforms.inkOutline.y, 1e-4);
    float normalStart = max(1.0 - uniforms.inkOutline.z, 1e-4);
    float depthEdge = smoothstep(depthStart, depthStart * 2.0, depthDelta * widthScale);
    float normalEdge = smoothstep(normalStart, normalStart * 2.0, normalCrease * widthScale);
    float edge = max(depthEdge, normalEdge) * (1.0 - smoothstep(0.35, 0.9, fogFactor));

    return mix(flatColour, half3(uniforms.inkColour.rgb), half(edge * 0.92));
}

half4 map3dLit(half3 base, half3 glow, half4 mirrored, float3 normal, float3 world, float sunSeen, constant Map3DUniforms &uniforms,
               bool soft = false, float kept = 1.0, bool skyline = false) {
    half3 light;
    if (soft) {
        half sun = half(max(dot(normal, uniforms.sunDirection.xyz), 0.0) * (1.0 - (1.0 - sunSeen) * 0.55));
        // By day 0.05 more, so the sunlit ground at 14:00 is its own colour
        // (#ECEEF6), back to 0.80 as the city's lights come on.
        half sky = half(0.85 - 0.05 * uniforms.shade.y);
        light = half3(sky + 0.02h * half(max(normal.y, 0.0)) + 0.15h * sun) * mix(half3(0.94h, 0.96h, 1.0h), half3(1.0h, 0.99h, 0.97h), sun);
        light *= half3((uniforms.ambientSky.rgb + uniforms.sunColor.rgb * 0.5) / float3(0.925, 0.871, 0.806));
        float dimmed = mix(nightDim, nightDimSnow, uniforms.surface.w * smoothstep(0.35, 0.8, normal.y));
        light *= half(mix(1.0, mix(dimmed, 1.0, kept), map3dNightFall(uniforms.shade.y)));
    } else {
        half sun = half(max(dot(normal, uniforms.sunDirection.xyz), 0.0) * sunSeen);
        half3 ambient = half3(mix(uniforms.ambientGround.rgb, uniforms.ambientSky.rgb, normal.y * 0.5 + 0.5));
        light = ambient + half3(uniforms.sunColor.rgb) * sun;
    }
    half3 lit = mix(base * light, mirrored.rgb, mirrored.a);
    // Decision 1083: smooth global colour temperature by sun elevation; kept
    // tracks and trains relax the grade so rails and stock remain legible.
    lit *= half3(mix(uniforms.colourGrade.rgb, float3(1.0), kept * keptGradeMix));
    float far = distance(world, uniforms.eye.xyz);
    float fog = smoothstep(uniforms.fog.x, uniforms.fog.y, far);
    // Decision 349: and the haze on the ground on the way.
    float3 way = (world - uniforms.eye.xyz) / max(far, 1e-3);
    fog = 1.0 - (1.0 - fog) * (1.0 - map3dHaze(uniforms.eye.y, way, far, uniforms.fog.z, uniforms.fog.w));
    // Decision 1651 (YEO-1): smooth low-elevation horizon fade so distant
    // buildings, terrain and bridges dissolve seamlessly into sky horizon.
    fog = 1.0 - (1.0 - fog) * (1.0 - map3dHorizonFade(far, uniforms.fog.x, uniforms.fog.y, way.y));
    // Decision 1909 (YEO-1): and at the edge of the ground that is built.
    fog = 1.0 - (1.0 - fog) * (1.0 - map3dEdgeFade(world, far, way.y, uniforms));
    // Decision 2357: but a landmark of the skyline shows past both.
    if (skyline) { fog = map3dSkylineFog(fog, far, way.y, uniforms.shade.w); }
    float3 gradedFog = uniforms.fogColor.rgb * mix(float3(1.0), uniforms.colourGrade.rgb, fogGradeMix);
    float horizonMatch = smoothstep(horizonFadeTail.x, horizonFadeTail.y, fog);
    // Decision 2259: and toward a low sun the fog glows as the sky there.
    half3 fogTint = half3(mix(gradedFog, uniforms.fogColor.rgb, horizonMatch)
                          + map3dSunScatter(way, float2(uniforms.zenith.w, uniforms.glint.w)));
    half fogged = half(fog);
    half glowKeep = (1.0h - fogged * 0.7h) * half(1.0 - smoothstep(horizonFadeTail.z, horizonFadeTail.w, fog));
    half3 finished = map3dFinish(mix(lit, fogTint, fogged) + glow * glowKeep);
    return half4(map3dApplyIsometricInk(finished, world, normal, fog, uniforms), 1.0h);
}

// Decision 356: glass and water mirror the sky, the sun and at night the
// city's lights, as Map3DReflection works it out (Web/CityView's
// materials.js and reflections.js, MIT; the reference street scene's
// display glass). Per surface layer, how much its glass mirrors and
// whether it is a shop's display glass (Map3DReflection.glass).
constant float2 glassMirror[32] = {
    {0, 0}, {0, 0}, {0, 0}, {0, 0}, {0, 0}, {0, 0}, {0.7, 0}, {0.7, 0},
    {0.8, 1}, {0, 0}, {0.7, 0}, {1, 0}, {0, 0}, {0.8, 1}, {0.8, 1}, {0.8, 1},
    {0.8, 1}, {0.5, 0}, {0, 0}, {0, 0}, {0, 0}, {0, 0}, {0, 0}, {0, 0},
    {0.6, 0}, {0.6, 0}, {1, 0}, {0.6, 0}, {0.5, 0}, {0, 0}, {0, 0}, {0, 0},
};

// What a mirror sees toward `way`: the sky from the horizon (the fog's
// colour) to the zenith, or below the horizon the street, darker.
static half3 map3dSeen(float3 way, constant Map3DUniforms &uniforms) {
    if (way.y >= 0.0) { return half3(mix(uniforms.fogColor.rgb, uniforms.zenith.rgb, sqrt(way.y))); }
    return half3(uniforms.fogColor.rgb * (1.0 - 0.45 * smoothstep(0.0, 0.4, -way.y)));
}

// The water's slope along x and z: four crossing waves (materials.js's
// `ripple`), each worked out, bent a little, and gone where it comes to
// less than a few pixels.
// Each wave: which way it runs, radians a metre and height; its speed and
// phase.
constant float4 rippleWaves[4] = {{0.92, 0.39, 1.1, 0.3}, {-0.45, 0.89, 1.6, 0.28}, {0.2, -0.98, 2.7, 0.22}, {-0.8, -0.6, 4.3, 0.14}};
constant float2 rippleRuns[4] = {{1.1, 0.0}, {-1.4, 1.3}, {1.9, 4.0}, {-2.6, 0.0}};

// Decision 1233: `p` is the wrapped place (Map3DVertexOut.wrapped), a
// small number anywhere on the map: 300 km out a wave's phase, 4.3 radians
// a metre, held to an eighth of a radian and the water was striped. Each
// wave and the bend run a whole number of times in patternWrap metres (its
// radians a metre to the nearest rippleStep, under a thousandth off), so
// the water is the same whichever repeat the eye is in.
static float2 map3dRipple(float2 p, float t, float footprint) {
    float rippleStep = 2.0 * M_PI_F / patternWrap;
    float bend = round(0.11 / rippleStep) * rippleStep;
    float2 bent = p + 2.0 * float2(sin(p.y * bend + t * 0.03), sin(p.x * bend - t * 0.03 + 9.0));
    float2 slope = float2(0.0);
    for (int i = 0; i < 4; i++) {
        float4 w = rippleWaves[i];
        float kept = 1.0 - smoothstep(0.2, 0.5, footprint * w.z / (2.0 * M_PI_F));
        float2 runs = round(w.xy * w.z / rippleStep) * rippleStep;
        slope += w.xy * (w.w * w.z * cos(dot(runs, bent) + rippleRuns[i].x * t + rippleRuns[i].y) * kept);
    }
    return slope * 0.045;
}

// Decision 2259: the water by how near the shore it is (a water vertex's u:
// 1 on the shoreline, 0 at sea and on water nobody marked, which stays as it
// was), as Map3DWaterAtmosphereOptical holds the same numbers. How deep it
// is taken to be out at sea, in metres, and the share of the light a metre
// takes; the shallows' colour, and how far the shoreline turns to it, how
// much flatter its ripples lie and how much less of the sky it mirrors.
constant float waterUnmarked = 0.001;
constant float2 waterDepth = {12.0, 0.16};
constant float3 waterShallow = {0.651, 0.918, 0.859};
constant float3 waterShallowShares = {0.85, 0.45, 0.40};
// The foam: from which proximity it lies, the metres the proximity falls to
// 1 / e in, how far off the shore the line comes in to and how much farther
// it draws back; half its width, its strength, a breath's seconds and the
// strength left when drawn back; from how far off it fades and is gone; the
// night's share; its colour. Then two long waves along the shore (which way,
// radians a metre, phase), and how far they put the breath out of step
// (radians) and the line out of true (metres).
constant float4 foamShore = {0.55, 80.0, 4.5, 5.5};
constant float4 foamLine = {2.2, 0.72, 5.0, 0.45};
constant float2 foamFar = {180.0, 650.0};
constant float foamNight = 0.70;
constant float3 foamColour = {0.965, 0.985, 0.980};
constant float4 foamWaves[2] = {{0.83, 0.56, 0.045, 0.0}, {-0.48, 0.88, 0.13, 2.1}};
constant float2 foamWander = {1.2, 0.8};

// How much of the shallows shows: what comes back up through the water,
// less what is left of it at the deepest.
static inline float map3dShallowShare(float proximity) {
    float least = exp(-waterDepth.x * waterDepth.y);
    return (exp(-waterDepth.x * (1.0 - saturate(proximity)) * waterDepth.y) - least) / (1.0 - least);
}

// How much of the foam's white covers the water at `p` (the wrapped place,
// as map3dRipple's), `far` metres from the eye.
static inline float map3dShoreFoam(float proximity, float2 p, float t, float far, constant Map3DUniforms &uniforms) {
    if (proximity <= foamShore.x) { return 0.0; }
    float seen = (1.0 - smoothstep(foamFar.x, foamFar.y, far)) * (1.0 - foamNight * map3dNightFall(uniforms.shade.y))
        * (1.0 - saturate(uniforms.clayOverview.x));
    if (seen <= 0.0) { return 0.0; }
    float step = 2.0 * M_PI_F / patternWrap;
    float2 wander;
    for (int i = 0; i < 2; i++) {
        float4 w = foamWaves[i];
        wander[i] = sin(dot(round(w.xy * w.z / step) * step, p) + w.w);
    }
    // The proximity taken back to metres off the shore.
    float metres = -foamShore.y * log(min(proximity, 1.0));
    float breath = 0.5 + 0.5 * sin(2.0 * M_PI_F * t / foamLine.z + wander.x * foamWander.x);
    float off = (metres - foamShore.z - foamShore.w * breath - foamWander.y * wander.y) / foamLine.x;
    return foamLine.y * exp(-off * off) * (1.0 - (1.0 - foamLine.w) * breath) * (0.8 + 0.2 * wander.x * wander.y)
        * smoothstep(foamShore.x, 1.0, proximity) * seen;
}

// Decision 450 (Map3DReflection): a train's glass's share of the window
// Fresnel; a stainless body's mirror at head on, more toward the edge, and
// how much its own colour tints what it mirrors; its sheen's two lobes
// (power, strength); how much less a lit pane mirrors at night.
constant float4 trainMaterial = {0.9, 0.22, 0.4, 1.2};
constant float4 steelSheen = {40.0, 0.25, 6.0, 0.05};
constant float trainLitGlass = 0.85;

// Decision 370: a thin line at every whole `step` of `t`, about a pixel
// wide however far away (the model look's window grid).
static float map3dGridLine(float t, float step) {
    float x = t / step, w = fwidth(x), d = abs(fract(x - 0.5) - 0.5);
    return 1.0 - smoothstep(0.0, max(w * 1.2, 1e-4), d - w * 0.15);
}

// Decision 370: the street lights on the roads (Map3DVertex.road), as
// strong as the city's lights are on, from when the sky's brightness falls
// below roadLampSky.y to full below roadLampSky.x; and the lit windows in
// the icon's warm yellow #FFC86B.
constant float roadLamp = 0.5;
// Decision 721: the street lights light the road in pools, not evenly: a
// pool somewhere in every 24 m square of the scene, roadPool.x of the
// light between them and roadPool.y more at a pool's middle, falling off
// as exp(-d² / roadPool.z) of the metres from it.
constant float3 roadPool = {0.08, 1.6, 28.0};
constant float roadPoolCell = 24.0;
// Decision 2364: less exp(-12² / roadPool.z), so a pool ends 12 m (half a
// square) from its lamp, and a lamp no nearer than that adds nothing.
constant float roadPoolCut = 0.005842;
// Decision 1299: blend narrow road markings back into road asphalt between
// 0.15 and 0.45 m/px so distant crosswalks and centre lines do not shimmer.
constant float2 roadMarkFadeRange = {0.15, 0.45};
constant float3 roadMarkFadeAsphalt = {0.607843, 0.603922, 0.647059};
// Decision 721: more rooms lit after dark, and brighter: the share of lit
// windows times nightWindowsMore.x, their light times nightWindowsMore.y;
// the landmarks' bays lit where their hash passes nightBays.
constant float2 nightWindowsMore = {1.7, 1.35};
constant float nightBays = 0.42;
// Decision 1114: a landmark's lit window within its bay (u, v from the
// bay's corner, 0–1): a mullion's frame at each side and the floor's
// spandrel below it, as the bay's day grid lines draw them.
constant float4 landmarkPane = {0.1, 0.26, 0.9, 0.9};
constant float2 roadLampSky = {0.50, 0.70};
constant float3 windowWarm = {1.0, 0.784, 0.420};
// Decision 645 (D6): from where a pixel spans this much of a bay (fwidth)
// to this much the night windows turn to their face's share of lit rooms,
// and how bright that share shows (above a near window's 0.825 average, as
// a lone lit pixel reads brighter than its share); tools/map3d-preview
// draws the same. The handover is tw3d-reference-clean's buildFarLod
// (js/buildings.js, slop-newyork, MIT, Copyright (c) 2026 Mr.doob):
// `far = smoothstep(0.25, 0.7, max(fwidth(cell)))`, the grid's mean.
constant float3 nightWindowsFar = {0.25, 0.7, 1.4};

// Decision 721: how much of the street lights' light reaches `at` on a
// road. Map3D phone performance, step 5 (2026-12-03): exp falls as the
// distance grows, so the brightest pool is the nearest lamp's: the squared
// distances, their least, and one exp. Decision 2364: of the four squares
// nearest `at`, not the nine round it: a lamp in any other is half a square
// or more away, where its pool has ended (roadPoolCut).
float map3dRoadPool(float2 at) {
    float2 g = at / roadPoolCell, cell = floor(g - 0.5);
    float nearest = 1.0e30;
    for (int i = 0; i <= 1; i++) {
        for (int j = 0; j <= 1; j++) {
            float2 c = cell + float2(float(i), float(j));
            // Decision 1233: `at` is the wrapped place; the square's own
            // number within a repeat (312 of 24 m) says where its pool is.
            float2 own = map3dWrappedCell(c, patternWrap / roadPoolCell);
            float2 off = g - (c + float2(hash12(own + 3.1), hash12(own + 7.7)));
            nearest = min(nearest, dot(off, off));
        }
    }
    return roadPool.x + roadPool.y * max(exp(-nearest * (roadPoolCell * roadPoolCell) / roadPool.z) - roadPoolCut, 0.0);
}

// FP16 (2026-12-03): the face's colour, its own light and what it mirrors
// in half precision; where it is, the textures' coordinates, the hashes,
// the sun's shadow and the glints' sharp lobes (pow up to 1400) in float.
// Four taps of anisotropy, not eight: the city's walls at the map's
// camera angles are not steep enough to need more.
struct Map3DNightWindowSample {
    half3 glow;
    float2 paneRoom;
    float on;
};

// Decision 1211: quantize face/floor seeds to integers with floor(x + 0.5) to
// eliminate mobile GPU interpolation shimmer, and group office curtain glass
// (surface == 11u) into 2-bay suites with floor slab dark bands, ceiling light
// gradient and blind/curtain variation while keeping fwidth averaging afar.
static inline Map3DNightWindowSample map3dNightWindow(uint surface, float2 surfaceAt, float3 normal, float plane,
                                                      float bright, float texelAlpha, float2 rule, float distant,
                                                      float lights, float windowGlowStrength) {
    Map3DNightWindowSample result = { half3(0.0h), float2(0.0), 0.0 };
    float2 face = floor(float2(floor(plane / 4.0), dot(floor(normal * 4.0 + 0.5), float3(1.0, 17.0, 289.0))) + 0.5);
    float2 faceSeed = floor(fract(face * float2(0.1373, 0.2719)) * 512.0 + 0.5);
    float floorIndex = floor(surfaceAt.y);
    float floorSeed = floor(floorIndex + faceSeed.y + 0.5);
    bool isOffice = (surface == 11u);
    result.paneRoom = floor(surfaceAt) + faceSeed;
    if (lights > 0.0 && rule.x > 0.0) {
        float2 room = isOffice ? float2(floor(surfaceAt.x * 0.5) + faceSeed.x, floorSeed) : result.paneRoom;
        float glass = (1.0 - texelAlpha) * step(bright, rule.y);
        float busy = mix(0.5, 1.6, hash12(face * 0.37 + 11.0)) * nightWindowsMore.x;
        if (isOffice) {
            busy *= mix(0.75, 1.30, hash12(float2(floorSeed, face.x) + 17.3));
        }
        float rate = clamp(rule.x * busy, 0.0, 0.95);
        float roomLit = step(1.0 - rate, hash12(room + 23.0));
        float on = roomLit * glass;
        result.on = on;
        // Decision 645 (D6): a bay under about two pixels (far out) shows the face's
        // share of lit windows, its glass as the mipmap averages it.
        float average = rate * (1.0 - texelAlpha) * nightWindowsFar.z;
        float nearTone = mix(0.55, 1.1, hash12(room + 1.3));
        if (isOffice) {
            float v = fract(surfaceAt.y);
            float slabBand = smoothstep(0.08, 0.20, v) * (1.0 - smoothstep(0.86, 0.95, v));
            float ceilingBand = mix(0.78, 1.18, smoothstep(0.30, 0.82, v));
            float baySeed = floor(surfaceAt.x) + faceSeed.x;
            float curtain = hash12(float2(baySeed, floorSeed) + 41.7);
            float curtainShade = curtain > 0.55 ? mix(0.55, 1.0, smoothstep(0.32, 0.56, 1.0 - v)) : 1.0;
            nearTone *= slabBand * ceilingBand * curtainShade;
        }
        result.glow += half3(windowWarm * (mix(nearTone * on, average, distant) * lights * nightWindowsMore.y));
        // Decision 617: a lit room's light on the wall round its window, strongest at
        // the room's middle (Map3DGlow.windowGlow in shade.z; 0 when glows are off).
        float2 fromMiddle = fract(surfaceAt) - 0.5;
        result.glow += half3(windowWarm * (windowGlowStrength * roomLit * (1.0 - glass) * lights * exp(-7.0 * dot(fromMiddle, fromMiddle))));
    }
    return result;
}

// Decision 1285: a face under rain or fresh snow, as Map3DWetSurface holds
// the same numbers. How much darker a wet smooth face and a wet porous one
// are; how much deeper in colour a wet porous one; the share of the wet a
// wall takes; the sheen's Fresnel head on and how much of a mirror a wet
// smooth face is at the edge of sight; the share of the day's darkening
// left after dark. Fresh snow's colour, and how much of it the open ground
// and the roofs, a platform's paving, a road and the track's bed hold. A
// rail's top (Map3DPalette.railTop), known by its colour.
constant float2 wetDarkening = {0.34, 0.24};
constant float wetSaturation = 0.12;
constant float wetWall = 0.35;
constant float2 wetSheen = {0.03, 0.55};
constant float wetNight = 0.5;
constant float3 snowColour = {0.929412, 0.949020, 0.972549};
constant float4 snowHeld = {0.85, 0.6, 0.45, 0.25};
constant float3 railTop = {0.788235, 0.807843, 0.831373};

struct Map3DWeathered {
    half3 base;
    half4 mirrored;
};

// Decision 1285: `base` and what it mirrors as the weather leaves them
// (`surface`: how wet, how much snow). Smooth faces (asphalt, a platform's
// paving, concrete, roofs, sheet metal, a slab track's bed, a rail's top)
// darken and, with `sheen`, mirror a little of the sky toward the edge of
// sight; porous ones (ballast, grass, soil, a tree's crown) only darken and
// deepen, with no sheen. Glass, water, lamps and trains (`lit`) are left as
// they are. Nothing under a roof (map3dOpenSky), and less on a wall than on
// what faces up. After dark what the night keeps lit (`kept`, decision 721:
// the player's track bed) is not darkened at all, and the rest by half, so
// the line is no harder to see in the rain than on a dry night. Snow lies
// on what faces up, least on the track's bed and none on the rails.
static inline Map3DWeathered map3dWeathered(half3 base, half4 mirrored, float layer, float lit, float kept, float3 normal, float3 world,
                                            float3 toEye, constant Map3DUniforms &uniforms, depth2d<float> sunShadow,
                                            bool enableSunShadow, bool sheen) {
    Map3DWeathered weathered = { base, mirrored };
    float wetness = uniforms.surface.x, snowCover = uniforms.surface.y;
    if (wetness + snowCover <= 0.0 || lit > 0.5) { return weathered; }
    float glossy = 0.0, held = snowHeld.x;
    if (layer >= 0.0) {
        uint surface = uint(layer + 0.5) % 64u;
        if (surface == 1u || surface == 3u || surface == 4u || surface == 12u || surface == 22u || surface == 23u) { glossy = 1.0; }
        held = surface == 2u ? snowHeld.w : (surface == 22u || surface == 23u) ? snowHeld.z : surface == 1u ? snowHeld.y : snowHeld.x;
    } else if (layer < -10.5 && layer > -11.5) {
        glossy = 1.0;
        held = snowHeld.z;
    } else if (layer < -20.5 && layer > -21.5) {
        glossy = 1.0;
        held = snowHeld.z;
    } else if (layer < -19.5 && layer > -20.5) {
        glossy = 1.0;
        held = snowHeld.w;
    } else if (layer < -7.5 && layer > -9.5) {
        glossy = 1.0;
    } else if (layer < -3.5 && layer > -4.5) {
        held = snowHeld.z;
    } else if (layer < -0.5 && layer > -1.5) {
        float3 off = abs(float3(base) - railTop);
        if (max(off.x, max(off.y, off.z)) < 0.012) {
            // The rails are the line: as the night keeps its bed lit, wet
            // rails are no darker after dark than dry ones.
            glossy = 1.0;
            held = 0.0;
            kept = 1.0;
        }
    } else {
        return weathered;
    }
    float reached = map3dOpenSky(world, uniforms, sunShadow, enableSunShadow);
    if (reached <= 0.0) { return weathered; }
    float night = map3dNightFall(uniforms.shade.y);
    float3 colour = float3(base);
    float wet = wetness * reached * smoothstep(-0.2, 0.0, normal.y) * mix(wetWall, 1.0, smoothstep(0.25, 0.8, normal.y));
    if (wet > 0.0) {
        float darkening = mix(wetDarkening.y, wetDarkening.x, glossy) * wet * (1.0 - kept * night) * mix(1.0, wetNight, night);
        float grey = dot(colour, float3(0.2126, 0.7152, 0.0722));
        colour = mix(float3(grey), colour, 1.0 + wetSaturation * wet * (1.0 - glossy)) * (1.0 - darkening);
        if (sheen && glossy > 0.0 && normal.y > 0.5 && uniforms.mirror.x > 0.0) {
            float away = 1.0 - max(dot(toEye, normal), 0.0);
            float share = (wetSheen.x + (1.0 - wetSheen.x) * away * away * away * away * away) * wetSheen.y * wet * uniforms.mirror.x;
            if (share > float(weathered.mirrored.a)) {
                weathered.mirrored = half4(map3dSeen(reflect(-toEye, normal), uniforms), half(share));
            }
        }
    }
    float snow = snowCover * reached * held * smoothstep(0.35, 0.8, normal.y);
    weathered.base = half3(mix(max(colour, float3(0.0)), snowColour, snow));
    return weathered;
}

// Decision 1651 (YEO-4): Architectural Clay / Transit Overview mode constants
// matching Map3DClayOverviewConfig in GamePresentation. Change both together.
constant float2 clayBuildingLuma = {0.62, 0.98};
constant float2 clayGroundLuma = {0.76, 0.96};
constant float2 clayRoadLuma = {0.56, 0.78};
constant float3 clayDamping = {0.75, 0.55, 0.045};
// Preserved plain palette colours: canopy, platformEdge, player, playerRoof,
// playerRim, railTop, rail, bridge, crossingHatch.
constant float3 clayPreservedPlain[9] = {
    {0.184314, 0.427451, 0.709804},
    {0.949020, 0.788235, 0.298039},
    {1.000000, 0.784314, 0.419608},
    {1.000000, 0.886275, 0.650980},
    {0.149020, 0.219608, 0.360784},
    {0.788235, 0.807843, 0.831373},
    {0.431373, 0.450980, 0.474510},
    {0.556863, 0.611765, 0.658824},
    {0.803922, 0.627451, 0.098039},
};

struct Map3DClayShaded {
    half3 base;
    half3 glow;
    half4 mirrored;
};

static inline bool map3dClayMatches(float3 c, float3 target) {
    float3 d = abs(c - target);
    return max(d.x, max(d.y, d.z)) <= clayDamping.z;
}

// Returns 0 = preserved (trains, tracks, stations, water), 1 = ground,
// 2 = road, 3 = building/prop.
static inline int map3dClaySurfaceKind(float layer, float lit, float3 vertexColor, float normalY) {
    if (lit > 0.5 || (layer < -12.5 && layer > -17.5)) { return 0; }
    if (layer < -2.5 && layer > -4.5) { return 0; }
    if ((layer < -1.5 && layer > -2.5) || (layer < -19.5 && layer > -20.5)) { return 0; }
    if (layer >= 0.0) {
        uint surface = uint(layer + 0.5) % 64u;
        if (surface == 1u || surface == 2u) { return 0; }
        if (surface == 12u && map3dClayMatches(vertexColor, clayPreservedPlain[0])) { return 0; }
        if (surface == 0u) { return 1; }
        if (surface == 22u || surface == 23u) { return 2; }
        return 3;
    }
    if ((layer < -10.5 && layer > -11.5) || (layer < -20.5 && layer > -21.5)) { return 2; }
    if (layer > -1.5 && layer < -0.5) {
        for (int i = 0; i < 9; i++) {
            if (map3dClayMatches(vertexColor, clayPreservedPlain[i])) { return 0; }
        }
        return abs(normalY) > 0.7 ? 1 : 3;
    }
    return 3;
}

static inline Map3DClayShaded map3dApplyClayOverview(half3 base, half3 glow, half4 mirrored,
                                                     float layer, float lit, half3 vertexColor, float normalY,
                                                     constant Map3DUniforms &uniforms) {
    Map3DClayShaded result = { base, glow, mirrored };
    float strength = uniforms.clayOverview.x;
    if (strength <= 0.0) { return result; }
    int kind = map3dClaySurfaceKind(layer, lit, float3(vertexColor), normalY);
    if (kind == 0) { return result; }
    float2 range = (kind == 1) ? clayGroundLuma : (kind == 2 ? clayRoadLuma : clayBuildingLuma);
    float luma = clamp(dot(float3(base), float3(0.2126, 0.7152, 0.0722)), 0.0, 1.0);
    float clayLuma = mix(range.x, range.y, luma);
    half3 clayColour = half3(uniforms.clayOverview.yzw * clayLuma);
    half w = half(strength);
    result.base = mix(base, clayColour, w);
    result.mirrored.a *= half(1.0 - strength * clayDamping.x);
    result.glow *= half(1.0 - strength * clayDamping.y);
    return result;
}

// Decision 1966: the rhythm of the track running past under the cab, as
// Map3DSpeedSense holds the same numbers: every how many metres a sleeper,
// a slab's joint and a tunnel's ring come; how much lighter and darker they
// make it; from how far off they fade; the marks a face with no texture
// carries as its u (its v the metres along the track) and the whole repeats
// a tunnel's painted wall adds to its own; the shares of each harmonic, a
// sleeper's soft band and a joint's thin line.
constant float3 trackBeatPeriods = {0.6, 5.0, 6.0};
constant float trackBeatStrength = 0.08;
constant float2 trackBeatFade = {18.0, 45.0};
constant float2 trackBeatMarks = {1029.0, 1030.0};
constant float trackBeatWall = 1024.0;
constant float2 trackShutterHolds = {0.45, 0.667};
constant float4 sleeperHarmonics = {0.8, 0.2, 0.0, 0.0};
constant float4 jointHarmonics = {0.34, 0.28, 0.22, 0.16};

// How much of a wave is left when `cycles` of it run past while the shutter
// is open: sinc, what a box that long leaves of it; and nothing from where a
// 60 Hz screen's own frames would show it running backwards.
static inline float map3dShutter(float cycles) {
    float u = abs(cycles);
    float sinc = u < 1e-4 ? 1.0 : sin(M_PI_F * u) / (M_PI_F * u);
    return sinc * (1.0 - smoothstep(trackShutterHolds.x, trackShutterHolds.y, u));
}

// Decision 2326 (Map3DStreetLight): a wet road by night. How high over the
// road a mirrored lamp hangs, how far from its foot its picture may lie, and
// the square of the picture's length across the line of sight beside along
// it; the picture's spread, its strength and the share of it seen from
// straight above; how much a wet lamp pool's own middle brightens. Under
// snow: how much of the pools' light lies evenly between them, and that
// light; how much of a pool's light the snow scatters in its own white.
constant float3 glintLamp = {8.0, 20.0, 0.15};
constant float3 lampGlint = {7.0, 2.4, 0.3};
constant float poolGlint = 0.9;
constant float2 snowPool = {0.6, 0.33};
constant float snowLampScatter = 0.8;

// How much of a lamp's picture a wet road shows, seen at `cosine` of the
// angle from straight on.
static inline float map3dLampGlint(float mirror, float cosine) {
    float away = 1.0 - saturate(cosine);
    return mirror * (lampGlint.z + (1.0 - lampGlint.z) * away * away);
}

// map3dRoadPool (x) and the same lamps' pictures in the wet road (y), long
// toward the eye: the pictures lie where the line of sight, mirrored in the
// road, comes to a lamp's height. The nine squares, round half way there, are
// hashed once for both.
static float2 map3dWetRoadPool(float2 at, float3 toEye) {
    float level = max(length(toEye.xz), 1e-4);
    float2 way = -toEye.xz / level;
    float reach = min(glintLamp.x * level / max(toEye.y, 0.05), glintLamp.y) / roadPoolCell;
    float2 g = at / roadPoolCell, cell = floor(g + way * (reach * 0.5));
    float nearest = 1.0e30, seen = 1.0e30;
    for (int i = -1; i <= 1; i++) {
        for (int j = -1; j <= 1; j++) {
            float2 c = cell + float2(float(i), float(j));
            float2 own = map3dWrappedCell(c, patternWrap / roadPoolCell);
            float2 off = g - (c + float2(hash12(own + 3.1), hash12(own + 7.7)));
            nearest = min(nearest, dot(off, off));
            float along = dot(off, way) + reach, across = off.x * way.y - off.y * way.x;
            seen = min(seen, along * along * glintLamp.z + across * across);
        }
    }
    float2 metres = float2(nearest, seen) * (roadPoolCell * roadPoolCell);
    return float2(roadPool.x + roadPool.y * max(exp(-metres.x / roadPool.z) - roadPoolCut, 0.0), lampGlint.y * exp(-metres.y / lampGlint.x));
}

// Decision 2419: how much of a road's face at `world` fresh snow covers, as
// map3dWeathered lays it: none under a bridge.
static inline float map3dRoadSnow(float3 world, float3 normal, constant Map3DUniforms &uniforms, depth2d<float> sunShadow, bool enableSunShadow) {
    if (uniforms.surface.y <= 0.0) { return 0.0; }
    return uniforms.surface.y * map3dOpenSky(world, uniforms, sunShadow, enableSunShadow) * snowHeld.z * smoothstep(0.35, 0.8, normal.y);
}

// The street lights' light on a road's face of colour `base`: in pools; on
// a wet road (`mirrors`: reflections are drawn) the lamps' pictures in it
// too, in the lamps' colour and not the road's; under snow spread evenly,
// on the snow's own colour as far as it lies on the road here (decision
// 2419: `snow`, map3dRoadSnow; the asphalt's under it before).
static inline half3 map3dRoadLight(half3 base, half3 streetLight, float2 at, float3 toEye, float overhead, bool mirrors, float snow,
                                   constant Map3DUniforms &uniforms) {
    base = mix(base, half3(snowColour), half(snow));
    if (mirrors && uniforms.streetLamp.w > 0.0 && uniforms.shade.y > 0.0) {
        float2 pool = map3dWetRoadPool(at, toEye);
        return streetLight * (base * half(pool.x * overhead) + half(pool.y * map3dLampGlint(uniforms.streetLamp.w, toEye.y) * overhead));
    }
    float pool = mix(map3dRoadPool(at), snowPool.y, uniforms.surface.y * snowPool.x);
    return base * streetLight * half(pool * overhead);
}

// Decision 1966: how bright the track is here for its rhythm (x), and how
// much of the ballast texture's own detail the shutter leaves (y): 1 and 1
// on anything else. `at` where it falls in its texture and `foot` how far a
// pixel reaches there: each wave goes before a pixel holds a whole one, so
// it never crawls far off.
static inline float2 map3dTrackBeat(float layer, float2 at, float2 foot, float normalY, float3 world, constant Map3DUniforms &uniforms) {
    float period = 0.0, turns = 0.0, footprint = 0.0;
    bool sleepers = layer > 1.5 && layer < 2.5;
    if (sleepers) {
        if (normalY < 0.7) { return float2(1.0); }
        // Four sleepers to a repeat of the texture, the first's middle half
        // a sleeper's way in.
        period = trackBeatPeriods.x;
        turns = at.y * 4.0 - 0.5;
        footprint = foot.y * 4.0;
    } else if ((layer > -1.5 && layer < -0.5) || (layer < -19.5 && layer > -20.5)) {
        if (abs(at.x - trackBeatMarks.x) < 0.01) {
            period = trackBeatPeriods.y;
        } else if (abs(at.x - trackBeatMarks.y) < 0.01) {
            period = trackBeatPeriods.z;
        } else {
            return float2(1.0);
        }
        turns = at.y / period;
        footprint = foot.y / period;
    } else if (layer > 2.5 && layer < 3.5 && at.x > trackBeatWall * 0.5 && abs(normalY) < 0.7) {
        period = trackBeatPeriods.z;
        turns = at.x;
        footprint = foot.x;
    } else {
        return float2(1.0);
    }
    float cycles = uniforms.trackSpeed.x * uniforms.trackSpeed.y / period;
    float grain = sleepers ? mix(1.0, max(map3dShutter(cycles), 0.0), uniforms.trackSpeed.z) : 1.0;
    float fade = 1.0 - smoothstep(trackBeatFade.x, trackBeatFade.y, distance(world, uniforms.eye.xyz));
    if (fade <= 0.0) { return float2(1.0, grain); }
    turns -= floor(turns);
    float4 harmonics = sleepers ? sleeperHarmonics : jointHarmonics;
    float wave = 0.0;
    for (int i = 0; i < 4; i++) {
        float n = float(i + 1);
        wave += harmonics[i] * cos(2.0 * M_PI_F * n * turns) * map3dShutter(n * cycles) * (1.0 - smoothstep(0.25, 0.75, n * footprint));
    }
    // A sleeper is lighter than its ballast, a joint darker than its slab.
    float delta = (sleepers ? wave : -wave) * trackBeatStrength * (1.0 + uniforms.trackSpeed.w) * uniforms.trackSpeed.z * fade;
    return float2(1.0 + delta, grain);
}

// FP16 (2026-12-03): the face's colour, its own light and what it mirrors
// in half precision; where it is, the textures' coordinates, the hashes,
// the sun's shadow and the glints' sharp lobes (pow up to 1400) in float.
// Four taps of anisotropy, not eight: the city's walls at the map's
// camera angles are not steep enough to need more.
static inline half4 map3dShadeCore(Map3DVertexOut in, constant Map3DUniforms &uniforms, texture2d_array<half> surfaces,
                                   depth2d<float> sunShadow, bool enableSunShadow, bool shadowSingleTap,
                                   bool enableReflections, bool enableDetailTex, bool enableSurfaceArray) {
    // Decision 2365: a mountain's light and air are in its colour already
    // (Map3DHorizonRings.vertices): only the picture's finish and the ink.
    if (map3dIsMountain(in.lit)) {
        return half4(map3dApplyIsometricInk(map3dFinish(in.color), in.world, in.normal, mountainInkFog, uniforms), 1.0h);
    }
    // Decision 2357: lit as any building is, but for the fog.
    bool skyline = map3dIsSkyline(in.lit);
    in.lit = max(in.lit, 0.0);
    constexpr sampler repeating(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(4));
    half3 base = in.color;
    // Decision 229 續: light of its own at night, added after the fog.
    half3 glow = half3(0.0h);
    float lights = uniforms.shade.y;
    if ((in.layer < -1.5 && in.layer > -2.5) || (in.layer < -14.5 && in.layer > -15.5)) {
        glow = base * 1.3 * lights;
    }
    // Decision 1299: compute pixel footprint in uniform control flow before
    // per-layer branches so road-marking anti-shimmer fade never evaluates
    // derivatives under divergent branching.
    float roadPixelMetres = max(length(dfdx(in.wrapped)), length(dfdy(in.wrapped)));
    float roadMarkFade = smoothstep(roadMarkFadeRange.x, roadMarkFadeRange.y, roadPixelMetres);
    half3 streetLight = half3(0.0h);
    bool mirrors = enableReflections && uniforms.mirror.x > 0.0;
    float3 toEye = normalize(uniforms.eye.xyz - in.world);
    if (enableSurfaceArray) {
        float sky = dot(uniforms.ambientSky.rgb, float3(0.2126, 0.7152, 0.0722));
        streetLight = half3(uniforms.streetLamp.rgb * roadLamp * lights * (1.0 - smoothstep(roadLampSky.x, roadLampSky.y, sky)));
        bool isPlainRoad = in.layer < -10.5 && in.layer > -11.5;
        bool isRoadMarking = in.layer < -20.5 && in.layer > -21.5;
        if (isPlainRoad || isRoadMarking) {
            if (isRoadMarking) {
                base = mix(base, half3(roadMarkFadeAsphalt), half(roadMarkFade));
            }
            float overhead = lights > 0.0 ? map3dRoadPoolOverhead(in.world, uniforms, sunShadow, enableSunShadow) : 1.0;
            glow += map3dRoadLight(base, streetLight, in.wrapped, toEye, overhead, mirrors,
                                   map3dRoadSnow(in.world, normalize(in.normal), uniforms, sunShadow, enableSunShadow), uniforms);
        }
    }
    // Decision 1966: the track's rhythm, before the night's light is laid on
    // its colour. The derivatives are taken here, under the uniforms alone.
    float trackGrain = 1.0;
    if (enableSurfaceArray && uniforms.trackSpeed.z > 0.0) {
        float2 beat = map3dTrackBeat(in.layer, in.surfaceAt, fwidth(in.surfaceAt), in.normal.y, in.world, uniforms);
        base *= half(beat.x);
        trackGrain = beat.y;
    }
    // Decision 721: what the night leaves lit: a train, and the line's
    // own plain faces (Map3DVertex.nightLit: a slab track's bed, a
    // platform's edge).
    float kept = in.lit;
    if (enableSurfaceArray) {
        if (in.layer < -19.5 && in.layer > -20.5) { kept = 1.0; glow += base * trackLit * map3dNightFall(lights); }
    }
    // Decision 356: what the glass or water mirrors, and its share.
    half4 mirrored = half4(0.0h);
    float3 normal = normalize(in.normal);
    // Decision 2259: the shallows along a shore, and the foam on them.
    float shallow = 0.0, foam = 0.0;
    if (enableSurfaceArray && in.layer < -2.5 && in.layer > -3.5 && in.surfaceAt.x > waterUnmarked) {
        shallow = map3dShallowShare(in.surfaceAt.x);
        // In the ink look by hue alone: a step of brightness in its few
        // bands would draw a hard edge along the shallows.
        float3 grey = float3(0.2126, 0.7152, 0.0722);
        float even = uniforms.inkOutline.x > 0.0 ? dot(float3(base), grey) / dot(waterShallow, grey) : 1.0;
        base = mix(base, half3(waterShallow * even), half(shallow * waterShallowShares.x));
        if (mirrors) { foam = map3dShoreFoam(in.surfaceAt.x, in.wrapped, uniforms.mirror.y, distance(in.world, uniforms.eye.xyz), uniforms); }
        base = mix(base, half3(foamColour), half(foam));
    }
    // Decision 357: the sun's share, also on what glints in it.
    float sunSeen;
    if (enableSurfaceArray && mirrors && in.layer < -2.5 && in.layer > -3.5) {
        // Water: tilted by its ripples, the sky by Fresnel's share, and
        // the sun's glint on them (sample shadow once with rippled normal).
        float2 slope = map3dRipple(in.wrapped, uniforms.mirror.y, length(fwidth(in.wrapped)));
        slope *= 1.0 - waterShallowShares.y * shallow;
        normal = normalize(float3(-slope.x, 1.0, -slope.y));
        sunSeen = map3dSunSeenImpl(in.world, normal, uniforms, sunShadow, enableSunShadow, shadowSingleTap);
        float3 r = reflect(-toEye, normal);
        float fresnel = 0.05 + 0.95 * pow(1.0 - max(dot(toEye, normal), 0.0), 4.0);
        mirrored = half4(map3dSeen(float3(r.x, abs(r.y), r.z), uniforms), half(fresnel * uniforms.mirror.x * (1.0 - waterShallowShares.z * shallow) * (1.0 - foam)));
        float s = max(dot(r, uniforms.sunDirection.xyz), 0.0);
        glow += half3(uniforms.glint.rgb * ((pow(s, 600.0) * 2.0 + pow(s, 60.0) * 0.2) * uniforms.mirror.z * uniforms.mirror.x * sunSeen));
    } else {
        sunSeen = map3dSunSeenImpl(in.world, normal, uniforms, sunShadow, enableSunShadow, shadowSingleTap);
    }
    // Decision 450: a train's glass mirrors the sky by the window's
    // Fresnel and glints in the sun; its stainless body mirrors a little
    // of the sky tinted by its own colour and takes a broad sheen. Both as
    // much as the face is open (u, the shade baked into it); a lit pane
    // at night shows its room, not the sky.
    float trains = uniforms.mirror.w;
    if (enableReflections && trains > 0.0 && in.layer < -12.5 && in.layer > -15.5) {
        float unshut = 1.0 - clamp(in.surfaceAt.x, 0.0, 1.0);
        float3 r = reflect(-toEye, normal);
        float c = max(dot(toEye, normal), 0.0);
        half3 seen = map3dSeen(r, uniforms);
        float s = max(dot(r, uniforms.sunDirection.xyz), 0.0);
        float sunny = step(0.0, dot(normal, uniforms.sunDirection.xyz)) * uniforms.mirror.z * sunSeen * unshut * trains;
        if (in.layer < -13.5 && in.layer > -14.5) {
            float share = trainMaterial.y + trainMaterial.z * pow(1.0 - c, 5.0);
            mirrored = half4(seen * base * half(trainMaterial.w), half(share * unshut * trains));
            glow += half3(uniforms.glint.rgb) * base * half((pow(s, steelSheen.x) * steelSheen.y + pow(s, steelSheen.z) * steelSheen.w) * sunny);
        } else {
            float lit = in.layer < -14.5 ? 1.0 - trainLitGlass * lights : 1.0;
            float share = trainMaterial.x * (0.1 + 0.9 * pow(1.0 - c, 4.0)) * lit;
            mirrored = half4(seen, half(share * unshut * trains));
            glow += half3(uniforms.glint.rgb * ((pow(s, 1400.0) * 3.0 + pow(s, 90.0) * 0.35 + pow(s, 7.0) * 0.1) * sunny * lit));
        }
    }
    if (enableSurfaceArray) {
        // Decision 370 (step 2): the landmarks' line patterns along u, v in
        // metres (Map3DVertex.curtainGlass, roofTiles, floorLines),
        // as the reference's preview draws them.
        if (in.layer < -4.5 && in.layer > -5.5) {
            float v = abs(normal.y) > 0.7
                ? map3dGridLine(in.surfaceAt.x, 3.0) * 0.12 + map3dGridLine(in.surfaceAt.y, 3.0) * 0.12
                : map3dGridLine(in.surfaceAt.x, 3.0) * 0.10 + map3dGridLine(in.surfaceAt.y, 4.2) * 0.04;
            base *= 1.0 - v;
        } else if (in.layer < -7.5 && in.layer > -8.5) {
            base *= 1.0 - map3dGridLine(in.surfaceAt.x, 0.9) * 0.07;
        } else if (in.layer < -8.5 && in.layer > -10.5) {
            float v = abs(normal.y) > 0.7 ? 0.0 : map3dGridLine(in.surfaceAt.y, 5.0) * 0.12 + map3dGridLine(in.surfaceAt.x, 1.6) * 0.045;
            base *= (1.0 - v) * 1.2;
        }
        // Their glass walls lit after dark as the city's windows are, one bay
        // in three, each its own warmth. Decision 1114: a lit bay is a window
        // in its frame (landmarkPane), not the whole bay, so lit bays side by
        // side stay windows in rows rather than one patch; a wall's windows
        // are told from another's by the way it faces alone, not by its
        // plane: a landmark stands kilometres from the scene's middle, where
        // the hundredth of a degree between one wall's triangles moves its
        // plane by metres, and each triangle took its own lit bays (the
        // jagged patches on Fukuoka Tower and Hakata's glass). Far out, the
        // windows' share, as decision 645 (D6) does for the city's.
        bool landmarkGlass = (in.layer < -4.5 && in.layer > -5.5) || (in.layer < -8.5 && in.layer > -9.5);
        float2 landmarkBay = in.layer < -8.5 ? float2(3.2, 5.0) : float2(3.0, 4.2);
        float2 landmarkStep = fwidth(in.surfaceAt) / landmarkBay;
        if (landmarkGlass && lights > 0.0 && abs(normal.y) < 0.7) {
            float2 cell = in.surfaceAt / landmarkBay;
            float2 within = fract(cell);
            float2 edge = max(landmarkStep, float2(1e-4));
            float2 open = smoothstep(landmarkPane.xy - edge, landmarkPane.xy + edge, within)
                * (1.0 - smoothstep(landmarkPane.zw - edge, landmarkPane.zw + edge, within));
            float facing = floor(dot(floor(normal * 4.0 + 0.5), float3(1.0, 17.0, 289.0)) + 0.5);
            float2 room = floor(cell) + floor(fract(facing * float2(0.1373, 0.2719)) * 512.0 + 0.5);
            float on = step(1.0 - nightBays, hash12(room + 23.0)) * open.x * open.y;
            float paneShare = (landmarkPane.z - landmarkPane.x) * (landmarkPane.w - landmarkPane.y);
            float distant = smoothstep(nightWindowsFar.x, nightWindowsFar.y, max(landmarkStep.x, landmarkStep.y));
            float average = nightBays * paneShare * nightWindowsFar.z;
            glow += half3(windowWarm * (mix(mix(0.55, 1.1, hash12(room + 1.3)) * on, average, distant) * lights * nightWindowsMore.y));
        }
        // Taipei 101 (Map3DVertex.towerGlass): an even faint glow, each
        // section's top floors brighter, v being the metres below its top;
        // and its floodlit ledges (Map3DVertex.floodlit).
        if (in.layer < -9.5 && in.layer > -10.5 && lights > 0.0 && abs(normal.y) < 0.7) {
            glow += half3(windowWarm * ((0.10 + 0.55 * smoothstep(-12.0, 0.0, in.surfaceAt.y)) * lights));
        }
        if (in.layer < -11.5 && in.layer > -12.5) {
            glow += half3(windowWarm * (0.75 * lights));
        }
        if (in.layer >= 0.0) {
            uint packed = uint(in.layer + 0.5);
            half4 texel = surfaces.sample(repeating, in.surfaceAt, packed % 64u);
            // Decision 370: the model look. The face is its own colour, the
            // surface's brightness and decision 242's material only a faint
            // detail on it (0.35 of their contrast; decision 451: 0.60 on a
            // wall, so the buildings are not flat), an office's glass pale
            // blue, thin lines between its bays and floors, and its foot a
            // little darker (ambient occlusion, the 10 m nearest its foot).
            float2 pane = glassMirror[min(packed % 64u, 31u)];
            half3 tinted = base;
            if (pane.x > 0.6 && pane.y < 0.5) { tinted = mix(tinted, half3(0.80h, 0.87h, 0.93h), 0.6h); }
            // Decision 645 (D8): a wall is steep and not the ground's grass
            // (Map3DSurface.grass, layer 0: the real ground's cover, the
            // fields, parks and banks); steep grass on a mountainside took
            // the walls' bay lines every tile and their darker foot, dark
            // hatched squares on the slopes.
            bool wall = abs(normal.y) < 0.7 && (packed % 64u) != 0u;
            float contrast = wall ? 0.60 : 0.35;
            contrast *= trackGrain;
            tinted *= half(mix(1.0, clamp(dot(float3(texel.rgb), float3(0.2126, 0.7152, 0.0722)) * 2.0, 0.6, 1.2), contrast));
            if (enableDetailTex) {
                uint material = packed / 64u;
                if (material > 0u) {
                    uint layer = material - 1u;
                    float metres = detailRepeat[min(layer - firstMaterial, 3u)];
                    // in.layer >= 0 skips the water ripple branch above, so normal already equals normalize(in.normal).
                    float3 facing = normal;
                    // Decision 1233: the ground's grain from the wrapped place
                    // (the tiles divide patternWrap); a wall's as it was.
                    float2 at = abs(facing.y) > 0.7 ? in.wrapped
                        : float2(dot(in.world, normalize(cross(float3(0.0, 1.0, 0.0), facing))), in.world.y);
                    float near = 1.0 - smoothstep(200.0, 600.0, distance(in.world, uniforms.eye.xyz));
                    // 2026-10-21 (the GPU's time on Taipei): no second sample where
                    // the pattern has faded out.
                    if (near > 0.0) {
                        half detail = surfaces.sample(repeating, at / metres, layer).r * 2.0h;
                        tinted *= mix(1.0h, detail, half(near * contrast));
                    }
                }
            }
            if (wall) {
                tinted *= 1.0 - 0.13 * max(map3dGridLine(in.surfaceAt.x, 1.0) * 0.7, map3dGridLine(in.surfaceAt.y, 1.0));
            }
            if (wall && abs(normal.y) < 0.6) { tinted *= mix(0.70, 1.0, smoothstep(0.0, 10.0, in.surfaceAt.y * 3.2)); }
            base = tinted;
            // Decision 721: the ballast (Map3DSurface.ballast, layer 2).
            if (packed == 2u) { kept = 1.0; glow += base * trackLit * map3dNightFall(lights); }
            // The road's paint (crosswalk 22, laneArrows 23): its own white on
            // the road's colour, lit by the street lights as the road is;
            // decision 1299 fades markings smoothly back into the road colour
            // at distance (0.15–0.45 m/px) and dims night pools under bridges.
            if (packed == 22u || packed == 23u) {
                half3 painted = mix(texel.rgb, in.color, texel.a);
                base = mix(painted, in.color, half(roadMarkFade));
                float overhead = lights > 0.0 ? map3dRoadPoolOverhead(in.world, uniforms, sunShadow, enableSunShadow) : 1.0;
                glow += map3dRoadLight(base, streetLight, in.wrapped, toEye, overhead, mirrors,
                                       map3dRoadSnow(in.world, normal, uniforms, sunShadow, enableSunShadow), uniforms);
            }
            // A lit window: its glass (untinted and dark enough, or a shop's
            // whole front) where the hash of its bay, floor and face says so.
            uint surface = packed % 64u;
            float4 row = uniforms.nightWindows[min(surface / 2u, 15u)];
            float2 rule = (surface % 2u == 0u) ? row.xy : row.zw;
            float bright = dot(float3(texel.rgb), float3(0.2126, 0.7152, 0.0722));
            float mirrorGlass = mirrors ? (1.0 - float(texel.a)) * step(bright, 0.45) * pane.x : 0.0;
            // Decision 645 (D6): how far out the bays are, taken before the
            // branch below (a derivative needs its neighbours' pixels).
            float distant = smoothstep(nightWindowsFar.x, nightWindowsFar.y, max(fwidth(in.surfaceAt.x), fwidth(in.surfaceAt.y)));
            if ((lights > 0.0 && rule.x > 0.0) || mirrorGlass > 0.0) {
                Map3DNightWindowSample win = map3dNightWindow(surface, in.surfaceAt, normal, in.plane, bright, float(texel.a), rule, distant, lights, uniforms.shade.z);
                glow += win.glow;
                if (enableReflections && mirrorGlass > 0.0) {
                    // Each pane a little out of true (materials.js's wobble),
                    // so the sun's glint wanders from pane to pane.
                    float3 along = normalize(cross(float3(0.0, 1.0, 0.0), normal) + float3(1e-4, 0.0, 0.0));
                    float3 tilted = normalize(normal + (along * (hash12(win.paneRoom + 15.7) - 0.5) + float3(0.0, hash12(win.paneRoom + 19.3) - 0.5, 0.0)) * 0.035);
                    float3 r = reflect(-toEye, tilted);
                    float c = max(dot(toEye, tilted), 0.0);
                    float fresnel = pane.y > 0.5 ? 0.18 + 0.62 * pow(1.0 - c, 5.0) : 0.1 + 0.9 * pow(1.0 - c, 4.0);
                    half3 seen = map3dSeen(r, uniforms);
                    // At night the city's lights, where the mirrored ray meets
                    // the street (pane's floor up the face times a floor's
                    // height below it): a light every 26 m.
                    if (lights > 0.0 && r.y < -0.015) {
                        float reach = max(in.surfaceAt.y, 0.3) * 3.2 / -r.y;
                        // Decision 1233: from the wrapped place, each square
                        // its own number within a repeat (288 of 26 m).
                        float2 g = (in.wrapped + r.xz * reach) / 26.0, cell = map3dWrappedCell(floor(g), patternWrap / 26.0);
                        float2 at = float2(hash12(cell + 3.1), hash12(cell + 7.7));
                        float d = length(fract(g) - at) * 26.0, kind = hash12(cell + 13.0);
                        float spot = exp(-d * d / (3.0 + reach * 0.03)) * step(0.3, kind);
                        float3 tint = kind > 0.8 ? float3(0.8, 0.9, 1.0) : (kind > 0.42 && kind < 0.5) ? float3(1.0, 0.25, 0.2) : float3(1.0, 0.72, 0.42);
                        float3 city = tint * spot * 5.0 / (1.0 + reach * reach / 4.0e5) + float3(1.0, 0.75, 0.5) * 0.035 * smoothstep(0.0, 900.0, reach);
                        glow += half3(city * (fresnel * mirrorGlass * lights * (1.0 - win.on * 0.9) * uniforms.mirror.x));
                    }
                    // A lit room shows itself, not a reflection.
                    mirrored = half4(seen, half(fresnel * mirrorGlass * (1.0 - 0.85 * lights * win.on) * uniforms.mirror.x));
                    float s = max(dot(r, uniforms.sunDirection.xyz), 0.0);
                    float glint = pow(s, 1400.0) * 3.0 + pow(s, 90.0) * 0.35 + pow(s, 7.0) * 0.1;
                    glow += half3(uniforms.glint.rgb * (glint * mirrorGlass * step(0.0, dot(normal, uniforms.sunDirection.xyz)) * uniforms.mirror.z * uniforms.mirror.x * sunSeen));
                }
            }
        }
    }
    glow += base * stockLit * in.lit * map3dNightFall(lights);
    // Decision 1285: the rain and the snow on it, after every light of its
    // own was worked out from its dry colour (the track's, the lamps'
    // pools: a wet road shows its lamps the more).
    Map3DWeathered weathered = map3dWeathered(base, mirrored, in.layer, in.lit, kept, normal, in.world, toEye, uniforms, sunShadow,
                                              enableSunShadow, enableReflections);
    Map3DClayShaded clay = map3dApplyClayOverview(weathered.base, glow, weathered.mirrored, in.layer, in.lit, in.color, normal.y, uniforms);
    base = clay.base;
    glow = clay.glow;
    mirrored = clay.mirrored;
    return map3dLit(base, glow, mirrored, normal, in.world, sunSeen, uniforms, true, kept, skyline);
}

// Decision 1678: whether a fragment that is not drawn may be discarded
// before it is shaded. Not in the isometric ink look: its outline reads
// dfdx/dfdy of the distance and the normal (map3dApplyIsometricInk), and a
// derivative taken after discard_fragment() is undefined for the whole
// quad, so there the fragment is shaded first and discarded after.
static inline bool map3dDiscardsBeforeShading(constant Map3DUniforms &uniforms) {
    return uniforms.inkOutline.x <= 0.0;
}

static inline half4 map3dApplyBackfaceTint(half4 colour, bool frontFacing) {
    if (kBackfaceTint && !frontFacing) {
        return half4(1.0h, 0.0h, 1.0h, colour.a);
    }
    return colour;
}

half4 map3dShade(Map3DVertexOut in, constant Map3DUniforms &uniforms, texture2d_array<half> surfaces, depth2d<float> sunShadow) {
    return map3dShadeCore(in, uniforms, surfaces, sunShadow,
                          kEnableSunShadow, kShadowSingleTap, kEnableReflections, kEnableDetailTex, kEnableSurfaceArray);
}

// Opaque geometry (chunks, street props, and instanced models without opt-in
// transparent glass) never discards fragments, preserving Apple GPU Early-Z.
fragment half4 map3dOpaqueFragment(Map3DVertexOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                    texture2d_array<half> surfaces [[texture(0)]], depth2d<float> sunShadow [[texture(1)]],
                                    bool frontFacing [[front_facing]]) {
    return map3dApplyBackfaceTint(map3dShade(in, uniforms, surfaces, sunShadow), frontFacing);
}

fragment half4 map3dAlphaFragment(Map3DVertexOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                  texture2d_array<half> surfaces [[texture(0)]], depth2d<float> sunShadow [[texture(1)]],
                                  bool frontFacing [[front_facing]]) {
    bool gone = kEnableAlphaDiscard && map3dIsTransparentGlass(in.layer);
    if (gone && map3dDiscardsBeforeShading(uniforms)) { discard_fragment(); }
    half4 colour = map3dApplyBackfaceTint(map3dShade(in, uniforms, surfaces, sunShadow), frontFacing);
    if (gone) { discard_fragment(); }
    return colour;
}

// Track 4b: 4×4 Bayer ordered screen-door dissolve for newly streamed chunks
// during their 0.28 s smoothstep reveal. Kept in separate pipelines so steady-
// state opaque chunks never execute discard_fragment() and keep Early-Z intact.
constant uchar map3dBayer4x4Table[16] = {
     0,  8,  2, 10,
    12,  4, 14,  6,
     3, 11,  1,  9,
    15,  7, 13,  5
};

static inline float map3dBayer4x4(float2 pixel) {
    uint x = uint(pixel.x) & 3u;
    uint y = uint(pixel.y) & 3u;
    return (float(map3dBayer4x4Table[y * 4u + x]) + 0.5) / 16.0;
}

fragment half4 map3dRevealFragment(Map3DVertexOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                   constant float &reveal [[buffer(3)]],
                                   texture2d_array<half> surfaces [[texture(0)]], depth2d<float> sunShadow [[texture(1)]],
                                   bool frontFacing [[front_facing]]) {
    // Decision 2357: a landmark of the skyline was there before its chunk.
    bool gone = kEnableRevealDither && !map3dIsSkyline(in.lit) && reveal < map3dBayer4x4(in.position.xy);
    if (gone && map3dDiscardsBeforeShading(uniforms)) { discard_fragment(); }
    half4 colour = map3dApplyBackfaceTint(map3dShade(in, uniforms, surfaces, sunShadow), frontFacing);
    if (gone) { discard_fragment(); }
    return colour;
}

// Simplified shading for distant city boxes (Map3DBoxInstance, !chunk.detailed):
// no discard_fragment(), no water ripples, train reflections, landmark glass,
// road light pools, detail texture second tap, or night street reflection raycast.
half4 map3dFarShade(Map3DVertexOut in, constant Map3DUniforms &uniforms, texture2d_array<half> surfaces, depth2d<float> sunShadow) {
    constexpr sampler repeating(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(4));
    half3 base = in.color;
    half3 glow = half3(0.0h);
    half4 mirrored = half4(0.0h);
    float3 normal = normalize(in.normal);
    float sunSeen = map3dSunSeen(in.world, normal, uniforms, sunShadow);
    if (kEnableSurfaceArray && in.layer >= 0.0) {
        uint surface = uint(in.layer + 0.5) % 64u;
        half4 texel = surfaces.sample(repeating, in.surfaceAt, surface);
        float2 pane = glassMirror[min(surface, 31u)];
        half3 tinted = base;
        if (pane.x > 0.6 && pane.y < 0.5) { tinted = mix(tinted, half3(0.80h, 0.87h, 0.93h), 0.6h); }
        bool wall = abs(normal.y) < 0.7 && surface != 0u;
        float contrast = wall ? 0.60 : 0.35;
        float bright = dot(float3(texel.rgb), float3(0.2126, 0.7152, 0.0722));
        tinted *= half(mix(1.0, clamp(bright * 2.0, 0.6, 1.2), contrast));
        if (wall) {
            tinted *= 1.0 - 0.13 * max(map3dGridLine(in.surfaceAt.x, 1.0) * 0.7, map3dGridLine(in.surfaceAt.y, 1.0));
        }
        if (wall && abs(normal.y) < 0.6) { tinted *= mix(0.70, 1.0, smoothstep(0.0, 10.0, in.surfaceAt.y * 3.2)); }
        base = tinted;
        float lights = uniforms.shade.y;
        float4 row = uniforms.nightWindows[min(surface / 2u, 15u)];
        float2 rule = (surface % 2u == 0u) ? row.xy : row.zw;
        float mirrorGlass = (kEnableReflections && uniforms.mirror.x > 0.0) ? (1.0 - float(texel.a)) * step(bright, 0.45) * pane.x : 0.0;
        float distant = smoothstep(nightWindowsFar.x, nightWindowsFar.y, max(fwidth(in.surfaceAt.x), fwidth(in.surfaceAt.y)));
        if ((lights > 0.0 && rule.x > 0.0) || mirrorGlass > 0.0) {
            Map3DNightWindowSample win = map3dNightWindow(surface, in.surfaceAt, normal, in.plane, bright, float(texel.a), rule, distant, lights, uniforms.shade.z);
            glow += win.glow;
            if (kEnableReflections && mirrorGlass > 0.0) {
                float3 toEye = normalize(uniforms.eye.xyz - in.world);
                float3 r = reflect(-toEye, normal);
                float c = max(dot(toEye, normal), 0.0);
                float fresnel = pane.y > 0.5 ? 0.18 + 0.62 * pow(1.0 - c, 5.0) : 0.1 + 0.9 * pow(1.0 - c, 4.0);
                mirrored = half4(map3dSeen(r, uniforms), half(fresnel * mirrorGlass * (1.0 - 0.85 * lights * win.on) * uniforms.mirror.x));
            }
        }
    }
    // Decision 1285: wet or under snow as the city near by is, with no sheen.
    Map3DWeathered weathered = map3dWeathered(base, mirrored, in.layer, 0.0, 0.0, normal, in.world, float3(0.0, 1.0, 0.0), uniforms, sunShadow,
                                              kEnableSunShadow, false);
    Map3DClayShaded clay = map3dApplyClayOverview(weathered.base, glow, weathered.mirrored, in.layer, 0.0, in.color, normal.y, uniforms);
    base = clay.base;
    glow = clay.glow;
    mirrored = clay.mirrored;
    return map3dLit(base, glow, mirrored, normal, in.world, sunSeen, uniforms, true, 0.0, map3dIsSkyline(in.lit));
}

fragment half4 map3dFarFragment(Map3DVertexOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                 texture2d_array<half> surfaces [[texture(0)]], depth2d<float> sunShadow [[texture(1)]],
                                 bool frontFacing [[front_facing]]) {
    return map3dApplyBackfaceTint(map3dFarShade(in, uniforms, surfaces, sunShadow), frontFacing);
}

fragment half4 map3dFarRevealFragment(Map3DVertexOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                      constant float &reveal [[buffer(3)]],
                                      texture2d_array<half> surfaces [[texture(0)]], depth2d<float> sunShadow [[texture(1)]],
                                      bool frontFacing [[front_facing]]) {
    // Decision 2357: a landmark of the skyline was there before its chunk.
    bool gone = kEnableRevealDither && !map3dIsSkyline(in.lit) && reveal < map3dBayer4x4(in.position.xy);
    if (gone && map3dDiscardsBeforeShading(uniforms)) { discard_fragment(); }
    half4 colour = map3dApplyBackfaceTint(map3dFarShade(in, uniforms, surfaces, sunShadow), frontFacing);
    if (gone) { discard_fragment(); }
    return colour;
}

fragment half4 map3dFragment(Map3DVertexOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                              texture2d_array<half> surfaces [[texture(0)]], depth2d<float> sunShadow [[texture(1)]]) {
    // Glass must not write opaque colour or depth before its sorted pass.
    bool gone = map3dIsTransparentGlass(in.layer);
    if (gone && map3dDiscardsBeforeShading(uniforms)) { discard_fragment(); }
    half4 colour = map3dShadeCore(in, uniforms, surfaces, sunShadow, true, false, true, true, true);
    if (gone) { discard_fragment(); }
    return colour;
}

fragment half4 map3dTransparentGlassFragment(Map3DVertexOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                             texture2d_array<half> surfaces [[texture(0)]], depth2d<float> sunShadow [[texture(1)]]) {
    bool gone = !map3dIsTransparentGlass(in.layer);
    if (gone && map3dDiscardsBeforeShading(uniforms)) { discard_fragment(); }
    Map3DVertexOut pane = in;
    pane.layer = in.layer < -16.5 ? -15.0 : -13.0;
    pane.surfaceAt = float2(in.surfaceAt.y, 0.0); // original baked reflection shade
    // Both sides of a closed pane: useful outside, inside and below a floor.
    if (dot(pane.normal, uniforms.eye.xyz - pane.world) < 0.0) { pane.normal = -pane.normal; }
    half4 colour = map3dShadeCore(pane, uniforms, surfaces, sunShadow, true, false, true, true, true);
    colour.a = half(clamp(in.surfaceAt.x, 0.0, 1.0));
    if (gone) { discard_fragment(); }
    return colour;
}

// Decision 342: the cars the buildings in front of are seen through, as
// Map3DSeeThrough.floats lays them out: each car's middle on its rails,
// then how many, the cones' radius at the car, the opacity in them and
// the clearance over the rails, then how near the car nothing is seen
// through and how high over the rails the cones aim.
struct Map3DSeeThroughCars {
    float4 cars[16];
    float4 shape;
    float4 more;
};

static float map3dSeeThroughOpacity(float3 world, constant Map3DUniforms &uniforms, constant Map3DSeeThroughCars &see) {
    float3 eye = uniforms.eye.xyz;
    float3 v = world - eye;
    float radius = see.shape.y, opacity = see.shape.z, clearance = see.shape.w;
    float beside = see.more.x, bodyMiddle = see.more.y;
    float shown = 1.0;
    int count = min(int(see.shape.x), 16);
    for (int index = 0; index < count; index++) {
        float3 car = see.cars[index].xyz;
        if (world.y <= car.y + clearance) { continue; }
        float3 d = car + float3(0.0, bodyMiddle, 0.0) - eye;
        float far = length(d);
        if (far <= beside) { continue; }
        float along = dot(v, d) / far;
        if (along <= 0.0 || along >= far - beside) { continue; }
        float t = along / far;
        float off = length(v - d * t) / (radius * t);
        shown = min(shown, opacity + (1.0 - opacity) * smoothstep(0.7, 1.0, off));
    }
    return shown;
}

// Decision 342: the city of a chunk a cone crosses, with its alpha the
// share of it that shows (Map3DSeeThrough.opacity(at:), worked out the
// same way): the pipeline turns the alpha into the share of a pixel's
// four samples it covers, so the train behind shows in the rest.
fragment half4 map3dSeeThroughFragment(Map3DVertexOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                        constant Map3DSeeThroughCars &see [[buffer(2)]],
                                        texture2d_array<half> surfaces [[texture(0)]], depth2d<float> sunShadow [[texture(1)]],
                                        bool frontFacing [[front_facing]]) {
    half4 colour = map3dShade(in, uniforms, surfaces, sunShadow);
    if (kEnableSeeThrough) { colour.a = half(map3dSeeThroughOpacity(in.world, uniforms, see)); }
    return map3dApplyBackfaceTint(colour, frontFacing);
}

fragment half4 map3dFarSeeThroughFragment(Map3DVertexOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                           constant Map3DSeeThroughCars &see [[buffer(2)]],
                                           texture2d_array<half> surfaces [[texture(0)]], depth2d<float> sunShadow [[texture(1)]],
                                           bool frontFacing [[front_facing]]) {
    half4 colour = map3dFarShade(in, uniforms, surfaces, sunShadow);
    if (kEnableSeeThrough) { colour.a = half(map3dSeeThroughOpacity(in.world, uniforms, see)); }
    return map3dApplyBackfaceTint(colour, frontFacing);
}

// Decision 357: the sun's shadow map, the city's depth seen from the sun
// (Map3DSunShadow.Region.matrix), no colour: the chunks' meshes, and the
// street furniture through its instances.
// Decision 1285: whether the map is being drawn from straight above, as
// the rain's shelter (Map3DShelter): its depth then runs straight down, so
// the row of the matrix that makes the depth has nothing across x or z.
// The sun's own way is never that (Map3DSunShadow.sunWay). A glass roof
// casts no shadow but keeps the rain off, so glass is drawn into the
// shelter and left out of the sun's map as before.
static inline bool map3dLooksDown(float4x4 sun) {
    return sun[0].z == 0.0 && sun[2].z == 0.0;
}

vertex float4 map3dSunDepthVertex(Map3DVertexIn in [[stage_in]], constant float4x4 &sun [[buffer(1)]]) {
    if (map3dIsTransparentGlass(in.texture.z) && !map3dLooksDown(sun)) { return float4(2.0, 2.0, 2.0, 1.0); }
    return sun * float4(in.position, 1.0);
}

vertex float4 map3dCompactSunDepthVertex(Map3DCompactVertexIn in [[stage_in]], constant float4x4 &sun [[buffer(1)]]) {
    if (map3dIsTransparentGlass(map3dUnpackCompactLayer(in.packed)) && !map3dLooksDown(sun)) { return float4(2.0, 2.0, 2.0, 1.0); }
    return sun * float4(in.position, 1.0);
}

vertex float4 map3dSunDepthInstancedVertex(Map3DPackedVertexIn in [[stage_in]], constant float4x4 &sun [[buffer(1)]],
                                           const device Map3DInstance *instances [[buffer(2)]], uint instance [[instance_id]]) {
    if (map3dIsTransparentGlass(float(in.layer)) && !map3dLooksDown(sun)) { return float4(2.0, 2.0, 2.0, 1.0); }
    return sun * float4(map3dInstancePoint(instances[instance], in.position), 1.0);
}

// Decision 455: the simplified city's boxes, each an instance of one box,
// as Map3DBoxInstance in GamePresentation lays them out (fourteen floats,
// five colours, six shorts, 88 bytes) and makes them into vertices
// (`vertex(face:corner:)`, which the tests hold to what addBox laid): a
// vertex's number its face (top, front, right, back, left) and corner.
struct Map3DBoxInstance {
    float x, y, z;
    float alongX, alongZ;
    float length, width, height;
    float topWidth, topHeight;
    float frontU, frontV, flankU, flankV;
    uint colors[5];
    short layers[5];
    short capped;
};

// Each corner of the template: which end (+1 front, -1 back), which side
// (+1 right, -1 left), whether at the top; its texture place's u and v as
// 0 or 1 of the face's (Map3DBoxInstance.faceCorners).
constant float4 boxCorners[20] = {
    {1, -1, 1, 0}, {-1, -1, 1, 0}, {-1, 1, 1, 0}, {1, 1, 1, 0},
    {1, 1, 0, 0}, {1, -1, 0, 1}, {1, -1, 1, 1}, {1, 1, 1, 0},
    {-1, 1, 0, 0}, {1, 1, 0, 1}, {1, 1, 1, 1}, {-1, 1, 1, 0},
    {-1, -1, 0, 0}, {-1, 1, 0, 1}, {-1, 1, 1, 1}, {-1, -1, 1, 0},
    {1, -1, 0, 0}, {-1, -1, 0, 1}, {-1, -1, 1, 1}, {1, -1, 1, 0},
};

// Where the corner falls: its place, and with no top (another box stands
// on it) the top's four corners at one point, so its two triangles cover
// nothing.
static float3 map3dBoxCorner(Map3DBoxInstance box, uint face, float4 corner) {
    if (face == 0 && box.capped == 0) { return float3(box.x, box.y, box.z); }
    float3 along = float3(box.alongX, 0.0, box.alongZ), across = float3(-box.alongZ, 0.0, box.alongX);
    return float3(box.x, box.y, box.z) + along * (corner.x * box.length * 0.5) + across * (corner.y * box.width * 0.5)
        + float3(0.0, corner.z * box.height, 0.0);
}

vertex Map3DVertexOut map3dBoxVertex(uint index [[vertex_id]], uint instance [[instance_id]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                     const device Map3DBoxInstance *boxes [[buffer(2)]]) {
    Map3DBoxInstance box = boxes[instance];
    uint face = index / 4;
    float4 corner = boxCorners[index];
    float3 world = map3dBoxCorner(box, face, corner);
    float3 along = float3(box.alongX, 0.0, box.alongZ), across = float3(-box.alongZ, 0.0, box.alongX);
    float3 normal = face == 0 ? float3(0.0, 1.0, 0.0) : face == 1 ? along : face == 2 ? across : face == 3 ? -along : -across;
    // The top's texture laid in the scene's metres; the sides' 0 to their
    // u and v (the v of the template's fourth row is whether at the top).
    float2 place;
    if (face == 0) {
        place = box.topWidth > 0.0 ? float2(world.x / box.topWidth, world.z / box.topHeight) : float2(0.0);
    } else {
        float2 reach = (face == 1 || face == 3) ? float2(box.frontU, box.frontV) : float2(box.flankU, box.flankV);
        place = float2(corner.w, corner.z) * reach;
    }
    Map3DVertexOut out;
    out.position = map3dClip(uniforms, world);
    out.color = unpack_unorm4x8_to_half(box.colors[face]).rgb;
    out.normal = normal;
    out.world = world;
    out.wrapped = map3dWrapped(uniforms, world);
    out.surfaceAt = place;
    out.layer = float(box.layers[face]);
    out.plane = dot(world, normal);
    out.lit = 0.0;
    return out;
}

vertex float4 map3dSunDepthBoxVertex(uint index [[vertex_id]], uint instance [[instance_id]], constant float4x4 &sun [[buffer(1)]],
                                     const device Map3DBoxInstance *boxes [[buffer(2)]]) {
    Map3DBoxInstance box = boxes[instance];
    return sun * float4(map3dBoxCorner(box, index / 4, boxCorners[index]), 1.0);
}

// Decision 1971: a marker post beside the track of the train followed, as
// Map3DSpeedSense.FlowPost writes it (32 bytes): the middle of its foot and
// how tall it stands; the level way the train passes it (xy: the scene's x
// and z) and how much of its height shows (z). Drawn by map3dOpaqueFragment,
// so the sun, the fog, the rain and the snow take it as they do the track.
struct Map3DFlowPost {
    float4 footHeight;
    float4 way;
};
static_assert(sizeof(Map3DFlowPost) == 32, "Map3DFlowPost must match Swift FlowPost.floats (32 bytes)");

// Half its size across and along the track; the plate that shines back: half
// its width, its foot and its top under the post's, and how far it stands
// off the face the train comes to; the two colours.
constant float2 flowPostHalf = {0.12, 0.06};
constant float4 flowPlate = {0.085, 0.34, 0.06, 0.015};
constant half3 flowPostColour = {0.84h, 0.85h, 0.84h};
constant half3 flowPlateColour = {0.95h, 0.58h, 0.16h};
// How much of the plate's colour is left to shine by when the city's lights
// are on: a faint return, not a lamp.
constant float flowPlateNight = 0.4;
// Two triangles of a face: across and up, 0 or 1.
constant float2 flowCorners[6] = {{0, 0}, {1, 0}, {1, 1}, {0, 0}, {1, 1}, {0, 1}};

vertex Map3DVertexOut map3dFlowPostVertex(uint index [[vertex_id]], uint instance [[instance_id]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                          constant Map3DFlowPost *posts [[buffer(2)]]) {
    Map3DFlowPost post = posts[instance];
    uint face = index / 6;
    float2 at = flowCorners[index % 6];
    float3 ahead = float3(post.way.x, 0.0, post.way.y), right = float3(-post.way.y, 0.0, post.way.x);
    float height = post.footHeight.w * post.way.z;
    // Faces 0 to 3 its sides, from the one the train comes to round to its
    // right; 4 its top; 5 the plate.
    float3 normal = face == 1 ? right : face == 2 ? ahead : face == 3 ? -right : face == 4 ? float3(0.0, 1.0, 0.0) : -ahead;
    float3 place;
    if (face == 4) {
        place = right * ((at.x * 2.0 - 1.0) * flowPostHalf.x) + ahead * ((at.y * 2.0 - 1.0) * flowPostHalf.y) + float3(0.0, height, 0.0);
    } else if (face == 5) {
        // As the train comes to it, its right is the train's.
        float up = max(height - mix(flowPlate.y, flowPlate.z, at.y), 0.0);
        place = right * ((at.x * 2.0 - 1.0) * flowPlate.x) - ahead * (flowPostHalf.y + flowPlate.w) + float3(0.0, up, 0.0);
    } else {
        float3 side = cross(float3(0.0, 1.0, 0.0), normal);
        bool wide = (face & 1u) == 0u;
        place = normal * (wide ? flowPostHalf.y : flowPostHalf.x) + side * ((at.x * 2.0 - 1.0) * (wide ? flowPostHalf.x : flowPostHalf.y))
            + float3(0.0, height * at.y, 0.0);
    }
    float3 world = post.footHeight.xyz + place;
    Map3DVertexOut out;
    out.position = map3dClip(uniforms, world);
    out.color = face == 5 ? flowPlateColour * half(mix(1.0, flowPlateNight, uniforms.shade.y)) : flowPostColour;
    out.normal = normal;
    out.world = world;
    out.wrapped = map3dWrapped(uniforms, world);
    out.surfaceAt = float2(0.0);
    // The plate gives light of its own at night (Map3DVertex.glowing).
    out.layer = face == 5 ? -2.0 : -1.0;
    out.plane = dot(world, normal);
    out.lit = 0.0;
    return out;
}

// Decision 232: the soft shadows on the ground, drawn last over what is
// already drawn, their darkness in the vertex's alpha. A cool dark tint
// rather than black, faded with the fog like everything else.
struct Map3DShadowOut {
    float4 position [[position]];
    half darkness;
    // Decision 229 續: a colour is a street light's pool, not a shadow.
    half3 light;
    float3 world;
};

vertex Map3DShadowOut map3dShadowVertex(Map3DVertexIn in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]]) {
    Map3DShadowOut out;
    out.position = map3dClip(uniforms, in.position);
    out.darkness = half(in.color.a);
    out.light = half3(in.color.rgb);
    out.world = in.position;
    return out;
}

vertex Map3DShadowOut map3dCompactShadowVertex(Map3DCompactVertexIn in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]]) {
    Map3DShadowOut out;
    out.position = map3dClip(uniforms, in.position);
    out.darkness = half(in.color.a);
    out.light = half3(in.color.rgb);
    out.world = in.position;
    return out;
}

// Decision 1212: fade dynamic train ground shadows when their edge or bridge
// footprint floats above a lower terrain/water surface recorded in `sunShadow`.
static inline float map3dShadowHeightGuard(float3 world, constant Map3DUniforms &uniforms, depth2d<float> sunShadow) {
    float4 at = uniforms.sunMatrix * float4(world, 1.0);
    float edge = max(abs(at.x), abs(at.y));
    if (edge >= 1.0 || at.z <= 0.0 || at.z >= 1.0) { return 1.0; }
    constexpr sampler s(coord::normalized, filter::nearest, address::clamp_to_edge);
    float2 uv = float2(at.x * 0.5 + 0.5, 0.5 - at.y * 0.5);
    float blockerDepth = sunShadow.sample(s, uv);
    if (blockerDepth <= at.z) { return 1.0; }
    // Row 2 of sunMatrix is (-sunWay / span) where span = 2 * depthReach.
    // Metal float4x4 indexes [column][row], so row 2 is (m[0].z, m[1].z, m[2].z).
    float3 depthRow = float3(uniforms.sunMatrix[0].z, uniforms.sunMatrix[1].z, uniforms.sunMatrix[2].z);
    float invSpan = length(depthRow);
    float rayDrop = (blockerDepth - at.z) / max(invSpan, 1e-8);
    float sunY = max(uniforms.sunDirection.y, -depthRow.y / max(invSpan, 1e-8));
    float slopeBias = min(1.5 * uniforms.sunShadow.z * sqrt(saturate(1.0 - sunY * sunY)), 8.0 * sunY);
    float verticalDrop = max(0.0, rayDrop * sunY - slopeBias);
    return 1.0 - smoothstep(1.0, 2.5, verticalDrop);
}

fragment half4 map3dShadowFragment(Map3DShadowOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                     depth2d<float> sunShadow [[texture(1)]]) {
    float far = distance(in.world, uniforms.eye.xyz);
    float fog = smoothstep(uniforms.fog.x, uniforms.fog.y, far);
    float rayY = (in.world.y - uniforms.eye.y) / max(far, 1e-3);
    fog = 1.0 - (1.0 - fog) * (1.0 - map3dHorizonFade(far, uniforms.fog.x, uniforms.fog.y, rayY));
    fog = 1.0 - (1.0 - fog) * (1.0 - map3dEdgeFade(in.world, far, rayY, uniforms));
    if (any(in.light > 0.0h)) {
        half warm = half(uniforms.colourGrade.w);
        // Decision 2326 (Map3DStreetLight.pool): a cool lamp's pool stays
        // cool; under snow it is the snow's white with a trace of the
        // lamp's; on a wet road its middle shines in the lamp's own colour.
        half3 poolColour = mix(in.light, half3(amberPoolTint), warm * half(poolAmberMix) * map3dAmberShare(in.light));
        poolColour = mix(poolColour, half3(snowColour), half(uniforms.surface.y * snowLampScatter));
        half shine = in.darkness * in.darkness * half(poolGlint * map3dLampGlint(uniforms.streetLamp.w, -rayY));
        half alpha = min(in.darkness * (1.0h + warm * half(poolAlphaBoost)) + shine, 0.92h) * half(uniforms.shade.y * (1.0 - fog));
        return half4(poolColour, alpha);
    }
    float heightGuard = (kEnableShadowHeightGuard && uniforms.sunShadow.x > 0.0)
        ? map3dShadowHeightGuard(in.world, uniforms, sunShadow)
        : 1.0;
    // Decision 370: the model look's shadows, lighter.
    return half4(0.10h, 0.12h, 0.20h, in.darkness * half(uniforms.shade.x * 0.65 * (1.0 - fog) * heightGuard));
}

// Decision 672: seeing underground. The tunnels, their trains and the
// underground platforms drawn through the ground in flat colours, how
// much of each shows in the vertex's alpha, faded with the fog. Neither
// tested against the depth nor written into it.
struct Map3DXRayOut {
    float4 position [[position]];
    half4 color;
    float3 world;
};

vertex Map3DXRayOut map3dXRayVertex(Map3DVertexIn in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]]) {
    Map3DXRayOut out;
    out.position = map3dClip(uniforms, in.position);
    out.color = half4(in.color);
    out.world = in.position;
    return out;
}

fragment half4 map3dXRayFragment(Map3DXRayOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]]) {
    float fog = smoothstep(uniforms.fog.x, uniforms.fog.y, distance(in.world, uniforms.eye.xyz));
    return half4(in.color.rgb, in.color.a * half(1.0 - fog));
}

// Decision 347: the sky, one triangle over the whole screen at the far
// plane (depth 0, decision 342), drawn where nothing else was. Laid out as
// Map3DSky.floats writes it; the colour worked out as Map3DSky.colour(toward:)
// (Web/CityView/src/world/sky.js's gradient, sun, moon and stars).
struct Map3DSkyUniforms {
    float4 look;
    float4 side;
    float4 up;
    float4 lens;
    float4 horizon;
    float4 zenith;
    float4 sun;
    float4 moon;
    float4 stars;
    // Decision 813's later part (AURORA): how much of the aurora shows and
    // the seconds that move it.
    float4 aurora;
    // Decision 942: the way from the moon toward the sun, and the share of
    // its disc lit.
    float4 moonLit;
};

struct Map3DSkyOut {
    float4 position [[position]];
    float2 screen;
};

vertex Map3DSkyOut map3dSkyVertex(uint index [[vertex_id]]) {
    // (-1, -1), (3, -1), (-1, 3): the screen and beyond.
    float2 corner = float2(index == 1 ? 3.0 : -1.0, index == 2 ? 3.0 : -1.0);
    Map3DSkyOut out;
    out.position = float4(corner, 0.0, 1.0);
    out.screen = corner;
    return out;
}

static float map3dSkyHash(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

fragment half4 map3dSkyFragment(Map3DSkyOut in [[stage_in]], constant Map3DSkyUniforms &sky [[buffer(3)]]) {
    // Decision 1263: lens.zw is how far the picture moved aside (Map3DCamera.framingShift).
    float2 screen = in.screen - sky.lens.zw;
    float3 d = normalize(sky.look.xyz + sky.side.xyz * (screen.x * sky.lens.x) + sky.up.xyz * (screen.y * sky.lens.y));
    float high = max(d.y, 0.0);
    half3 colour = half3(mix(sky.horizon.rgb, sky.zenith.rgb, sqrt(high)));
    float towardSun = max(dot(d, sky.sun.xyz), 0.0);
    colour += half3(1.0h, 0.82h, 0.6h) * half((pow(towardSun, 12.0) * 0.18 + pow(towardSun, 180.0) * 0.5) * sky.sun.w);
    colour = mix(colour, half3(1.0h, 0.97h, 0.9h), half(smoothstep(0.9994, 0.9998, towardSun) * sky.sun.w));
    float towardMoon = max(dot(d, sky.moon.xyz), 0.0);
    colour += half3(0.6h, 0.65h, 0.75h) * half(pow(towardMoon, 80.0) * 0.12 * sky.moon.w * sky.moonLit.w);
    // Decision 942: the moon's phase (Map3DSky.moonPhase): the disc as a
    // ball lit from the sun's side, its dark side faint.
    float3 across = (d - sky.moon.xyz * dot(d, sky.moon.xyz)) / 0.04;
    float3 normal = across - sky.moon.xyz * sqrt(max(1.0 - dot(across, across), 0.0));
    float phase = 0.06 + 0.94 * smoothstep(-0.1, 0.1, dot(normal, sky.moonLit.xyz));
    float disc = smoothstep(0.9990, 0.9994, towardMoon) * sky.moon.w;
    colour = mix(colour, half3(0.93h, 0.92h, 0.86h), half(disc * phase));
    // A cell that holds a star (Map3DSky.star) shows it as a round point
    // about a pixel across somewhere in the cell, not the whole cell: the
    // cells come to several pixels in the cab's wide lens.
    float2 cells = d.xz / (abs(d.y) + 0.35) * 220.0;
    float2 grid = floor(cells);
    float star = step(0.9975, map3dSkyHash(grid)) * smoothstep(0.1, 0.5, d.y);
    float2 centre = grid + 0.25 + 0.5 * float2(map3dSkyHash(grid + 7.1), map3dSkyHash(grid + 3.7));
    float pixel = max(length(fwidth(cells)), 1e-4);
    float spot = 1.0 - smoothstep(0.6, 1.4, length(cells - centre) / pixel);
    colour += half3(0.8h, 0.85h, 1.0h) * half(star * spot * 0.5 * sky.stars.x * (1.0 - disc));
    // Decision 813's later part (AURORA): a curtain over the northern sky,
    // worked as Map3DSky.auroraLight (the owner's geo-scene aurora ribbon).
    if (sky.aurora.x > 0.0 && d.y > 0.0) {
        float around = atan2(d.x, -d.z);
        if (fabs(around) < 1.4) {
            float u = (around / 1.4 + 1.0) * 0.5;
            float t = sky.aurora.y * 0.15;
            const float tau = 6.2831853;
            float foot = 0.19 + sin(u * tau * 2.0 + t * 1.5) * 0.05 + cos(u * tau * 3.5 + t * 0.8) * 0.05 * 0.4;
            float v = (asin(min(d.y, 1.0)) - foot) / 0.42;
            if (v > 0.0 && v < 1.0) {
                float band = sin((v + t * 0.25) * tau) * 0.5 + 0.5;
                half3 tint = mix(half3(0x4C, 0xFF, 0xA6) / 255.0h, half3(0xA0, 0x80, 0xFF) / 255.0h, half(band * v));
                float edge = pow(sin(u * 3.14159265), 0.5) * pow(1.0 - v, 0.5) * smoothstep(0.0, 0.06, v);
                float rays = 0.7 + 0.3 * sin(u * tau * 23.0 + sin(u * tau * 5.0 + t * 0.6) * 2.0);
                colour += tint * half(edge * rays * 0.55 * sky.aurora.x);
            }
        }
    }
    // Decision 349: the haze on the ground (a ray that meets nothing taken
    // 60 km), in the fog's colour, and the picture's finish, as on the city.
    half haze = half(map3dHaze(sky.stars.y, d, 60000.0, sky.stars.z, sky.stars.w));
    // Decision 2259: the haze glows toward a low sun as the ground's fog.
    half3 hazeTint = half3(sky.horizon.rgb + map3dSunScatter(d, map3dSunScatterWay(sky.sun.xyz, sky.sun.w)));
    colour = mix(colour, hazeTint, haze);
    return half4(map3dFinish(colour), 1.0h);
}

// Decision 352: the signs, billboards and LED screens (Web/CityView's
// ads.js, MIT), each an instance as Map3DSign.floats lays it out: its
// middle and kind (0 a poster, 1 a screen, 2 a banner, 3 a word across,
// 4 a word down), half its width toward the reader's right and the
// picture, half its height and the seed, the board's and letters' colours
// (red + green * 256 + blue * 65536) and the minutes after noon it goes
// dark. Beside them, as Map3DSign.clock writes it: the seconds the screens
// run on, the minutes after noon now, and how far from the eye signs are
// drawn. The atlas (Map3DSigns.png, or Japan's Map3DSignsJapan.png, cell for
// cell alike: Map3DSignSheet, Map3DSignAtlas): 8 by 8 cells.
struct Map3DSignIn {
    float4 middle;
    float4 right;
    float4 up;
    float4 colours;
};

struct Map3DSignOut {
    float4 position [[position]];
    float2 at;
    float3 world;
    float3 normal [[flat]];
    float kind [[flat]];
    float picture [[flat]];
    float seed [[flat]];
    float aspect [[flat]];
    half3 board [[flat]];
    half3 letters [[flat]];
    half lit [[flat]];
};

static half3 map3dUnpack(float packed) {
    return half3(float3(fmod(packed, 256.0), fmod(floor(packed / 256.0), 256.0), floor(packed / 65536.0)) / 255.0);
}

vertex Map3DSignOut map3dSignVertex(uint corner [[vertex_id]], uint instance [[instance_id]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                    const device Map3DSignIn *signs [[buffer(2)]], constant float4 &clock [[buffer(3)]]) {
    Map3DSignIn sign = signs[instance];
    // A strip: bottom left, bottom right, top left, top right as read.
    float2 at = float2((corner & 1u) ? 1.0 : 0.0, (corner & 2u) ? 1.0 : 0.0);
    float3 world = sign.middle.xyz + sign.right.xyz * (at.x * 2.0 - 1.0) + sign.up.xyz * (at.y * 2.0 - 1.0);
    Map3DSignOut out;
    out.position = map3dClip(uniforms, world);
    // Too far to read: every corner at one point past the far plane, so
    // nothing is drawn.
    if (distance(sign.middle.xyz, uniforms.eye.xyz) > clock.z) { out.position = float4(0.0, 0.0, -1.0, 1.0); }
    out.at = at;
    out.world = world;
    out.normal = normalize(cross(sign.right.xyz, sign.up.xyz));
    out.kind = sign.middle.w;
    out.picture = sign.right.w;
    out.seed = sign.up.w;
    out.aspect = length(sign.right.xyz) / max(length(sign.up.xyz), 1e-3);
    out.board = map3dUnpack(sign.colours.x);
    out.letters = map3dUnpack(sign.colours.y);
    out.lit = clock.y < sign.colours.z ? 1.0h : 0.0h;
    return out;
}

// A poster's cell (ads.js `poster`), `at` from its bottom left.
static half3 map3dPoster(texture2d<half> atlas, sampler s, float index, float2 at) {
    float i = floor(index + 0.5);
    float2 cell = float2(fmod(i, 8.0), floor(i / 8.0));
    return atlas.sample(s, (cell + clamp(float2(at.x, 1.0 - at.y), 0.004, 0.996)) / 8.0).rgb;
}

// How much of a word's letters cover `at` on a board `aspect` wide for
// each metre high: the word's strip (`shape` wide for each high, at
// `origin`, `size` of the atlas) fitted in the board's middle, the rest
// the board's own colour.
static half map3dWord(texture2d<half> atlas, sampler s, float2 origin, float2 size, float shape, float aspect, float2 at) {
    float2 fitted = aspect > shape ? float2((at.x - 0.5) * aspect / shape + 0.5, at.y) : float2(at.x, (at.y - 0.5) * shape / aspect + 0.5);
    // Sampled everywhere, so the pixels round it keep their mipmaps.
    float inside = step(0.0, min(fitted.x, fitted.y)) * step(max(fitted.x, fitted.y), 1.0);
    return atlas.sample(s, origin + clamp(float2(fitted.x, 1.0 - fitted.y), 0.01, 0.99) * size).r * half(inside);
}

fragment half4 map3dSignFragment(Map3DSignOut in [[stage_in]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                  constant float4 &clock [[buffer(3)]], texture2d<half> atlas [[texture(0)]],
                                  depth2d<float> sunShadow [[texture(1)]]) {
    constexpr sampler s(address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));
    // Read from behind (a blade sign's far side), the right way round.
    float3 normal = in.normal;
    float2 at = in.at;
    if (dot(normal, uniforms.eye.xyz - in.world) < 0.0) {
        normal = -normal;
        at.x = 1.0 - at.x;
    }
    uint kind = uint(in.kind + 0.5);
    half lights = half(uniforms.shade.y);
    half3 colour, base, glow;
    if (kind == 1u) {
        // A screen: the next poster wipes in every few seconds; LED
        // pixels show close up.
        float t = clock.x * 0.16 + in.seed * 9.0, wipe = smoothstep(0.86, 1.0, fract(t));
        float now = fmod(in.picture + floor(t), 24.0), next = fmod(now + 1.0, 24.0);
        colour = mix(map3dPoster(atlas, s, now, at), map3dPoster(atlas, s, next, at), half(step(at.x, wipe)));
        float2 led = fract(at * float2(160.0, 90.0));
        float fine = max(fwidth(at.x * 160.0), fwidth(at.y * 90.0));
        colour *= half(mix(0.72 + 0.5 * step(0.22, led.x) * step(0.22, led.y), 1.0, smoothstep(0.3, 1.0, fine)));
        // Bright by day too; dark once switched off.
        base = colour * 0.35h;
        glow = colour * (0.55h + 0.75h * lights) * in.lit;
    } else if (kind <= 2u) {
        // A neon poster or banner: by day dull glass on a dark board.
        colour = kind == 2u ? map3dPoster(atlas, s, 24.0 + in.picture, float2(at.x / 3.0, at.y)) : map3dPoster(atlas, s, in.picture, at);
        base = mix(colour * 0.55h + 0.03h, colour, lights);
        glow = colour * (0.1h + 1.6h * lights * in.lit);
    } else {
        // A shop's board, its word in its letters' colour, lit from
        // inside after dark until the shop closes.
        float i = floor(in.picture + 0.5), strip = fmod(i, 4.0);
        float across = kind == 3u ? 1.0 : 0.0;
        float index = (kind == 3u ? 32.0 : 48.0) + floor(i / 4.0);
        float2 origin = float2(fmod(index, 8.0), floor(index / 8.0)) / 8.0 + float2(1.0 - across, across) * (strip / 32.0);
        float2 size = kind == 3u ? float2(0.125, 0.03125) : float2(0.03125, 0.125);
        half letter = map3dWord(atlas, s, origin, size, kind == 3u ? 4.0 : 0.25, in.aspect, at);
        colour = mix(in.board, in.letters, letter);
        base = colour;
        glow = colour * (1.1h * lights * in.lit);
    }
    // Decision 370: by day, halfway to the model look's pale grey.
    base = mix(base, mix(base, half3(0.94h, 0.94h, 0.93h), 0.55h), 1.0h - lights);
    Map3DClayShaded clay = map3dApplyClayOverview(base, glow, half4(0.0h), 5.0, 0.0, base, normal.y, uniforms);
    return map3dLit(clay.base, clay.glow, clay.mirrored, normal, in.world, map3dSunSeenImpl(in.world, normal, uniforms, sunShadow, true, false), uniforms);
}


// Decision 617 (NIGHT-GLOW): a soft glow round each light the city already
// lights at night, a square facing the eye added to what is behind it (the
// pipeline adds, tests the depth and writes none). Each spot as
// Map3DGlow.Spot.floats lays it out: its middle (in its model's space) and
// radius, its colour and strength; six corners a spot, drawn over the
// instances its model is drawn with (a train's lamps: one instance, the
// scene's own space). Beside them, as Map3DGlow.axes writes it: the eye's
// right and the city's lights times the peak, the eye's up. Its size and
// strength by distance as Map3DGlow.drawnRadius and strength work them out.
struct Map3DGlowSpot {
    float4 middle;
    float4 colour;
};

struct Map3DGlowAxes {
    float4 right;
    float4 up;
};

struct Map3DGlowOut {
    float4 position [[position]];
    float2 at;
    half3 colour;
};

constant float glowNarrowest = 0.0025;
constant float glowReach = 2400.0;

vertex Map3DGlowOut map3dGlowVertex(uint vertexID [[vertex_id]], uint instance [[instance_id]], const device Map3DGlowSpot *spots [[buffer(0)]],
                                    constant Map3DUniforms &uniforms [[buffer(1)]], const device Map3DInstance *instances [[buffer(2)]],
                                    constant Map3DGlowAxes &axes [[buffer(3)]]) {
    Map3DGlowSpot spot = spots[vertexID / 6u];
    uint corner = vertexID % 6u;
    // Two triangles: 0 1 2, 0 2 3 of the square's corners.
    uint index = corner < 3u ? corner : (corner == 3u ? 0u : corner - 2u);
    float2 at = float2((index == 1u || index == 2u) ? 1.0 : -1.0, index >= 2u ? 1.0 : -1.0);
    float3 world = map3dInstancePoint(instances[instance], spot.middle.xyz);
    float3 toEye = uniforms.eye.xyz - world;
    float far = length(toEye);
    float radius = spot.middle.w;
    float drawn = max(radius, far * glowNarrowest);
    float strength = radius / drawn * smoothstep(radius * 1.2, radius * 3.0, far) * (1.0 - smoothstep(glowReach * 0.6, glowReach, far));
    // Drawn a little toward the eye, clear of the lamp's own housing.
    world += toEye / max(far, 1e-3) * min(drawn * 0.5, far * 0.3);
    world += (axes.right.xyz * at.x + axes.up.xyz * at.y) * drawn;
    // Faded into the fog as the lights are (map3dLit's glow).
    float fog = smoothstep(uniforms.fog.x, uniforms.fog.y, far);
    Map3DGlowOut out;
    out.position = map3dClip(uniforms, world);
    out.at = at;
    out.colour = half3(spot.colour.rgb * (spot.colour.w * strength * axes.right.w * (1.0 - fog * 0.7)));
    // Nothing to draw: every corner past the far plane.
    if (strength <= 0.0 || axes.right.w <= 0.0) { out.position = float4(0.0, 0.0, -1.0, 1.0); }
    return out;
}

// Map3DGlow.falloff: a soft bell, nothing at the edge, a brighter core.
fragment half4 map3dGlowFragment(Map3DGlowOut in [[stage_in]]) {
    float q2 = min(dot(in.at, in.at), 1.0);
    float edge = exp(-4.5);
    float bell = max(0.0, (exp(-4.5 * q2) - edge) / (1.0 - edge)) + 0.35 * exp(-30.0 * q2);
    return half4(in.colour * half(bell), 0.0h);
}

// Decision 617: a sign's glow, its board's square drawn larger round it,
// lit only outside the board (the board is drawn itself): a poster's or a
// screen's picture's own colour on average (its cell's smallest mipmap),
// a shop's board its letters', after dark and while it is lit. `axes`
// carries the city's lights times the peak in right.w.
struct Map3DSignGlowOut {
    float4 position [[position]];
    float2 at;
    float2 board;
    half3 colour;
};

vertex Map3DSignGlowOut map3dSignGlowVertex(uint corner [[vertex_id]], uint instance [[instance_id]], constant Map3DUniforms &uniforms [[buffer(1)]],
                                            const device Map3DSignIn *signs [[buffer(2)]], constant float4 &clock [[buffer(3)]],
                                            constant Map3DGlowAxes &axes [[buffer(4)]], texture2d<half> atlas [[texture(0)]]) {
    Map3DSignIn sign = signs[instance];
    float2 extent = float2(length(sign.right.xyz), length(sign.up.xyz));
    float margin = clamp(extent.y * 0.6 + 0.3, 0.3, 1.6);
    float2 grown = (extent + margin) / max(extent, float2(1e-3));
    float2 at = float2((corner & 1u) ? 1.0 : -1.0, (corner & 2u) ? 1.0 : -1.0) * grown;
    float3 world = sign.middle.xyz + sign.right.xyz * at.x + sign.up.xyz * at.y;
    float3 toEye = uniforms.eye.xyz - sign.middle.xyz;
    float far = length(toEye);
    world += toEye / max(far, 1e-3) * min(0.3, far * 0.1);
    Map3DSignGlowOut out;
    out.position = map3dClip(uniforms, world);
    // In metres from the board's middle; the board's extent size beside.
    out.at = at * extent;
    out.board = extent;
    uint kind = uint(sign.middle.w + 0.5);
    half3 colour;
    if (kind <= 2u) {
        constexpr sampler s(address::clamp_to_edge, filter::linear, mip_filter::linear);
        float i = kind == 2u ? 24.0 + floor(sign.right.w + 0.5) : floor(sign.right.w + 0.5);
        float2 cell = (float2(fmod(i, 8.0), floor(i / 8.0)) + 0.5) / 8.0;
        float lod = max(log2(float(atlas.get_width()) / 8.0), 0.0);
        colour = atlas.sample(s, cell, level(lod)).rgb;
        colour /= max(max(colour.r, max(colour.g, colour.b)), 0.05h);
    } else {
        colour = map3dUnpack(sign.colours.y);
    }
    float lit = clock.y < sign.colours.z ? 1.0 : 0.0;
    float fog = smoothstep(uniforms.fog.x, uniforms.fog.y, far);
    out.colour = colour * half(axes.right.w * 0.7 * lit * (1.0 - fog * 0.7));
    if (lit <= 0.0 || axes.right.w <= 0.0 || far > clock.z) { out.position = float4(0.0, 0.0, -1.0, 1.0); }
    return out;
}

fragment half4 map3dSignGlowFragment(Map3DSignGlowOut in [[stage_in]]) {
    // How far outside the board, metres, against the margin it fades over.
    float2 outside = max(abs(in.at) - in.board, 0.0);
    float d = length(outside);
    float margin = clamp(in.board.y * 0.6 + 0.3, 0.3, 1.6);
    float inside = step(d, 0.0);
    float glow = exp(-3.0 * (d / margin) * (d / margin)) * (1.0 - smoothstep(margin * 0.7, margin, d)) * (1.0 - inside);
    return half4(in.colour * half(glow), 0.0h);
}

// Decision 2375: the trains' lit destination signs, each an instance as
// Map3DTrainBoardInstance lays it out (64 bytes): its middle, half its width
// toward the reader's right and half its height up, metres; the places of
// its text on the picture of dots (a byte each, 256 by 16 dots a place, four
// places a row); the letters' colour and the one behind the kind of service;
// which columns show; how far a text that runs along has run and how many
// columns it is round (0: it stands still); the columns the service's colour
// is behind; and out of 255 how strongly its letters and its plain face
// show, how many of its dots are lit and how bright it is.
struct Map3DTrainBoardIn {
    packed_float3 middle;
    uint slots;
    packed_float3 right;
    uint letters;
    packed_float3 up;
    uint service;
    ushort first;
    ushort count;
    ushort scroll;
    ushort round;
    ushort wordFrom;
    ushort wordTo;
    packed_uchar4 shares;
};

struct Map3DTrainBoardOut {
    float4 position [[position]];
    // In dots from the sign's top left as read.
    float2 at;
    half3 letters [[flat]];
    half3 service [[flat]];
    half3 fogTint [[flat]];
    half fog [[flat]];
    // As Map3DTrainBoardIn's shares, 0 to 1.
    half4 shares [[flat]];
    uint slots [[flat]];
    // first, count, scroll, round; then wordFrom, wordTo.
    uint4 columns [[flat]];
    uint2 word [[flat]];
};

// The board between its dots, a dot that is not lit (some 6 %), and how much
// of a dot's square its lamp covers.
constant half3 boardPanel = {0.012h, 0.012h, 0.014h};
constant half3 boardUnlit = {0.060h, 0.058h, 0.055h};
constant float boardLamp = 0.67;
// From how many dots a pixel the letters give way to the plain face, whatever
// the distance: a sign seen along its train.
constant float2 boardCrowded = {3.0, 6.0};
constant float boardRows = 16.0;

vertex Map3DTrainBoardOut map3dTrainBoardVertex(uint corner [[vertex_id]], uint instance [[instance_id]],
                                                constant Map3DUniforms &uniforms [[buffer(1)]],
                                                constant Map3DTrainBoardIn *boards [[buffer(2)]]) {
    Map3DTrainBoardIn board = boards[instance];
    // A strip: bottom left, bottom right, top left, top right as read.
    float2 at = float2((corner & 1u) ? 1.0 : 0.0, (corner & 2u) ? 1.0 : 0.0);
    float3 middle = float3(board.middle);
    float3 world = middle + float3(board.right) * (at.x * 2.0 - 1.0) + float3(board.up) * (at.y * 2.0 - 1.0);
    Map3DTrainBoardOut out;
    out.position = map3dClip(uniforms, world);
    out.at = float2(at.x * float(board.count), (1.0 - at.y) * boardRows);
    out.letters = half3(unpack_unorm4x8_to_float(board.letters).rgb);
    out.service = half3(unpack_unorm4x8_to_float(board.service).rgb);
    // Its light comes through the fog better than what the sun lights does.
    float3 way = middle - uniforms.eye.xyz;
    float far = length(way);
    float fog = smoothstep(uniforms.fog.x, uniforms.fog.y, far);
    fog = 1.0 - (1.0 - fog) * (1.0 - map3dHaze(uniforms.eye.y, way / max(far, 1e-3), far, uniforms.fog.z, uniforms.fog.w));
    out.fog = half(fog * 0.7);
    out.fogTint = half3(uniforms.fogColor.rgb);
    out.shares = half4(float4(uchar4(board.shares)) / 255.0);
    out.slots = board.slots;
    out.columns = uint4(board.first, board.count, board.scroll, board.round);
    out.word = uint2(board.wordFrom, board.wordTo);
    return out;
}

// One place of the sign, `at` in dots: its lamp's colour or the board's
// between them.
static half3 map3dBoardLamp(float2 at, Map3DTrainBoardOut in, texture2d<half> dots) {
    float2 inside = abs(fract(at) - 0.5);
    half lamp = half(1.0 - smoothstep(0.16, 0.24, length(max(inside - 0.22, 0.0))));
    uint column = in.columns.x + uint(at.x);
    if (in.columns.w > 0u) { column = (column + in.columns.z) % in.columns.w; }
    uint place = (in.slots >> (8u * min(column >> 8u, 3u))) & 0xFFu;
    half lit = dots.read(uint2((place % 4u) * 256u + (column & 255u), (place / 4u) * 16u + uint(at.y))).r;
    bool named = column >= in.word.x && column < in.word.y;
    half3 off = named ? in.service : boardUnlit;
    half3 on = named ? half3(1.0h) : in.letters;
    return mix(boardPanel, mix(off, on, lit), lamp);
}

// Neither the sun's light nor the shadows, the ink look's lines nor the clay
// look's grey: a sign is its own light in all of them.
fragment half4 map3dTrainBoardFragment(Map3DTrainBoardOut in [[stage_in]], texture2d<half> dots [[texture(2)]]) {
    float2 across = dfdx(in.at), down = dfdy(in.at);
    float count = float(in.columns.y);
    // From farther off: as bright as its dots are on average.
    half named = half(float(in.word.y - in.word.x) / max(in.columns.w > 0u ? float(in.columns.w) : count, 1.0));
    half3 plain = mix(mix(boardUnlit, in.letters, in.shares.z), mix(in.service, half3(1.0h), in.shares.z), saturate(named));
    plain = mix(boardPanel, plain, half(boardLamp));
    half crowded = half(smoothstep(boardCrowded.x, boardCrowded.y, max(length(across), length(down))));
    half letters = in.shares.x * (1.0h - crowded);
    half face = in.shares.y + in.shares.x * crowded;
    half3 colour = plain * face;
    if (letters > 0.0h) {
        // Sixteen places over the pixel, so dots smaller than it do not flicker.
        half3 sum = half3(0.0h);
        float2 end = float2(count, boardRows) - 1e-3;
        for (int i = 0; i < 16; i++) {
            float2 step = (float2(float(i & 3), float(i >> 2)) + 0.5) / 4.0 - 0.5;
            sum += map3dBoardLamp(clamp(in.at + across * step.x + down * step.y, float2(0.0), end), in, dots);
        }
        colour += sum / 16.0h * letters;
    }
    half shown = letters + face;
    colour = mix(colour * in.shares.w, in.fogTint * shown, in.fog);
    return half4(map3dFinish(colour / max(shown, 0.004h)) * shown, shown);
}


// PERF_3D_RAIN (2026-10-30): decision 320's rain streaks, drawn last over
// the frame instead of by a SwiftUI Canvas on the main thread. Each streak
// is an instance of four corners (a thin quad), its seed made once
// (Map3DRain.seeds: start across and down as shares of the screen, length
// in points, pace in points a second) and moved here by the clock alone,
// as Map3DRain.streaks does: the start falls and drifts by the slant and
// comes back in at the other edge. The instance after the last streak is
// the lightning, one triangle over the whole screen (corner 3 repeats
// corner 2). Laid out as Map3DRain.uniforms writes it: the screen's width
// and height in points, the seconds and the slant; the streaks' colour and
// opacity; the lightning's; half the line width in points and the count.
// Decision 1285: it also reads the frame's uniforms, the camera's rows and
// the shelter map (below), so a streak stays out from under a roof.
struct Map3DRainUniforms {
    float4 screen;
    float4 colour;
    float4 flash;
    float4 line;
};

struct Map3DRainOut {
    float4 position [[position]];
    half4 colour;
};

// Decision 1285: the camera, as Map3DRain.cameraRows writes it (the sky's
// first four rows): the way it looks, its right and its up, one metre long
// each; half the view's width and height at one metre and how far the
// picture is moved aside.
struct Map3DRainCamera {
    float4 look;
    float4 side;
    float4 up;
    float4 lens;
};

// Decision 1285: how far from the eye a streak is taken to fall, the
// nearest and the farthest, in metres, and the two numbers its seed's start
// is hashed with for where between them (Map3DRain.reach).
constant float2 rainReach = {1.5, 12.0};
constant float2 rainReachHash = {7.31, 3.17};

vertex Map3DRainOut map3dRainVertex(uint corner [[vertex_id]], uint instance [[instance_id]],
                                    constant Map3DUniforms &uniforms [[buffer(1)]],
                                    const device float4 *seeds [[buffer(2)]], constant Map3DRainUniforms &rain [[buffer(3)]],
                                    constant Map3DRainCamera &camera [[buffer(4)]], depth2d<float> sunShadow [[texture(1)]]) {
    Map3DRainOut out;
    if (instance >= uint(rain.line.y)) {
        float2 c = float2(corner == 1 ? 3.0 : -1.0, corner >= 2 ? 3.0 : -1.0);
        // Decision 1285: nearest of all (the streaks are now tested against
        // the scene's depth, and the flash lies over everything).
        out.position = float4(c, 1.0, 1.0);
        out.colour = half4(rain.flash);
        return out;
    }
    float4 seed = seeds[instance];
    float2 size = rain.screen.xy;
    float slant = rain.screen.w;
    float travel = seed.w * rain.screen.z;
    float2 head = float2(fract(seed.x + travel * slant / size.x) * size.x, fract(seed.y + travel / size.y) * size.y);
    float2 along = float2(slant, 1.0) * seed.z;
    float2 side = normalize(float2(1.0, -slant)) * rain.line.x;
    float2 p = head + (corner >= 2 ? along : float2(0.0)) + ((corner & 1) != 0 ? side : -side);
    // Decision 1285: the streaks are a curtain over the screen, but each is
    // taken to fall at a place of its own in the scene, a few metres from
    // the eye along the line of sight through its head. It is drawn at that
    // place's depth and tested against the scene's, so none shows over a
    // wall nearer than it; and it is left out when that place is under a
    // roof (the shelter map: something stands over it), so no rain falls
    // under a platform's canopy or a viaduct. From high over the map every
    // place is in the open air and the rain is as it was.
    float2 screen = float2(head.x / size.x * 2.0 - 1.0, 1.0 - head.y / size.y * 2.0) - camera.lens.zw;
    float3 way = normalize(camera.look.xyz + camera.side.xyz * (screen.x * camera.lens.x) + camera.up.xyz * (screen.y * camera.lens.y));
    float3 place = uniforms.eye.xyz + way * (rainReach.x * pow(rainReach.y / rainReach.x, fract(dot(seed.xy, rainReachHash))));
    float4 clip = map3dClip(uniforms, place);
    float depth = clamp(clip.z / max(clip.w, 1e-6), 0.0, 1.0);
    out.position = float4(p.x / size.x * 2.0 - 1.0, 1.0 - p.y / size.y * 2.0, depth, 1.0);
    out.colour = half4(rain.colour);
    if (uniforms.surface.z > 0.5) {
        float4 at = uniforms.sunMatrix * float4(place, 1.0);
        if (max(abs(at.x), abs(at.y)) < 1.0 && at.z > 0.0 && at.z < 1.0) {
            constexpr sampler s(coord::normalized, filter::nearest, address::clamp_to_edge);
            float2 uv = float2(at.x * 0.5 + 0.5, 0.5 - at.y * 0.5);
            // Every corner at one point past the far plane: nothing drawn.
            if (sunShadow.sample(s, uv, level(0)) < at.z - uniforms.sunShadow.w) { out.position = float4(0.0, 0.0, -1.0, 1.0); }
        }
    }
    return out;
}

fragment half4 map3dRainFragment(Map3DRainOut in [[stage_in]]) {
    return in.colour;
}

// Decision 1971: air past the edges of the picture from a train's cab above
// 120 km/h, one triangle over the screen (map3dSkyVertex) drawn after the
// scene and before the cab's interior, so its posts and desk stand in front.
// Laid out as Map3DSpeedSense.airRows writes it.
struct Map3DAirUniforms {
    float4 flow;     // x = the most it covers, y = lines run past (0..airCells), z = width over height, w = a pixel's height (the screen's is 2)
    float4 centre;   // xy = where the track ahead vanishes, z = no nearer the middle than this, w = in full from here
    float4 colour;   // rgb
};

// The ways out from the middle a line may take and the share of them that
// has one at a time; how many lines run past before the count starts over;
// how much farther out a whole turn of a line reaches (in natural logs).
constant float airWays = 84.0;
constant float airShare = 0.34;
constant float airCells = 64.0;
constant float airTurn = 0.9;

fragment half4 map3dAirFragment(Map3DSkyOut in [[stage_in]], constant Map3DAirUniforms &air [[buffer(3)]]) {
    // Clear round the picture's middle and round where the track vanishes.
    float2 from = in.screen - air.centre.xy;
    float mask = smoothstep(air.centre.z, air.centre.w, min(length(in.screen), length(from)));
    if (mask <= 0.0) { return half4(0.0h); }
    float2 at = float2(from.x * air.flow.z, from.y);
    float reach = length(at);
    float turn = (atan2(at.y, at.x) / (2.0 * M_PI_F) + 0.5) * airWays;
    float way = min(floor(turn), airWays - 1.0);
    // What runs past goes outward: the same line is farther out later.
    float run = air.flow.y - log(max(reach, 1e-4)) / airTurn + hash12(float2(way, 3.7));
    float cell = floor(run), along = run - cell;
    cell -= airCells * floor(cell / airCells);
    float on = step(1.0 - airShare, hash12(float2(way + 11.3, cell)));
    float middle = 0.3 + 0.4 * hash12(float2(way + 29.1, cell + 5.0));
    float off = abs(turn - way - middle) * (2.0 * M_PI_F / airWays) * reach;
    float wide = max(0.004 * reach, air.flow.w);
    float streak = (1.0 - smoothstep(0.4 * wide, 1.4 * wide, off)) * smoothstep(0.05, 0.45, along) * (1.0 - smoothstep(0.6, 0.95, along));
    return half4(half3(air.colour.rgb), half(min(air.flow.x * mask * on * streak, air.flow.x)));
}

// MARK: - 3D Cab Interior, Animated Wipers & Windshield Raindrops (Decision 1186)
// Written strictly with cross-platform standard vertex/fragment math (no Metal-only
// features) so the exact algorithm ports cleanly to Filament/Vulkan on Android.

struct Map3DCabUniforms {
    float4x4 cabViewProjection; // Eye-origin cab projection mapped into reversed-Z [0.991, 1.0]
    float4 cabBasisForward;     // xyz = world forward axis, w = night/tunnel illumination factor (0..1)
    float4 cabBasisLeft;        // xyz = world left axis, w = liquid rain intensity (0..1.5)
    float4 cabEyeOffset;        // xyz = driver eye offset in cab model space (m), w = elapsed seconds
    float4 sunDirection;        // xyz = world sun direction, w = wiperActive (0 or 1)
    float4 sunColor;            // rgb = sun light colour
    float4 ambientSky;          // rgb = sky ambient colour
    float4 ambientGround;       // rgb = ground ambient colour
    float4 colourGrade;         // rgb = scene temperature grade
    float4 glassOrigin;         // xyz = bottom-right windshield corner in cab space, w = glass width (m)
    float4 glassTopDelta;       // xyz = vector from bottom-right to top-right in cab space, w = glass height (m)
    float4 wiper0;              // x = pivot u (m), y = pivot v (m), z = blade length (m), w = angle (rad)
    float4 wiper1;              // x = pivot u (m), y = pivot v (m), z = blade length (m), w = angle (rad)
    float4 wiperFlags;          // x = topHung0, y = topHung1, z = returningStroke (0/1), w = maxSweep (rad)
};

struct Map3DCabVertexOut {
    float4 position [[position]];
    float3 worldNormal;
    float3 eyeRelativePos;
    half4 color;
    half isLamp;
};

vertex Map3DCabVertexOut map3dCabVertex(Map3DVertexIn in [[stage_in]],
                                        constant Map3DCabUniforms &cab [[buffer(1)]]) {
    float3 delta = in.position - cab.cabEyeOffset.xyz;
    float3 forward = cab.cabBasisForward.xyz;
    float3 left = cab.cabBasisLeft.xyz;
    float3 worldOffset = forward * delta.x + left * delta.y + float3(0.0, delta.z, 0.0);
    float3 worldNormal = normalize(forward * in.normal.x + left * in.normal.y + float3(0.0, in.normal.z, 0.0));

    Map3DCabVertexOut out;
    out.position = cab.cabViewProjection * float4(worldOffset, 1.0);
    out.worldNormal = worldNormal;
    out.eyeRelativePos = worldOffset;
    out.color = half4(in.color);
    // Map3DVertex.glowing stores -2.0 in texture.z (`layer`)
    out.isLamp = in.texture.z < -1.5 && in.texture.z > -2.5 ? 1.0h : 0.0h;
    return out;
}

fragment half4 map3dCabFragment(Map3DCabVertexOut in [[stage_in]],
                                 constant Map3DCabUniforms &cab [[buffer(1)]]) {
    half3 base = in.color.rgb;
    float3 n = normalize(in.worldNormal);
    float3 sunDir = normalize(cab.sunDirection.xyz);
    float3 viewDir = normalize(-in.eyeRelativePos);

    // Sun + sky/ground hemisphere + gentle night/tunnel interior console readability fill.
    half sunDot = half(max(dot(n, sunDir), 0.0));
    half hemi = half(n.y * 0.5 + 0.5);
    half3 ambient = mix(half3(cab.ambientGround.rgb), half3(cab.ambientSky.rgb), hemi);
    half rim = half(abs(dot(n, viewDir)));
    half nightMix = clamp(half(cab.cabBasisForward.w), 0.0h, 1.0h);
    half3 interiorDome = half3(0.16h, 0.165h, 0.18h) * (0.25h + 0.75h * nightMix) * (0.60h + 0.40h * rim);
    half3 light = ambient * (0.72h + 0.28h * rim) + half3(cab.sunColor.rgb) * (sunDot * 0.85h) + interiorDome;

    half3 lit = base * light * mix(half3(cab.colourGrade.rgb), half3(1.0h), 0.35h);
    if (in.isLamp > 0.5h) {
        lit = mix(lit, base * (0.85h + 0.55h * nightMix), 0.55h + 0.35h * nightMix);
    }
    return half4(clamp(lit, 0.0h, 1.0h), 1.0h);
}

struct Map3DWindshieldOut {
    float4 position [[position]];
    float2 uv;
    float2 metricPos;
    float3 worldNormal;
    float3 viewDir;
};

vertex Map3DWindshieldOut map3dWindshieldVertex(uint corner [[vertex_id]],
                                                constant Map3DCabUniforms &cab [[buffer(1)]]) {
    // Triangle strip corners: (0,0), (1,0), (0,1), (1,1).
    float u = (corner & 1u) != 0u ? 1.0 : 0.0;
    float v = corner >= 2u ? 1.0 : 0.0;
    // Across edge in cab space is +Y (right -> left) of length cab.glassOrigin.w.
    float3 cabPos = cab.glassOrigin.xyz + float3(0.0, cab.glassOrigin.w * u, 0.0) + cab.glassTopDelta.xyz * v;
    float3 delta = cabPos - cab.cabEyeOffset.xyz;
    float3 forward = cab.cabBasisForward.xyz;
    float3 left = cab.cabBasisLeft.xyz;
    float3 worldOffset = forward * delta.x + left * delta.y + float3(0.0, delta.z, 0.0);

    float3 cabUp = normalize(cab.glassTopDelta.xyz);
    float3 cabRight = float3(0.0, -1.0, 0.0);
    float3 cabNormal = normalize(cross(cabRight, cabUp));
    float3 worldNormal = normalize(forward * cabNormal.x + left * cabNormal.y + float3(0.0, cabNormal.z, 0.0));

    Map3DWindshieldOut out;
    out.position = cab.cabViewProjection * float4(worldOffset, 1.0);
    out.uv = float2(u, v);
    out.metricPos = float2(u * cab.glassOrigin.w, v * cab.glassTopDelta.w);
    out.worldNormal = worldNormal;
    out.viewDir = normalize(-worldOffset);
    return out;
}

static float2 map3dCabHash22(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

static float3 map3dWindshieldDropLayer(float2 metricPos, float scale, float time, float fallSpeed) {
    float2 gridScale = float2(scale, scale * 0.45);
    float2 st = metricPos * gridScale;
    float2 id = floor(st);
    float2 local = fract(st) - 0.5;
    float2 h = map3dCabHash22(id);

    float phase = fract(time * fallSpeed + h.y + id.x * 0.17);
    float life = smoothstep(0.0, 0.12, phase) * smoothstep(1.0, 0.78, phase);
    float dropY = 0.42 - 0.84 * phase;
    float dropX = (h.x - 0.5) * 0.48 + 0.07 * sin(dropY * 9.0 + h.x * 6.28318);
    float2 delta = float2((local.x - dropX) * 1.4, (local.y - dropY) * 0.85);
    float dist = length(delta);
    float radius = 0.16 + 0.07 * h.x;
    float drop = smoothstep(radius, radius * 0.25, dist) * life;

    // Subtle trail streak trailing above the sliding droplet.
    float trailWidth = smoothstep(0.08, 0.01, abs(local.x - dropX));
    float trailLen = smoothstep(dropY, min(0.48, dropY + 0.42), local.y) * (1.0 - smoothstep(min(0.48, dropY + 0.42), 0.50, local.y));
    float trail = trailWidth * trailLen * 0.38 * life;

    float2 grad = drop > 0.01 ? normalize(delta + float2(1e-4, 1e-4)) * drop : float2(0.0);
    return float3(max(drop, trail), grad.x, grad.y);
}

static float map3dWiperClearMask(float2 metricPos, float4 wiper, float topHung, float returning, float maxSweep, float active) {
    if (active < 0.5 || wiper.z <= 0.01) { return 1.0; }
    float2 delta = metricPos - wiper.xy;
    float r = length(delta);
    if (r < wiper.z * 0.12 || r > wiper.z * 1.03) { return 1.0; }

    float minA = topHung > 0.5 ? -maxSweep : -0.62;
    float maxA = topHung > 0.5 ? 0.62 : maxSweep;
    float theta = topHung > 0.5 ? atan2(delta.x, -delta.y) : atan2(delta.x, delta.y);
    if (theta < minA - 0.04 || theta > maxA + 0.04) { return 1.0; }

    float uPixel = clamp((theta - minA) / max(0.01, maxA - minA), 0.0, 1.0);
    float uBlade = clamp((wiper.w - minA) / max(0.01, maxA - minA), 0.0, 1.0);
    // Outward sweep moves park -> far (decreasing u when topHung, increasing u when bottom-mounted).
    bool sweepsUpwardInU = (topHung > 0.5) ? (returning > 0.5) : (returning < 0.5);
    float behind = sweepsUpwardInU ? (uBlade - uPixel) : (uPixel - uBlade);
    if (behind >= 0.0) {
        return mix(0.05, 0.58, clamp(behind, 0.0, 1.0));
    }
    return mix(0.58, 1.0, clamp(-behind, 0.0, 1.0));
}

fragment half4 map3dWindshieldFragment(Map3DWindshieldOut in [[stage_in]],
                                        constant Map3DCabUniforms &cab [[buffer(1)]]) {
    float rain = clamp(cab.cabBasisLeft.w, 0.0, 1.5);
    float time = cab.cabEyeOffset.w;
    half nightMix = clamp(half(cab.cabBasisForward.w), 0.0h, 1.0h);

    // Very subtle glass sheen along edge Fresnel so clean dry glass barely dims outdoors.
    float fresnel = pow(1.0 - clamp(abs(dot(normalize(in.worldNormal), normalize(in.viewDir))), 0.0, 1.0), 3.0);
    half3 glassColor = mix(half3(cab.ambientSky.rgb), half3(0.75h, 0.86h, 0.96h), 0.45h);
    half glassAlpha = half(mix(0.015, 0.075, fresnel)) * mix(1.0h, 0.45h, nightMix);

    if (rain <= 0.01) {
        return half4(glassColor, glassAlpha);
    }

    float intensityScale = clamp(rain / 1.25, 0.25, 1.25);
    float3 layerA = map3dWindshieldDropLayer(in.metricPos, 8.0, time, 0.34 + 0.22 * intensityScale);
    float3 layerB = map3dWindshieldDropLayer(in.metricPos + float2(0.37, 0.19), 15.0, time * 1.15, 0.18 + 0.14 * intensityScale);

    float wipe0 = map3dWiperClearMask(in.metricPos, cab.wiper0, cab.wiperFlags.x, cab.wiperFlags.z, cab.wiperFlags.w, cab.sunDirection.w);
    float wipe1 = map3dWiperClearMask(in.metricPos, cab.wiper1, cab.wiperFlags.y, cab.wiperFlags.z, cab.wiperFlags.w, cab.sunDirection.w);
    float wipeMask = min(wipe0, wipe1);

    float dropMask = clamp((layerA.x * 0.90 + layerB.x * 0.65) * intensityScale * wipeMask, 0.0, 1.0);
    float2 refractedGrad = (layerA.yz * 0.7 + layerB.yz * 0.45) * wipeMask;

    float3 sunDir = normalize(cab.sunDirection.xyz);
    float3 glintVec = normalize(float3(refractedGrad.x, refractedGrad.y, 1.0));
    half spec = half(pow(max(dot(glintVec, normalize(float3(sunDir.x, max(sunDir.y, 0.25), 0.75))), 0.0), 10.0));
    half3 beadColor = mix(half3(cab.ambientSky.rgb) * 0.85h + half3(0.18h, 0.22h, 0.26h), half3(cab.sunColor.rgb) + half3(0.45h), spec * 0.65h);

    half3 finalColor = mix(glassColor, beadColor, half(clamp(dropMask * 1.2, 0.0, 1.0)));
    half finalAlpha = clamp(glassAlpha + half(dropMask * 0.48), 0.0h, 0.65h);
    return half4(finalColor, finalAlpha);
}

// Decision 1189 (TRAIN-SIM-STEAM-RODS): Cross-platform standard vertex/fragment
// steam exhaust plume for steam locomotives (CT273 & Duplex Steam). Uses only
// portable billboard quad expansion, standard trigonometry, exponential falloff,
// and straight alpha blending — zero Metal-only features so Filament/Vulkan can
// port directly. Each puff is 3 x float4 (48 bytes), matching Map3DSteamExhaust.Puff.
struct Map3DSteamPuff {
    float4 centreRadius;
    float4 colourOpacity;
    float4 meta;
};

struct Map3DSteamAxes {
    float4 right;
    float4 up;
};

struct Map3DSteamPuffOut {
    float4 position [[position]];
    float2 at;
    float3 world;
    half4 colourOpacity [[flat]];
    float4 meta [[flat]];
};

vertex Map3DSteamPuffOut map3dSteamPuffVertex(uint vertexID [[vertex_id]],
                                              const device Map3DSteamPuff *puffs [[buffer(0)]],
                                              constant Map3DUniforms &uniforms [[buffer(1)]],
                                              constant Map3DSteamAxes &axes [[buffer(3)]]) {
    Map3DSteamPuff puff = puffs[vertexID / 6u];
    uint corner = vertexID % 6u;
    uint index = corner < 3u ? corner : (corner == 3u ? 0u : corner - 2u);
    float2 at = float2((index == 1u || index == 2u) ? 1.0 : -1.0, index >= 2u ? 1.0 : -1.0);
    float radius = puff.centreRadius.w;
    float3 world = puff.centreRadius.xyz + (axes.right.xyz * at.x + axes.up.xyz * at.y) * radius;
    Map3DSteamPuffOut out;
    out.position = map3dClip(uniforms, world);
    out.at = at;
    out.world = world;
    out.colourOpacity = half4(puff.colourOpacity);
    out.meta = puff.meta;
    if (radius <= 0.0 || puff.colourOpacity.a <= 0.001) {
        out.position = float4(0.0, 0.0, -1.0, 1.0);
    }
    return out;
}

fragment half4 map3dSteamPuffFragment(Map3DSteamPuffOut in [[stage_in]],
                                        constant Map3DUniforms &uniforms [[buffer(1)]]) {
    float r = length(in.at);
    float angle = atan2(in.at.y, in.at.x);
    float lobe = 1.0 + 0.14 * cos(angle * 3.0 + in.meta.y) + 0.08 * sin(angle * 5.0 - in.meta.y * 1.7);
    float warped = r / lobe;
    float edge = 1.0 - smoothstep(0.45, 1.0, warped);
    float core = exp(-2.6 * warped * warped);
    half density = half(clamp(edge * (0.55 + 0.45 * core), 0.0, 1.0));

    // Gentle miniature hemisphere shading (bright sunlit top, softly shaded underside).
    half vertical = half(clamp(in.at.y * 0.5 + 0.5, 0.0, 1.0));
    half3 skyLight = half3(uniforms.ambientSky.rgb) * (0.72h + 0.24h * vertical);
    half sunLift = clamp(half(uniforms.sunDirection.y), 0.0h, 1.0h) * (0.20h + 0.30h * vertical);
    half3 light = skyLight + half3(uniforms.sunColor.rgb) * sunLift;
    half nightDimFactor = half(mix(1.0, 0.55, map3dNightFall(uniforms.shade.y)));
    half3 colour = in.colourOpacity.rgb * light * nightDimFactor;

    float far = distance(in.world, uniforms.eye.xyz);
    half fog = half(smoothstep(uniforms.fog.x, uniforms.fog.y, far));
    colour = mix(colour, half3(uniforms.fogColor.rgb), fog * 0.75h);
    half alpha = density * in.colourOpacity.a * (1.0h - fog * 0.85h);
    return half4(clamp(colour, 0.0h, 1.0h), clamp(alpha, 0.0h, 1.0h));
}

// Decision 2013 (Map3DNewYearFireworks): the fireworks' stars, each an
// instance of a small spindle of eight triangles, long the way it flies,
// bright at its tip and clear at its tail, laid over what is behind it (the
// pipeline tests the depth and writes none). Laid out as Map3DNewYearFireworks.Star.floats
// writes it: its middle and half its width; from its middle to its tip and
// how bright; its colour.
struct Map3DFireworkStar {
    float4 middle;
    float4 along;
    float4 colour;
};

struct Map3DFireworkOut {
    float4 position [[position]];
    half4 colour;
};

vertex Map3DFireworkOut map3dFireworkVertex(uint vertexID [[vertex_id]], uint instance [[instance_id]],
                                            const device Map3DFireworkStar *stars [[buffer(0)]],
                                            constant Map3DUniforms &uniforms [[buffer(1)]]) {
    Map3DFireworkStar star = stars[instance];
    // Triangle 0 to 3 round the tip, 4 to 7 round the tail; its corner 0 is
    // the end, 1 and 2 two neighbours of the four round the middle.
    uint triangle = vertexID / 3u, corner = vertexID % 3u;
    float end = triangle < 4u ? 1.0 : -1.0;
    float3 ahead = normalize(star.along.xyz);
    float3 aside = normalize(cross(ahead, abs(ahead.y) < 0.9 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0)));
    float3 across = cross(ahead, aside);
    uint side = (triangle + corner) % 4u;
    float3 rim = side == 1u ? aside : side == 2u ? across : side == 3u ? -aside : -across;
    float3 world = star.middle.xyz + (corner == 0u ? star.along.xyz * end : rim * star.middle.w + star.along.xyz * 0.45);
    float far = distance(world, uniforms.eye.xyz);
    float fog = smoothstep(uniforms.fog.x, uniforms.fog.y, far);
    float bright = corner == 0u && end < 0.0 ? 0.0 : 1.0;
    Map3DFireworkOut out;
    out.position = map3dClip(uniforms, world);
    // Never cut by the far plane (0): at its nearest side, behind all else.
    out.position.z = max(out.position.z, out.position.w * 1e-7);
    // Laid over the picture, not added to it: the night sky would turn a
    // gold star green.
    out.colour = half4(half3(star.colour.rgb), 0.85h) * half(star.along.w * bright * (1.0 - fog * 0.5));
    return out;
}

fragment half4 map3dFireworkFragment(Map3DFireworkOut in [[stage_in]]) {
    return in.colour;
}
