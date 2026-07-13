enum MetalShaderSource {
    static let map = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    struct MapUniforms {
        float2 viewportSize;
        float2 textureSize;
        float2 center;
        float zoom;
        uint projection;
        float yaw;
        float pitch;
        float time;
        float padding;
    };

    vertex VertexOut mapFullscreenVertex(uint vertexID [[vertex_id]]) {
        const float2 positions[] = {
            float2(-1.0,  1.0),
            float2(-1.0, -1.0),
            float2( 1.0,  1.0),
            float2( 1.0, -1.0)
        };
        const float2 coordinates[] = {
            float2(0.0, 0.0),
            float2(0.0, 1.0),
            float2(1.0, 0.0),
            float2(1.0, 1.0)
        };

        VertexOut output;
        output.position = float4(positions[vertexID], 0.0, 1.0);
        output.uv = coordinates[vertexID];
        return output;
    }

    float4 sourceOver(float4 destination, float4 source) {
        float outputAlpha = source.a + destination.a * (1.0 - source.a);
        if (outputAlpha < 0.0001) {
            return float4(0.0);
        }
        float3 outputRGB = (
            source.rgb * source.a
            + destination.rgb * destination.a * (1.0 - source.a)
        ) / outputAlpha;
        return float4(outputRGB, outputAlpha);
    }

    float4 sampleMap(
        float2 uv,
        texture2d<float> baseTexture,
        texture2d<float> overlayTexture,
        texture2d<float> activityTexture,
        texture2d<float> pointerTexture,
        sampler mapSampler
    ) {
        float4 color = baseTexture.sample(mapSampler, uv);
        color = sourceOver(color, overlayTexture.sample(mapSampler, uv));
        color = sourceOver(color, activityTexture.sample(mapSampler, uv));
        color = sourceOver(color, pointerTexture.sample(mapSampler, uv));
        return color;
    }

    float3 rotateX(float3 value, float angle) {
        float sine = sin(angle);
        float cosine = cos(angle);
        return float3(
            value.x,
            value.y * cosine - value.z * sine,
            value.y * sine + value.z * cosine
        );
    }

    float3 rotateY(float3 value, float angle) {
        float sine = sin(angle);
        float cosine = cos(angle);
        return float3(
            value.x * cosine + value.z * sine,
            value.y,
            -value.x * sine + value.z * cosine
        );
    }

    float starNoise(float2 value) {
        value = fract(value * float2(123.34, 456.21));
        value += dot(value, value + 45.32);
        return fract(value.x * value.y);
    }

    float4 spaceBackground(float2 viewUV, constant MapUniforms &uniforms) {
        float2 centered = viewUV - 0.5;
        float vignette = 1.0 - smoothstep(0.15, 0.8, length(centered));
        float3 color = mix(float3(0.004, 0.007, 0.016), float3(0.018, 0.028, 0.055), vignette);

        float2 starCell = floor(viewUV * uniforms.viewportSize / 2.0);
        float star = step(0.9975, starNoise(starCell));
        float twinkle = 0.65 + 0.35 * sin(uniforms.time * 1.7 + starNoise(starCell + 17.0) * 6.28318);
        color += star * twinkle * float3(0.55, 0.68, 1.0);
        return float4(color, 1.0);
    }

    fragment float4 mapFragment(
        VertexOut input [[stage_in]],
        constant MapUniforms &uniforms [[buffer(0)]],
        texture2d<float> baseTexture [[texture(0)]],
        texture2d<float> overlayTexture [[texture(1)]],
        texture2d<float> activityTexture [[texture(2)]],
        texture2d<float> pointerTexture [[texture(3)]]
    ) {
        constexpr sampler mapSampler(
            coord::normalized,
            address::clamp_to_edge,
            min_filter::linear,
            mag_filter::linear,
            mip_filter::none
        );

        float viewportAspect = uniforms.viewportSize.x / max(uniforms.viewportSize.y, 1.0);
        float mapAspect = uniforms.textureSize.x / max(uniforms.textureSize.y, 1.0);

        if (uniforms.projection == 0) {
            float2 fittedSize = float2(1.0);
            if (viewportAspect > mapAspect) {
                fittedSize.x = mapAspect / viewportAspect;
            } else {
                fittedSize.y = viewportAspect / mapAspect;
            }

            float2 mapUV = uniforms.center + (input.uv - 0.5) / (fittedSize * uniforms.zoom);
            bool outside = mapUV.x < 0.0 || mapUV.x > 1.0 || mapUV.y < 0.0 || mapUV.y > 1.0;
            if (outside) {
                return spaceBackground(input.uv, uniforms);
            }
            return sampleMap(
                mapUV,
                baseTexture,
                overlayTexture,
                activityTexture,
                pointerTexture,
                mapSampler
            );
        }

        float2 spherePoint = (input.uv - 0.5) * 2.0;
        spherePoint.x *= viewportAspect;
        float sphereRadius = 0.72 * uniforms.zoom;
        spherePoint /= max(sphereRadius, 0.001);
        float radiusSquared = dot(spherePoint, spherePoint);
        float4 background = spaceBackground(input.uv, uniforms);

        if (radiusSquared > 1.025) {
            return background;
        }

        float z = sqrt(max(0.0, 1.0 - radiusSquared));
        float3 cameraNormal = normalize(float3(spherePoint.x, -spherePoint.y, z));
        float3 worldNormal = rotateY(rotateX(cameraNormal, uniforms.pitch), uniforms.yaw);
        float longitude = atan2(worldNormal.x, worldNormal.z) / (2.0 * M_PI_F) + 0.5;
        longitude = fract(longitude + 1.0);
        float latitude = acos(clamp(worldNormal.y, -1.0, 1.0)) / M_PI_F;

        float4 surface = sampleMap(
            float2(longitude, latitude),
            baseTexture,
            overlayTexture,
            activityTexture,
            pointerTexture,
            mapSampler
        );

        float3 lightDirection = normalize(float3(-0.38, 0.55, 0.74));
        float diffuse = max(dot(cameraNormal, lightDirection), 0.0);
        float halfLambert = 0.28 + 0.72 * diffuse;
        float rim = pow(1.0 - max(cameraNormal.z, 0.0), 2.4);
        float specular = pow(max(dot(reflect(-lightDirection, cameraNormal), float3(0.0, 0.0, 1.0)), 0.0), 42.0);

        float3 litColor = surface.rgb * halfLambert;
        litColor += specular * 0.11;
        litColor = mix(litColor, float3(0.20, 0.48, 0.95), rim * 0.34);

        float edgeWidth = max(fwidth(radiusSquared) * 1.5, 0.001);
        float globeAlpha = 1.0 - smoothstep(1.0 - edgeWidth, 1.0 + edgeWidth, radiusSquared);
        float atmosphereOuter = 1.0 - smoothstep(0.93, 1.025, radiusSquared);
        float atmosphereInner = 1.0 - smoothstep(0.82, 0.98, radiusSquared);
        float atmosphere = max(atmosphereOuter - atmosphereInner, 0.0);
        float3 result = mix(background.rgb, litColor, globeAlpha);
        result += float3(0.12, 0.34, 0.85) * atmosphere * 0.28;
        return float4(result, 1.0);
    }
    """#
}
