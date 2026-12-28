#include <metal_stdlib>
using namespace metal;

// Bake the four blink poses in one pass. The input artwork already includes
// its lighting. All samples and outputs use premultiplied alpha.
struct Eyes {
    float4 left;
    float4 right;
};

kernel void bake_kuma_blink(texture2d<float, access::read> source [[texture(0)]],
                            texture2d<float, access::write> atlas [[texture(1)]],
                            constant Eyes &eyes [[buffer(0)]],
                            uint2 pos [[thread_position_in_grid]]) {
    if (pos.x >= atlas.get_width() || pos.y >= atlas.get_height()) return;
    uint width = source.get_width();
    uint2 pixel = uint2(pos.x % width, pos.y);
    float4 color = source.read(pixel);
    uint pose = pos.x / width;
    if (pose != 0) {
        float2 uv = (float2(pixel) + 0.5) / float2(width, source.get_height());
        float blink = float(pose) / 3.0;
        for (int i = 0; i < 2; ++i) {
            float4 eye = i == 0 ? eyes.left : eyes.right;
            if (eye.z == 0.0) continue;
            float2 d = (uv - eye.xy) / eye.zw;
            float r2 = dot(d, d);
            if (r2 >= 1.4) continue;

            float lid = mix(-1.25, 1.50, blink) - d.x * d.x * 0.14;
            float cover = (1.0 - smoothstep(0.96, 1.38, r2))
                        * (1.0 - smoothstep(lid - 0.16, lid + 0.18, d.y));
            // Sample beside the eye so the lid never picks up the pupil or headband.
            uint x0 = uint((eye.x - 1.25 * eye.z) * width);
            uint x1 = uint((eye.x + 1.25 * eye.z) * width);
            float3 fur = mix(source.read(uint2(x0, pixel.y)).rgb,
                             source.read(uint2(x1, pixel.y)).rgb,
                             smoothstep(-1.25, 1.25, d.x));
            float dist = (d.y - min(0.22 - d.x * d.x * 0.30, lid)) * 4.0;
            float lash = exp(-dist * dist) * (1.0 - smoothstep(0.45, 0.95, abs(d.x)))
                       * smoothstep(0.22, 0.80, blink);
            float3 eyelid = mix(fur, float3(0.14, 0.16, 0.21), lash * 0.82);
            color.rgb = mix(color.rgb, eyelid * color.a, cover);
        }
    }
    atlas.write(color, pos);
}
