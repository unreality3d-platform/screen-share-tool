// Shows shared video with its original colours. Unity receives the video as linear when it is
// sRGB, so in Linear projects ScreenShareSurface turns on _DecodeVideo while video is showing.
// Undo ACES Tone Mapping is for projects whose camera uses ACES: it keeps slides from going grey.
Shader "Screen Share/Screen Share Surface"
{
    Properties
    {
        [MainTexture] _BaseMap ("Screen", 2D) = "white" {}
        [MainColor] _BaseColor ("Tint", Color) = (1, 1, 1, 1)
        [Toggle(_UNDO_ACES)] _UndoAces ("Undo ACES Tone Mapping", Float) = 0
        _WhiteLevel ("White Level (with Undo ACES)", Range(0.7, 0.97)) = 0.9
        [Enum(UnityEngine.Rendering.CullMode)] _Cull ("Cull", Float) = 2
        [HideInInspector] _DecodeVideo ("Decode Video", Float) = 0
    }
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "Queue"="Geometry" "IgnoreProjector"="True" }
        Cull [_Cull]

        HLSLINCLUDE
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
        #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/Color.hlsl"

        TEXTURE2D(_BaseMap);
        SAMPLER(sampler_BaseMap);

        CBUFFER_START(UnityPerMaterial)
            float4 _BaseMap_ST;
            half4 _BaseColor;
            float _UndoAces;
            float _WhiteLevel;
            float _Cull;
            float _DecodeVideo;
        CBUFFER_END

        struct Attributes
        {
            float4 positionOS : POSITION;
            float3 normalOS : NORMAL;
            float2 uv : TEXCOORD0;
            UNITY_VERTEX_INPUT_INSTANCE_ID
        };

        struct Varyings
        {
            float4 positionCS : SV_POSITION;
            float2 uv : TEXCOORD0;
            half3 normalWS : TEXCOORD1;
            half fogFactor : TEXCOORD2;
            UNITY_VERTEX_OUTPUT_STEREO
        };

        Varyings Vert(Attributes input)
        {
            Varyings output;
            UNITY_SETUP_INSTANCE_ID(input);
            UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);
            output.positionCS = TransformObjectToHClip(input.positionOS.xyz);
            output.uv = TRANSFORM_TEX(input.uv, _BaseMap);
            output.normalWS = TransformObjectToWorldNormal(input.normalOS);
            output.fogFactor = ComputeFogFactor(output.positionCS.z);
            return output;
        }

        // Inverse of the approximate ACES path in AcesTonemap (Color.hlsl), without its
        // small adjustments for strongly saturated reds.
        float3 InverseAces(float3 display)
        {
            const float3 toLuma = float3(0.272229, 0.674082, 0.0536895);
            const float3x3 toAP1 = float3x3(
                0.61319, 0.33951, 0.04737,
                0.07021, 0.91634, 0.01345,
                0.02062, 0.10957, 0.86961);
            const float3x3 fromAP1 = float3x3(
                1.70505, -0.62179, -0.08326,
                -0.13026, 1.14080, -0.01055,
                -0.02400, -0.12897, 1.15297);

            float3 y = mul(toAP1, display);
            float luma = dot(y, toLuma);
            y = max(0.0, luma + (y - luma) / 0.93);
            y *= pow(max(luma, 1e-5), 1.0 / 0.9811 - 1.0);
            y = min(y, 0.96);

            float3 a = 1.0 - 0.983729 * y;
            float3 b = 0.0245786 - 0.4329510 * y;
            float3 c = -0.000090537 - 0.238081 * y;
            float3 x = (-b + sqrt(b * b - 4.0 * a * c)) / (2.0 * a);

            luma = dot(x, toLuma);
            x = luma + (x - luma) / 0.96;
            return max(0.0, mul(fromAP1, x));
        }
        ENDHLSL

        Pass
        {
            Name "Unlit"
            Tags { "LightMode"="UniversalForwardOnly" }

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_instancing
            #pragma multi_compile_fog
            #pragma shader_feature_local_fragment _UNDO_ACES

            half4 Frag(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                float3 color = SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, input.uv).rgb;

                #ifndef UNITY_COLORSPACE_GAMMA
                if (_DecodeVideo > 0.5)
                    color = SRGBToLinear(color);
                #endif

                color *= _BaseColor.rgb;

                #if defined(_UNDO_ACES) && !defined(UNITY_COLORSPACE_GAMMA)
                color = InverseAces(saturate(color) * SRGBToLinear(_WhiteLevel.xxx));
                #endif

                return half4(MixFog(color, input.fogFactor), 1.0);
            }
            ENDHLSL
        }

        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode"="DepthOnly" }
            ColorMask R

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment FragDepth
            #pragma multi_compile_instancing

            half FragDepth(Varyings input) : SV_Target
            {
                return input.positionCS.z;
            }
            ENDHLSL
        }

        Pass
        {
            Name "DepthNormalsOnly"
            Tags { "LightMode"="DepthNormalsOnly" }

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment FragNormals
            #pragma multi_compile_instancing

            half4 FragNormals(Varyings input) : SV_Target
            {
                return half4(normalize(input.normalWS), 0.0);
            }
            ENDHLSL
        }
    }
}
