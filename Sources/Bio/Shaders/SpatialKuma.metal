#include <metal_stdlib>
using namespace metal;

struct SpatialUniforms {
    float2 tilt;
    float2 dragOffset;
    float2 gaze;
    float time;
    float breathSpeed;
    float squish;
    float blink;
    float moodBlend;
    float isDark;
    float moodIndex;
    float hoverGlow;
    float4 eyeL;
    float4 eyeR;
    float4 prevEyeL;
    float4 prevEyeR;
};

struct VSOut {
    float4 pos [[position]];
    float2 uv;
};

vertex VSOut vertex_spatial_kuma(uint vid [[vertex_id]]) {
    constexpr float2 coords[4] = {
        float2(-1.0,  1.0),
        float2( 1.0,  1.0),
        float2(-1.0, -1.0),
        float2( 1.0, -1.0)
    };
    constexpr float2 uvs[4] = {
        float2(0.0, 0.0),
        float2(1.0, 0.0),
        float2(0.0, 1.0),
        float2(1.0, 1.0)
    };
    VSOut out;
    out.pos = float4(coords[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

static float4 evalSpatialBear(
    float2 baseUV,
    texture2d<float> colTex,
    texture2d<float> mapTex,
    sampler s,
    constant SpatialUniforms &u,
    float4 eyeL,
    float4 eyeR
) {
    float2 p = (baseUV - 0.5) * 1.14;
    p -= u.dragOffset * 0.42;

    // Genuine 3D perspective foreshortening along tilt axes!
    float persp = 1.0 / (1.0 + p.x * u.tilt.x * 0.14 + p.y * u.tilt.y * 0.12);
    p *= persp;

    // Tactile jelly poke squash & stretch!
    float sqY = clamp(1.0 + u.squish * 0.12, 0.78, 1.24);
    float sqX = 1.0 / sqrt(sqY);
    p.x *= sqX;
    p.y *= sqY;

    float2 startUV = p + 0.5;

    // 8-Step Volumetric Parallax Occlusion Heightfield Raymarch (TRUE 3D DEPTH!)
    // Foreground features (snout, MacBook, headphones, front paws, ice cube) have higher depth (b -> 1.0)
    // and shift dynamically in 3D parallax over background ears/torso — Apple Spatial Photo style!
    float2 parallaxVec = float2(-u.tilt.x, -u.tilt.y) * 0.058;
    float2 curUV = startUV + parallaxVec * 0.45;
    float2 stepUV = -parallaxVec / 8.0;
    float layerDepth = 1.0;
    float dStep = 1.0 / 8.0;
    float prevDiff = 0.0;
    float2 prevUV = curUV;

    for (int i = 0; i < 8; i++) {
        float h = mapTex.sample(s, curUV).b;
        float diff = layerDepth - h;
        if (diff <= 0.0) {
            float denom = max(0.0001, prevDiff - diff);
            float t = clamp(prevDiff / denom, 0.0, 1.0);
            curUV = mix(prevUV, curUV, t);
            break;
        }
        prevUV = curUV;
        prevDiff = diff;
        curUV += stepUV;
        layerDepth -= dStep;
    }

    float4 colSample = colTex.sample(s, curUV);
    float alpha = colSample.a;
    if (alpha < 0.01) {
        return float4(0.0);
    }

    float3 rgb = colSample.rgb;
    float4 mapSample = mapTex.sample(s, curUV);
    float3 N = normalize(float3(mapSample.r * 2.0 - 1.0, mapSample.g * 2.0 - 1.0, 0.68));
    float depth = mapSample.b;
    float gloss = mapSample.a;

    // Living Pixel-Calibrated Eyes (Seamless Porcelain Eyelid Blink + Cursor Gaze Sparkle!)
    float4 eyes[2] = { eyeL, eyeR };
    for (int e = 0; e < 2; e++) {
        float4 ey = eyes[e];
        if (ey.z <= 0.001) continue;
        float2 d = (curUV - ey.xy) / ey.zw;
        float r2 = dot(d, d);
        if (r2 < 1.45) {
            float lum = dot(rgb, float3(0.299, 0.587, 0.114));

            // Subtle living cursor-tracking specular catchlight inside glossy dark eye
            if (u.blink < 0.65 && lum < 0.34 && r2 < 0.85) {
                float2 glPos = ey.xy + float2(u.gaze.x * ey.z * 0.34 - ey.z * 0.22,
                                              u.gaze.y * ey.w * 0.28 - ey.w * 0.24);
                float gDist = length((curUV - glPos) / float2(ey.z * 0.38, ey.w * 0.38));
                float sparkle = smoothstep(1.0, 0.15, gDist) * (1.0 - u.blink) * 0.52;
                rgb = min(float3(1.0), rgb + float3(sparkle));
            }

            // Smooth snow-white porcelain eyelid sweeping cleanly down over 100% of the dark eye!
            if (u.blink > 0.01 && r2 < 1.40) {
                float eyeMask = smoothstep(1.38, 0.96, r2);
                float lidY = mix(-1.25, 1.18, u.blink) - d.x * d.x * 0.14;
                float covered = smoothstep(lidY + 0.18, lidY - 0.16, d.y) * eyeMask;
                if (covered > 0.005) {
                    float2 furUV = curUV - float2(0.0, ey.w * 1.75);
                    float3 furCol = colTex.sample(s, furUV).rgb;
                    // Gentle happy curved closed-lash arc along eyelid edge (stays strictly inside eye width)
                    float lashY = min(0.58, lidY);
                    float lash = exp(-pow((d.y - lashY) * 4.8, 2.0))
                               * smoothstep(0.95, 0.45, abs(d.x))
                               * smoothstep(0.22, 0.80, u.blink);
                    float3 lidCol = mix(furCol, float3(0.14, 0.16, 0.21), lash * 0.82);
                    rgb = mix(rgb, lidCol, covered);
                }
            }
        }
    }

    // Real-Time Normal-Mapped 3-Point Studio Lighting + Specular Gloss Sweep!
    float3 V = normalize(float3(u.tilt.x * 0.42, -u.tilt.y * 0.42, 1.0));
    float3 L = normalize(float3(-0.45 + u.tilt.x * 0.95, 0.55 - u.tilt.y * 0.85, 0.92));
    float3 H = normalize(L + V);

    float ndl = dot(N, L);
    float baseNdl = dot(N, normalize(float3(-0.45, 0.55, 0.92)));
    float shadeDelta = (ndl - baseNdl) * (0.14 + 0.10 * u.hoverGlow);
    rgb *= (1.0 + shadeDelta);

    float specPow = mix(18.0, 62.0, gloss);
    float spec = pow(max(0.0, dot(N, H)), specPow) * gloss * (0.28 + 0.24 * u.hoverGlow);
    float3 specTint = mix(float3(1.0), float3(0.84, 0.93, 1.0), smoothstep(0.6, 0.95, gloss));
    rgb += specTint * spec;

    float fresnel = pow(1.0 - max(0.0, dot(N, V)), 2.8);
    float rimStrength = mix(0.08, 0.19, u.isDark) * (0.65 + 0.55 * u.hoverGlow);
    rgb += float3(0.84, 0.91, 1.0) * fresnel * rimStrength * (0.55 + 0.45 * depth);

    rgb = clamp(rgb, 0.0, 1.0);
    return float4(rgb * alpha, alpha);
}

fragment float4 fragment_spatial_kuma(
    VSOut in [[stage_in]],
    constant SpatialUniforms &u [[buffer(0)]],
    texture2d<float> curCol [[texture(0)]],
    texture2d<float> curMap [[texture(1)]],
    texture2d<float> prevCol [[texture(2)]],
    texture2d<float> prevMap [[texture(3)]],
    sampler s [[sampler(0)]]
) {
    // Dynamic counter-shifting soft floor contact shadow underneath Kuma!
    float2 shPos = in.uv - float2(0.50 + u.dragOffset.x * 0.22 - u.tilt.x * 0.04, 0.895);
    shPos.x /= 0.30;
    shPos.y /= 0.055;
    float shAlpha = smoothstep(1.0, 0.08, length(shPos)) * mix(0.11, 0.36, u.isDark);
    float4 outCol = float4(float3(0.02, 0.03, 0.05) * shAlpha, shAlpha);

    float4 bear = evalSpatialBear(in.uv, curCol, curMap, s, u, u.eyeL, u.eyeR);
    if (u.moodBlend < 0.995) {
        float4 prevBear = evalSpatialBear(in.uv, prevCol, prevMap, s, u, u.prevEyeL, u.prevEyeR);
        float t = smoothstep(0.0, 1.0, u.moodBlend);
        bear = mix(prevBear, bear, t);
    }

    return bear + outCol * (1.0 - bear.a);
}
