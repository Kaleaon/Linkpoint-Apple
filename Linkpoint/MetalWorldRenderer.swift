// Linkpoint for iOS — Native MetalKit 3D world viewport renderer (.metalReduced tier).
//
// First-party Apple frameworks only (`Metal`, `MetalKit`, `UIKit`, `SwiftUI`):
// renders procedural sky dome, vertex-colored lit terrain, lit 3D prims + avatar
// proxy, and worn HUD overlays driven by `CameraRigCouplingState` and bounded by
// `SwapChainLifecyclePolicy` (1.2 s flush budget, CADisplayLink stop before suspend).
//
// Guarded with `#if canImport(UIKit) && canImport(MetalKit)` so `Package.swift`
// pure-Swift unit tests compile cleanly without UIKit or MetalKit.

#if (canImport(UIKit) || canImport(AppKit)) && canImport(MetalKit)
    import Foundation
    import Metal
    import MetalKit
    import QuartzCore
    import simd
    import SwiftUI
    #if canImport(UIKit)
        import UIKit
    #elseif canImport(AppKit)
        import AppKit
    #endif

    // MARK: - SwapChain Token (bound to SwapChainLifecyclePolicy)

    /// Reference-type token representing an attached `CAMetalLayer` swapchain for
    /// `SwapChainLifecyclePolicy<MetalSwapChainToken>`.
    final class MetalSwapChainToken {
        weak var layer: CAMetalLayer?
        var isRetired: Bool = false

        init(layer: CAMetalLayer?) {
            self.layer = layer
        }
    }

    // MARK: - Metal Uniforms (shared Swift / MSL layout)

    private struct MetalFrameUniforms {
        var viewProjection: simd_float4x4
        var invViewProjection: simd_float4x4
        var cameraPosition: SIMD4<Float>
        var sunDirection: SIMD4<Float>
        var sunColor: SIMD4<Float>
        var zenithColor: SIMD4<Float>
        var horizonColor: SIMD4<Float>
        var groundColor: SIMD4<Float>
        /// (timeSeconds, waterHeight, fogDensity, fresnelScale)
        var timeAndWater: SIMD4<Float>
        /// (fogR, fogG, fogB, fresnelOffset)
        var waterFogColor: SIMD4<Float>
        /// (waveDir1.x, waveDir1.y, waveDir2.x, waveDir2.y)
        var waterWaveDirs: SIMD4<Float>
        /// Client-only studio light world position and radius (x, y, z, radiusMeters)
        var studioLightPosAndRadius: SIMD4<Float>
        /// Client-only studio light linear RGB and intensity (r, g, b, intensity; 0 disables)
        var studioLightColorAndIntensity: SIMD4<Float>
    }

    private struct MetalModelUniforms {
        var modelMatrix: simd_float4x4
        var tintColor: SIMD4<Float>
        /// (repeatU, repeatV, offsetU, offsetV)
        var uvRepeatOffset: SIMD4<Float>
        /// (rotationRad, hasTexture, fullbright, alphaCutoff)
        var uvFlags: SIMD4<Float>
    }

    // MARK: - Inline Metal Shading Language Source

    private let kMetalWorldShaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct FrameUniforms {
        float4x4 viewProjection;
        float4x4 invViewProjection;
        float4 cameraPosition;
        float4 sunDirection;
        float4 sunColor;
        float4 zenithColor;
        float4 horizonColor;
        float4 groundColor;
        float4 timeAndWater;
        float4 waterFogColor;
        float4 waterWaveDirs;
        float4 studioLightPosAndRadius;
        float4 studioLightColorAndIntensity;
    };

    struct ModelUniforms {
        float4x4 modelMatrix;
        float4 tintColor;
        float4 uvRepeatOffset;
        float4 uvFlags;
    };

    struct HudUniforms {
        float4 rectNdc;
        float4 fillColor;
        float4 borderColor;
        float4 flags;
    };

    struct LitVertexIn {
        float3 position [[attribute(0)]];
        float3 normal   [[attribute(1)]];
        float4 color    [[attribute(2)]];
        float2 uv       [[attribute(3)]];
    };

    struct LitVertexOut {
        float4 position [[position]];
        float3 worldNormal;
        float3 worldPos;
        float4 color;
        float2 uv;
        uint instanceIndex [[flat]];
    };

    // --- 1. Procedural Sky Pass (world-ray gradient + sun disc, depth write off) ---

    struct SkyVertexOut {
        float4 position [[position]];
        float2 ndc;
    };

    vertex SkyVertexOut skyVertexShader(uint vid [[vertex_id]]) {
        float2 pos[3] = {
            float2(-1.0, -1.0),
            float2( 3.0, -1.0),
            float2(-1.0,  3.0)
        };
        SkyVertexOut out;
        out.position = float4(pos[vid], 0.9999, 1.0);
        out.ndc = pos[vid];
        return out;
    }

    fragment float4 skyFragmentShader(
        SkyVertexOut in [[stage_in]],
        constant FrameUniforms& frame [[buffer(0)]]
    ) {
        float4 nearWorld = frame.invViewProjection * float4(in.ndc, 0.0, 1.0);
        float4 farWorld  = frame.invViewProjection * float4(in.ndc, 1.0, 1.0);
        float3 rayDir = normalize((farWorld.xyz / max(farWorld.w, 1e-5)) - (nearWorld.xyz / max(nearWorld.w, 1e-5)));

        float elev = clamp(rayDir.z, -1.0, 1.0);
        float3 skyCol;
        if (elev >= 0.0) {
            float t = pow(clamp(elev, 0.0, 1.0), 0.55);
            skyCol = mix(frame.horizonColor.rgb, frame.zenithColor.rgb, t);
        } else {
            float t = clamp(-elev * 2.5, 0.0, 1.0);
            skyCol = mix(frame.horizonColor.rgb, frame.groundColor.rgb, t);
        }

        float3 sunDir = normalize(frame.sunDirection.xyz);
        float sunDot = max(dot(rayDir, sunDir), 0.0);
        float sunDisc = smoothstep(0.9965, 0.9992, sunDot);
        float sunGlow = pow(sunDot, 24.0) * 0.28;
        skyCol += frame.sunColor.rgb * (sunDisc * 1.15 + sunGlow);

        return float4(skyCol, 1.0);
    }

    // --- 2. Textured Lit Terrain, Prim & Avatar Pass ---

    vertex LitVertexOut worldLitVertexShader(
        LitVertexIn in [[stage_in]],
        constant FrameUniforms& frame [[buffer(1)]],
        const device ModelUniforms* models [[buffer(2)]],
        uint instanceId [[instance_id]]
    ) {
        const device ModelUniforms& model = models[instanceId];
        LitVertexOut out;
        float4 worldPos = model.modelMatrix * float4(in.position, 1.0);
        out.position = frame.viewProjection * worldPos;
        out.worldPos = worldPos.xyz;
        float3x3 upper = float3x3(
            model.modelMatrix[0].xyz,
            model.modelMatrix[1].xyz,
            model.modelMatrix[2].xyz
        );
        out.worldNormal = normalize(upper * in.normal);
        out.color = in.color * model.tintColor;
        out.uv = in.uv;
        out.instanceIndex = instanceId;
        return out;
    }

    fragment float4 worldLitFragmentShader(
        LitVertexOut in [[stage_in]],
        constant FrameUniforms& frame [[buffer(0)]],
        const device ModelUniforms* models [[buffer(1)]],
        texture2d<float> baseColorTex [[texture(0)]],
        sampler linearSampler [[sampler(0)]]
    ) {
        const device ModelUniforms& model = models[in.instanceIndex];
        float4 baseCol = in.color;
        if (model.uvFlags.y > 0.5) {
            float2 centered = in.uv - float2(0.5, 0.5);
            float c = cos(model.uvFlags.x);
            float s = sin(model.uvFlags.x);
            float2 rotated = float2(centered.x * c - centered.y * s, centered.x * s + centered.y * c) + float2(0.5, 0.5);
            float2 uv = rotated * model.uvRepeatOffset.xy + model.uvRepeatOffset.zw;
            float4 texel = baseColorTex.sample(linearSampler, uv);
            baseCol *= texel;
        }

        if (model.uvFlags.w > 0.0 && baseCol.a < model.uvFlags.w) {
            discard_fragment();
        }

        float3 lit;
        if (model.uvFlags.z > 0.5) {
            lit = baseCol.rgb;
        } else {
            float3 n = normalize(in.worldNormal);
            float3 l = normalize(frame.sunDirection.xyz);
            float ndotl = max(dot(n, l), 0.0);

            // Hemisphere ambient (sky from +Z, ground bounce from -Z)
            float hemi = n.z * 0.5 + 0.5;
            float3 ambient = mix(frame.groundColor.rgb * 0.65, frame.horizonColor.rgb * 0.58, hemi);
            float3 diffuse = frame.sunColor.rgb * ndotl * 0.85;
            if (frame.studioLightColorAndIntensity.w > 0.001) {
                float3 toLight = frame.studioLightPosAndRadius.xyz - in.worldPos;
                float lightDist = length(toLight);
                float radius = max(frame.studioLightPosAndRadius.w, 0.5);
                if (lightDist < radius) {
                    float3 lightDir = toLight / max(lightDist, 1e-4);
                    float ndotlStudio = max(dot(n, lightDir), 0.0);
                    float normDist = clamp(lightDist / radius, 0.0, 1.0);
                    float atten = (1.0 - normDist * normDist);
                    atten = atten * atten;
                    diffuse += frame.studioLightColorAndIntensity.rgb
                        * (frame.studioLightColorAndIntensity.w * ndotlStudio * atten);
                }
            }
            lit = baseCol.rgb * (ambient + diffuse);
        }

        // Subtle atmospheric horizon fog
        float dist = length(in.worldPos - frame.cameraPosition.xyz);
        float fogFactor = clamp((dist - 48.0) / 220.0, 0.0, 0.72);
        float3 finalCol = mix(lit, frame.horizonColor.rgb, fogFactor);
        return float4(finalCol, baseCol.a);
    }

    // --- 3. Animated Region & Water-Prim Pass (alpha-blended, depth test on, depth write off) ---

    vertex LitVertexOut waterVertexShader(
        LitVertexIn in [[stage_in]],
        constant FrameUniforms& frame [[buffer(1)]],
        constant ModelUniforms& model [[buffer(2)]]
    ) {
        LitVertexOut out;
        float4 worldPos = model.modelMatrix * float4(in.position, 1.0);
        out.position = frame.viewProjection * worldPos;
        out.worldPos = worldPos.xyz;
        out.worldNormal = float3(0.0, 0.0, 1.0);
        out.color = in.color * model.tintColor;
        out.uv = in.uv;
        out.instanceIndex = 0;
        return out;
    }

    fragment float4 waterFragmentShader(
        LitVertexOut in [[stage_in]],
        constant FrameUniforms& frame [[buffer(0)]]
    ) {
        float t = frame.timeAndWater.x;
        float2 p = in.worldPos.xy;
        float2 d1 = frame.waterWaveDirs.xy;
        float2 d2 = frame.waterWaveDirs.zw;

        // Analytic four-wave ripple normal
        float w1 = sin(dot(p, d1) * 0.65 + t * 1.45);
        float w2 = cos(dot(p, d2) * 0.92 - t * 1.15);
        float w3 = sin((p.x * 0.42 - p.y * 0.78) + t * 1.9);
        float w4 = cos((p.x * 1.18 + p.y * 0.55) - t * 2.2);
        float3 n = normalize(float3((w1 + w3 * 0.6) * 0.06, (w2 + w4 * 0.6) * 0.06, 1.0));

        float3 viewVec = normalize(frame.cameraPosition.xyz - in.worldPos);
        float ndotv = max(dot(n, viewVec), 0.0);
        float fresnel = clamp(frame.waterFogColor.w + frame.timeAndWater.w * pow(1.0 - ndotv, 3.0), 0.12, 0.94);

        float3 skyRefl = mix(frame.horizonColor.rgb, frame.zenithColor.rgb, clamp(0.25 + (1.0 - ndotv) * 0.5, 0.0, 1.0));
        float3 deepCol = frame.waterFogColor.rgb * in.color.rgb;
        float3 waterCol = mix(deepCol, skyRefl, fresnel);

        // Sun specular glint
        float3 sunDir = normalize(frame.sunDirection.xyz);
        float3 halfVec = normalize(sunDir + viewVec);
        float spec = pow(max(dot(n, halfVec), 0.0), 96.0) * 0.85;
        waterCol += frame.sunColor.rgb * spec;

        float dist = length(in.worldPos - frame.cameraPosition.xyz);
        float fogFactor = clamp((dist - 56.0) / 220.0, 0.0, 0.78);
        float3 finalCol = mix(waterCol, frame.horizonColor.rgb, fogFactor);
        float alpha = clamp(mix(0.68, 0.94, fresnel) * in.color.a, 0.35, 0.96);
        return float4(finalCol, alpha);
    }

    // --- 4. Worn HUD Overlay Pass (2D orthographic textured card + border) ---

    struct HudVertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex HudVertexOut hudOverlayVertexShader(
        uint vid [[vertex_id]],
        constant HudUniforms& hud [[buffer(0)]]
    ) {
        float2 uvs[6] = {
            float2(0.0, 0.0), float2(1.0, 0.0), float2(1.0, 1.0),
            float2(0.0, 0.0), float2(1.0, 1.0), float2(0.0, 1.0)
        };
        float2 uv = uvs[vid];
        float x = mix(hud.rectNdc.x, hud.rectNdc.z, uv.x);
        float y = mix(hud.rectNdc.y, hud.rectNdc.w, uv.y);
        HudVertexOut out;
        out.position = float4(x, y, 0.0, 1.0);
        out.uv = uv;
        return out;
    }

    fragment float4 hudOverlayFragmentShader(
        HudVertexOut in [[stage_in]],
        constant HudUniforms& hud [[buffer(0)]],
        texture2d<float> hudTex [[texture(0)]],
        sampler hudSampler [[sampler(0)]]
    ) {
        float edge = min(min(in.uv.x, 1.0 - in.uv.x), min(in.uv.y, 1.0 - in.uv.y));
        float borderMask = 1.0 - smoothstep(0.015, 0.032, edge);
        float4 fillCol = hud.fillColor;
        if (hud.flags.x > 0.5) {
            float2 sampleUv = float2(in.uv.x, 1.0 - in.uv.y);
            fillCol = hudTex.sample(hudSampler, sampleUv);
        }
        return mix(fillCol, hud.borderColor, borderMask);
    }
    """

    // MARK: - Native MetalKit World Render Engine

    /// Weak-referencing `NSObject` proxy for `CADisplayLink` and `MTKViewDelegate`
    /// so `MetalWorldRenderEngine` avoids `CADisplayLink` retain cycles and
    /// `BaseWorldRenderEngine` stays a pure-Swift class.
    private final class MetalViewportProxy: NSObject, MTKViewDelegate {
        weak var engine: MetalWorldRenderEngine?

        init(engine: MetalWorldRenderEngine) {
            self.engine = engine
        }

        #if canImport(UIKit)
            @objc func handleDisplayLinkTick(_ link: CADisplayLink) {
                _ = link
                engine?.handleDisplayTick()
            }
        #endif

        @objc func handleTimerTick(_ timer: Timer) {
            _ = timer
            engine?.handleDisplayTick()
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            engine?.mtkView(view, drawableSizeWillChange: size)
        }

        func draw(in view: MTKView) {
            engine?.draw(in: view)
        }
    }

    /// Cache key for per-prim GPU geometry (`PrimVolume` parameters or cached mesh/sculpt asset).
    private struct PrimGeometryCacheKey: Hashable {
        var sculptAssetId: UUID?
        var sculptRevision: UInt64
        var pathCurve: Int
        var profileCurve: Int
        var pathBegin: Float
        var pathEnd: Float
        var pathScaleX: Float
        var pathScaleY: Float
        var shearX: Float
        var shearY: Float
        var twist: Float
        var twistBegin: Float
        var radiusOffset: Float
        var taperX: Float
        var taperY: Float
        var revolutions: Float
        var skew: Float
        var profileBegin: Float
        var profileEnd: Float
        var profileHollow: Float

        init(prim: WorldRenderPrim, sculptRevision: UInt64 = 0) {
            self.sculptAssetId = prim.sculptAssetId
            self.sculptRevision = sculptRevision
            let p = prim.primParams
            self.pathCurve = p.pathCurve
            self.profileCurve = p.profileCurve
            self.pathBegin = p.pathBegin
            self.pathEnd = p.pathEnd
            self.pathScaleX = p.pathScaleX
            self.pathScaleY = p.pathScaleY
            self.shearX = p.shearX
            self.shearY = p.shearY
            self.twist = p.twist
            self.twistBegin = p.twistBegin
            self.radiusOffset = p.radiusOffset
            self.taperX = p.taperX
            self.taperY = p.taperY
            self.revolutions = p.revolutions
            self.skew = p.skew
            self.profileBegin = p.profileBegin
            self.profileEnd = p.profileEnd
            self.profileHollow = p.profileHollow
        }
    }

    private struct MetalSubmeshBuffers {
        let faceIndex: Int
        let vertexBuffer: MTLBuffer
        let indexBuffer: MTLBuffer
        let indexCount: Int
    }

    private struct MetalWaterPrimBuffers {
        let vertexBuffer: MTLBuffer
        let indexBuffer: MTLBuffer
    }

    private struct MetalSkinnedSubmeshBuffers {
        let faceIndex: Int
        var vertexBuffer: MTLBuffer
        var vertexCapacity: Int
        var indexBuffer: MTLBuffer
        var indexCapacity: Int
        var indexCount: Int
    }

    private struct MetalSkinnedMeshCacheEntry {
        var sculptAssetId: UUID
        var sculptRevision: UInt64
        var appliedPoseRevision: Int64
        var submeshes: [MetalSkinnedSubmeshBuffers]
    }

    private struct MetalBatchKey: Hashable {
        let vertexBufferId: ObjectIdentifier
        let indexBufferId: ObjectIdentifier
        let indexCount: Int
        let textureId: ObjectIdentifier
    }

    private struct MetalBatchResources {
        let vertexBuffer: MTLBuffer
        let indexBuffer: MTLBuffer
        let indexCount: Int
        let texture: MTLTexture
    }

    /// Native `MetalKit` implementation of `WorldRenderEngine` supporting both
    /// full `.metal` (60 FPS on Metal 3) and `.metalReduced` (30 FPS degraded tier).
    final class MetalWorldRenderEngine: BaseWorldRenderEngine {
        enum InitError: LocalizedError {
            case metalUnavailable
            case commandQueueCreationFailed
            case shaderCompilationFailed(String)
            case pipelineCreationFailed(String)

            var errorDescription: String? {
                switch self {
                case .metalUnavailable:
                    return "No Metal GPU device is available."
                case .commandQueueCreationFailed:
                    return "Failed to create Metal command queue."
                case .shaderCompilationFailed(let msg):
                    return "Metal shader compilation failed: \(msg)"
                case .pipelineCreationFailed(let msg):
                    return "Metal pipeline creation failed: \(msg)"
                }
            }
        }

        let device: MTLDevice
        private let commandQueue: MTLCommandQueue
        private let skyPipeline: MTLRenderPipelineState
        private let worldLitPipeline: MTLRenderPipelineState
        private let waterPipeline: MTLRenderPipelineState
        private let skyDepthState: MTLDepthStencilState
        private let worldDepthState: MTLDepthStencilState
        private let waterDepthState: MTLDepthStencilState
        private let hudDepthState: MTLDepthStencilState
        private let linearSampler: MTLSamplerState
        private let whiteTexture: MTLTexture

        // Dynamic terrain heightfield buffers (rebuilt when `currentRegionTerrainHeights` updates)
        private var terrainVertexBuffer: MTLBuffer
        private var terrainIndexBuffer: MTLBuffer
        private var terrainIndexCount: Int
        private var lastTerrainFingerprint: Int = 0

        // Region water plane buffers (lifted to `waterState.waterHeight` via model matrix)
        private let regionWaterVertexBuffer: MTLBuffer
        private let regionWaterIndexBuffer: MTLBuffer
        private let regionWaterIndexCount: Int

        // Per-channel articulated avatar rig buffers (`WorldAvatarRigBuilder` + `BakedTextureChannel`)
        private let standingAvatarSubmeshes: [MetalSubmeshBuffers]
        private let flyingAvatarSubmeshes: [MetalSubmeshBuffers]
        // Dynamic self-avatar per-channel buffers rebuilt within one frame when shape preview or self-poser overrides change
        private var customSelfAvatarSubmeshes: [MetalSubmeshBuffers] = []
        private var customSelfAvatarRigRevision: UInt64 = 0
        private var customSelfAvatarIsFlying: Bool = false

        // Reused per-object CPU-skinned vertex/index buffer pool (avoids per-frame heap allocations)
        private var skinnedMeshCache: [Int64: MetalSkinnedMeshCacheEntry] = [:]

        // Fallback unit cube buffers (used only if a custom mesh is degenerate)
        private let cubeVertexBuffer: MTLBuffer
        private let cubeIndexBuffer: MTLBuffer
        private let cubeIndexCount: Int

        // Per-prim GPU geometry cache (`PrimVolume` + cached mesh/sculpt geometry)
        private var primMeshCache: [PrimGeometryCacheKey: [MetalSubmeshBuffers]] = [:]
        private static let maxCachedPrimMeshes = 256

        // Cached per-water-prim GPU vertex/index buffer pairs (synced in `syncLiveScene`, zero per-frame allocs)
        private var waterPrimBufferCache = WaterPrimBufferCache<MetalWaterPrimBuffers>()

        // Triple-buffered `.storageModeShared` instance uniform ring synchronized by a 3-slot semaphore
        private static let maxInFlightFrames = 3
        private let inFlightSemaphore = DispatchSemaphore(value: maxInFlightFrames)
        private var instanceRingBuffers: [MTLBuffer?] = Array(repeating: nil, count: maxInFlightFrames)
        private var instanceRingCapacities: [Int] = Array(repeating: 0, count: maxInFlightFrames)
        private var currentRingSlot: Int = 0
        private var batchBuilder = InstancedDrawBatchBuilder<MetalBatchKey, MetalModelUniforms>()
        private var batchResources: [MetalBatchKey: MetalBatchResources] = [:]
        private var frameInstanceStaging: [MetalModelUniforms] = []

        // Texture streaming & GPU upload cache (`SharedRenderResourcePool` + `SharedTextureStreamer`)
        private let resourcePool = SharedRenderResourcePool(maxTexturePoolBytes: 48 * 1024 * 1024)
        // Cycle-525 budget + single monotonic nanoClock (G-525-1):
        // gates pumpAndUploadTextures by count/bytes/time/scene.
        private let textureUploadCoordinator = TextureUploadFrameCoordinator()
        private var gpuTextures: [UUID: MTLTexture] = [:]
        private static let maxResidentGpuTextures = 192
        private static let maxGpuTextureUploadsPerFrame = 4

        private weak var mtkView: MTKView?
        #if canImport(UIKit)
            private var displayLink: CADisplayLink?
        #else
            private var displayTimer: Timer?
        #endif
        private lazy var viewportProxy = MetalViewportProxy(engine: self)
        private var deferredDrainWorkItem: DispatchWorkItem?
        private let inFlightGroup = DispatchGroup()
        private let startUptimeNs: UInt64 = DispatchTime.now().uptimeNanoseconds

        private lazy var swapChainPolicy: SwapChainLifecyclePolicy<MetalSwapChainToken> = {
            SwapChainLifecyclePolicy(
                flushAndWait: { [weak self] timeoutNs in
                    guard let self else { return true }
                    let clampedNs = max(timeoutNs, 0)
                    let result = self.inFlightGroup.wait(
                        timeout: .now() + .nanoseconds(Int(clampedNs))
                    )
                    return result == .success
                },
                destroySwapChain: { token in
                    token.isRetired = true
                    token.layer = nil
                },
                scheduleDeferredDrain: { [weak self] delayMs in
                    self?.scheduleDeferredSwapChainDrain(delayMs: delayMs)
                },
                cancelDeferredDrain: { [weak self] in
                    self?.deferredDrainWorkItem?.cancel()
                    self?.deferredDrainWorkItem = nil
                }
            )
        }()

        private var started = false
        private var destroyed = false
        private var lastFrameNs: Int64 = 0
        private var fpsWindowStartNs: Int64 = 0
        private var fpsFrameCount: Int = 0
        private var lifecycleObservers: [NSObjectProtocol] = []

        init(requestedBackend: RenderBackend = .metalReduced) throws {
            guard let device = MTLCreateSystemDefaultDevice() else {
                throw InitError.metalUnavailable
            }
            guard let queue = device.makeCommandQueue() else {
                throw InitError.commandQueueCreationFailed
            }
            self.device = device
            self.commandQueue = queue

            let library: MTLLibrary
            do {
                library = try device.makeLibrary(source: kMetalWorldShaderSource, options: nil)
            } catch {
                throw InitError.shaderCompilationFailed(error.localizedDescription)
            }

            // Vertex descriptor matching `WorldLitVertex`
            let vertexDescriptor = MTLVertexDescriptor()
            vertexDescriptor.attributes[0].format = .float3
            vertexDescriptor.attributes[0].offset = MemoryLayout<WorldLitVertex>.offset(of: \.position) ?? 0
            vertexDescriptor.attributes[0].bufferIndex = 0
            vertexDescriptor.attributes[1].format = .float3
            vertexDescriptor.attributes[1].offset = MemoryLayout<WorldLitVertex>.offset(of: \.normal) ?? 16
            vertexDescriptor.attributes[1].bufferIndex = 0
            vertexDescriptor.attributes[2].format = .float4
            vertexDescriptor.attributes[2].offset = MemoryLayout<WorldLitVertex>.offset(of: \.color) ?? 32
            vertexDescriptor.attributes[2].bufferIndex = 0
            vertexDescriptor.attributes[3].format = .float2
            vertexDescriptor.attributes[3].offset = MemoryLayout<WorldLitVertex>.offset(of: \.uv) ?? 48
            vertexDescriptor.attributes[3].bufferIndex = 0
            vertexDescriptor.layouts[0].stride = MemoryLayout<WorldLitVertex>.stride
            vertexDescriptor.layouts[0].stepFunction = .perVertex

            let colorFormat: MTLPixelFormat = .bgra8Unorm
            let depthFormat: MTLPixelFormat = .depth32Float

            // 1. Sky pipeline
            let skyDesc = MTLRenderPipelineDescriptor()
            skyDesc.vertexFunction = library.makeFunction(name: "skyVertexShader")
            skyDesc.fragmentFunction = library.makeFunction(name: "skyFragmentShader")
            skyDesc.colorAttachments[0].pixelFormat = colorFormat
            skyDesc.depthAttachmentPixelFormat = depthFormat
            do {
                self.skyPipeline = try device.makeRenderPipelineState(descriptor: skyDesc)
            } catch {
                throw InitError.pipelineCreationFailed("sky: \(error.localizedDescription)")
            }

            // 2. Textured lit terrain, prim & avatar pipeline
            let litDesc = MTLRenderPipelineDescriptor()
            litDesc.vertexFunction = library.makeFunction(name: "worldLitVertexShader")
            litDesc.fragmentFunction = library.makeFunction(name: "worldLitFragmentShader")
            litDesc.vertexDescriptor = vertexDescriptor
            litDesc.colorAttachments[0].pixelFormat = colorFormat
            litDesc.colorAttachments[0].isBlendingEnabled = true
            litDesc.colorAttachments[0].rgbBlendOperation = .add
            litDesc.colorAttachments[0].alphaBlendOperation = .add
            litDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            litDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            litDesc.colorAttachments[0].sourceAlphaBlendFactor = .one
            litDesc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            litDesc.depthAttachmentPixelFormat = depthFormat
            do {
                self.worldLitPipeline = try device.makeRenderPipelineState(descriptor: litDesc)
            } catch {
                throw InitError.pipelineCreationFailed("worldLit: \(error.localizedDescription)")
            }

            // 3. Animated region & prim water pipeline (alpha-blended)
            let waterDesc = MTLRenderPipelineDescriptor()
            waterDesc.vertexFunction = library.makeFunction(name: "waterVertexShader")
            waterDesc.fragmentFunction = library.makeFunction(name: "waterFragmentShader")
            waterDesc.vertexDescriptor = vertexDescriptor
            waterDesc.colorAttachments[0].pixelFormat = colorFormat
            waterDesc.colorAttachments[0].isBlendingEnabled = true
            waterDesc.colorAttachments[0].rgbBlendOperation = .add
            waterDesc.colorAttachments[0].alphaBlendOperation = .add
            waterDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            waterDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            waterDesc.colorAttachments[0].sourceAlphaBlendFactor = .one
            waterDesc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            waterDesc.depthAttachmentPixelFormat = depthFormat
            do {
                self.waterPipeline = try device.makeRenderPipelineState(descriptor: waterDesc)
            } catch {
                throw InitError.pipelineCreationFailed("water: \(error.localizedDescription)")
            }

            // Samplers & 1x1 white fallback texture
            let linearSampDesc = MTLSamplerDescriptor()
            linearSampDesc.minFilter = .linear
            linearSampDesc.magFilter = .linear
            linearSampDesc.sAddressMode = .repeat
            linearSampDesc.tAddressMode = .repeat
            guard let linearSamp = device.makeSamplerState(descriptor: linearSampDesc) else {
                throw InitError.pipelineCreationFailed("linearSampler")
            }
            self.linearSampler = linearSamp

            let whiteTexDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: 1,
                height: 1,
                mipmapped: false
            )
            whiteTexDesc.usage = [.shaderRead]
            guard let whiteTex = device.makeTexture(descriptor: whiteTexDesc) else {
                throw InitError.pipelineCreationFailed("whiteTexture")
            }
            var whitePixel: [UInt8] = [255, 255, 255, 255]
            whiteTex.replace(
                region: MTLRegionMake2D(0, 0, 1, 1),
                mipmapLevel: 0,
                withBytes: &whitePixel,
                bytesPerRow: 4
            )
            self.whiteTexture = whiteTex

            // Depth states
            let skyDepthDesc = MTLDepthStencilDescriptor()
            skyDepthDesc.depthCompareFunction = .always
            skyDepthDesc.isDepthWriteEnabled = SkyWorldDomainPolicy.depthWrite
            guard let skyDepth = device.makeDepthStencilState(descriptor: skyDepthDesc) else {
                throw InitError.pipelineCreationFailed("skyDepth")
            }
            self.skyDepthState = skyDepth

            let worldDepthDesc = MTLDepthStencilDescriptor()
            worldDepthDesc.depthCompareFunction = .lessEqual
            worldDepthDesc.isDepthWriteEnabled = true
            guard let worldDepth = device.makeDepthStencilState(descriptor: worldDepthDesc) else {
                throw InitError.pipelineCreationFailed("worldDepth")
            }
            self.worldDepthState = worldDepth

            let waterDepthDesc = MTLDepthStencilDescriptor()
            waterDepthDesc.depthCompareFunction = .lessEqual
            waterDepthDesc.isDepthWriteEnabled = false
            guard let waterDepth = device.makeDepthStencilState(descriptor: waterDepthDesc) else {
                throw InitError.pipelineCreationFailed("waterDepth")
            }
            self.waterDepthState = waterDepth

            let hudDepthDesc = MTLDepthStencilDescriptor()
            hudDepthDesc.depthCompareFunction = .always
            hudDepthDesc.isDepthWriteEnabled = false
            guard let hudDepth = device.makeDepthStencilState(descriptor: hudDepthDesc) else {
                throw InitError.pipelineCreationFailed("hudDepth")
            }
            self.hudDepthState = hudDepth

            // Initial terrain GPU buffers (dynamically replaced on live `currentRegionTerrainHeights`)
            let terrain = WorldProceduralGeometry.buildTerrainMesh()
            guard let tvb = device.makeBuffer(
                      bytes: terrain.vertices,
                      length: MemoryLayout<WorldLitVertex>.stride * terrain.vertices.count,
                      options: .storageModeShared
                  ),
                  let tib = device.makeBuffer(
                      bytes: terrain.indices,
                      length: MemoryLayout<UInt32>.stride * terrain.indices.count,
                      options: .storageModeShared
                  ) else {
                throw InitError.pipelineCreationFailed("terrainBuffers")
            }
            self.terrainVertexBuffer = tvb
            self.terrainIndexBuffer = tib
            self.terrainIndexCount = terrain.indices.count

            // Region water quad buffers ([-32, 288]^2 at z = 0; lifted to waterHeight per frame)
            let waterWhite = SIMD4<Float>(1, 1, 1, 1)
            let waterUp = SIMD3<Float>(0, 0, 1)
            let waterVerts: [WorldLitVertex] = [
                WorldLitVertex(position: SIMD3<Float>(-32, -32, 0), normal: waterUp, color: waterWhite, uv: SIMD2<Float>(0, 0)),
                WorldLitVertex(position: SIMD3<Float>(288, -32, 0), normal: waterUp, color: waterWhite, uv: SIMD2<Float>(1, 0)),
                WorldLitVertex(position: SIMD3<Float>(288, 288, 0), normal: waterUp, color: waterWhite, uv: SIMD2<Float>(1, 1)),
                WorldLitVertex(position: SIMD3<Float>(-32, 288, 0), normal: waterUp, color: waterWhite, uv: SIMD2<Float>(0, 1)),
            ]
            let waterIndices: [UInt32] = [0, 1, 2, 0, 2, 3]
            guard let wvb = device.makeBuffer(
                      bytes: waterVerts,
                      length: MemoryLayout<WorldLitVertex>.stride * waterVerts.count,
                      options: .storageModeShared
                  ),
                  let wib = device.makeBuffer(
                      bytes: waterIndices,
                      length: MemoryLayout<UInt32>.stride * waterIndices.count,
                      options: .storageModeShared
                  ) else {
                throw InitError.pipelineCreationFailed("waterBuffers")
            }
            self.regionWaterVertexBuffer = wvb
            self.regionWaterIndexBuffer = wib
            self.regionWaterIndexCount = waterIndices.count

            // Per-channel articulated avatar rig buffers (`WorldAvatarRigBuilder` + `BakedTextureChannel`)
            let standingBuilt = WorldAvatarRigBuilder.buildArticulatedAvatarSubmeshes(isFlying: false, includeSkirt: true)
            let flyingBuilt = WorldAvatarRigBuilder.buildArticulatedAvatarSubmeshes(isFlying: true, includeSkirt: true)
            var standingSubs: [MetalSubmeshBuffers] = []
            standingSubs.reserveCapacity(standingBuilt.count)
            for sub in standingBuilt {
                guard let vb = device.makeBuffer(
                          bytes: sub.vertices,
                          length: MemoryLayout<WorldLitVertex>.stride * sub.vertices.count,
                          options: .storageModeShared
                      ),
                      let ib = device.makeBuffer(
                          bytes: sub.indices,
                          length: MemoryLayout<UInt32>.stride * sub.indices.count,
                          options: .storageModeShared
                      ) else {
                    throw InitError.pipelineCreationFailed("avatarRigBuffers")
                }
                standingSubs.append(MetalSubmeshBuffers(
                    faceIndex: sub.faceIndex,
                    vertexBuffer: vb,
                    indexBuffer: ib,
                    indexCount: sub.indices.count
                ))
            }
            var flyingSubs: [MetalSubmeshBuffers] = []
            flyingSubs.reserveCapacity(flyingBuilt.count)
            for sub in flyingBuilt {
                guard let vb = device.makeBuffer(
                          bytes: sub.vertices,
                          length: MemoryLayout<WorldLitVertex>.stride * sub.vertices.count,
                          options: .storageModeShared
                      ),
                      let ib = device.makeBuffer(
                          bytes: sub.indices,
                          length: MemoryLayout<UInt32>.stride * sub.indices.count,
                          options: .storageModeShared
                      ) else {
                    throw InitError.pipelineCreationFailed("avatarRigBuffers")
                }
                flyingSubs.append(MetalSubmeshBuffers(
                    faceIndex: sub.faceIndex,
                    vertexBuffer: vb,
                    indexBuffer: ib,
                    indexCount: sub.indices.count
                ))
            }
            self.standingAvatarSubmeshes = standingSubs
            self.flyingAvatarSubmeshes = flyingSubs

            let cube = WorldProceduralGeometry.buildUnitCube()
            guard let cvb = device.makeBuffer(
                      bytes: cube.vertices,
                      length: MemoryLayout<WorldLitVertex>.stride * cube.vertices.count,
                      options: .storageModeShared
                  ),
                  let cib = device.makeBuffer(
                      bytes: cube.indices,
                      length: MemoryLayout<UInt32>.stride * cube.indices.count,
                      options: .storageModeShared
                  ) else {
                throw InitError.pipelineCreationFailed("cubeBuffers")
            }
            self.cubeVertexBuffer = cvb
            self.cubeIndexBuffer = cib
            self.cubeIndexCount = cube.indices.count

            super.init(backend: requestedBackend)
            installLifecycleObservers()
        }

        deinit {
            removeLifecycleObservers()
            tearDown()
        }

        // MARK: - View Attachment & SwapChain Lifecycle (Requirement 3)

        func attach(to view: MTKView) {
            view.device = device
            view.colorPixelFormat = .bgra8Unorm
            view.depthStencilPixelFormat = .depth32Float
            view.clearColor = MTLClearColor(red: 0.14, green: 0.34, blue: 0.68, alpha: 1.0)
            view.isPaused = true
            view.enableSetNeedsDisplay = false
            // Reduced Metal tier uses a slightly lower drawable scale when requested for thermals/GPU budget.
            let baseScale = Self.displayScale(for: view)
            let targetScale = backend == .metalReduced ? min(baseScale, 2.0) : baseScale
            #if canImport(UIKit)
                view.contentScaleFactor = targetScale
            #elseif canImport(AppKit)
                view.wantsLayer = true
                view.layer?.contentsScale = targetScale
            #endif
            view.delegate = viewportProxy
            self.mtkView = view

            let metalLayer = view.layer as? CAMetalLayer
            _ = swapChainPolicy.onSurfaceCreated {
                MetalSwapChainToken(layer: metalLayer)
            }
            if started && !destroyed {
                startDisplayLink()
            }
        }

        private static func displayScale(for view: MTKView) -> CGFloat {
            #if os(iOS)
                if let windowScale = view.window?.windowScene?.screen.scale, windowScale > 0 {
                    return windowScale
                }
                let traitScale = view.traitCollection.displayScale
                if traitScale > 0 {
                    return traitScale
                }
                let windowScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                let activeScene = windowScenes.first { $0.activationState == .foregroundActive }
                    ?? windowScenes.first { $0.activationState == .foregroundInactive }
                    ?? windowScenes.first
                if let sceneScale = activeScene?.screen.scale, sceneScale > 0 {
                    return sceneScale
                }
                return MainActor.assumeIsolated { PlatformBridge.displayScale }
            #elseif os(visionOS)
                let traitScale = view.traitCollection.displayScale
                if traitScale > 0 {
                    return traitScale
                }
                return MainActor.assumeIsolated { PlatformBridge.displayScale }
            #elseif canImport(AppKit)
                if let backingScale = view.window?.backingScaleFactor, backingScale > 0 {
                    return backingScale
                }
                return MainActor.assumeIsolated { PlatformBridge.displayScale }
            #else
                return 2.0
            #endif
        }

        func detachSurface() {
            stopDisplayLink()
            _ = swapChainPolicy.onSurfaceDestroyed()
            mtkView?.delegate = nil
            mtkView = nil
        }

        override func start() {
            guard !destroyed else { return }
            started = true
            super.start()
            if let view = mtkView, swapChainPolicy.windowSwapChain == nil {
                let layer = view.layer as? CAMetalLayer
                _ = swapChainPolicy.onSurfaceCreated { MetalSwapChainToken(layer: layer) }
            }
            startDisplayLink()
        }

        override func pauseForBackground() {
            // Stop CADisplayLink and retire the swapchain immediately before iOS
            // suspends so no Metal command buffers are ever submitted in background.
            stopDisplayLink()
            _ = swapChainPolicy.onSurfaceDestroyed()
            textureUploadCoordinator.budget.isSceneActive = false
            super.pauseForBackground()
        }

        override func resumeFromBackground() {
            guard !destroyed else { return }
            if let view = mtkView {
                let layer = view.layer as? CAMetalLayer
                _ = swapChainPolicy.onSurfaceCreated { MetalSwapChainToken(layer: layer) }
            }
            started = true
            textureUploadCoordinator.budget.isSceneActive = true
            super.resumeFromBackground()
            startDisplayLink()
        }

        override func syncLiveScene(_ snapshot: WorldLiveSceneSnapshot) {
            super.syncLiveScene(snapshot)
            guard !destroyed else { return }
            if !snapshot.terrainHeights.isEmpty {
                rebuildTerrainBuffersIfNeeded(
                    heights: snapshot.terrainHeights,
                    waterHeight: snapshot.waterState.waterHeight
                )
            }
            syncWaterPrimBuffers(snapshot.waterPrims)
            let activeIds = Set(scenePrims.map(\.localId))
            let staleSkinIds = skinnedMeshCache.keys.filter { !activeIds.contains($0) }
            for id in staleSkinIds {
                skinnedMeshCache.removeValue(forKey: id)
            }
        }

        override func tearDown() {
            guard !destroyed else { return }
            destroyed = true
            started = false
            stopDisplayLink()
            _ = swapChainPolicy.onSurfaceDestroyed()
            swapChainPolicy.destroyAll()
            primMeshCache.removeAll()
            skinnedMeshCache.removeAll()
            waterPrimBufferCache.clear()
            instanceRingBuffers = Array(repeating: nil, count: Self.maxInFlightFrames)
            instanceRingCapacities = Array(repeating: 0, count: Self.maxInFlightFrames)
            currentRingSlot = 0
            batchBuilder.reset()
            batchResources.removeAll()
            frameInstanceStaging.removeAll()
            sceneCullIndex.clear()
            gpuTextures.removeAll()
            resourcePool.clear()
            mtkView?.delegate = nil
            mtkView = nil
            removeLifecycleObservers()
            super.tearDown()
        }

        private func syncWaterPrimBuffers(_ surfaces: [WorldWaterPrimSurface]) {
            waterPrimBufferCache.sync(waterPrims: surfaces) { [device] verts, indices in
                guard let vb = device.makeBuffer(
                          bytes: verts,
                          length: MemoryLayout<WorldLitVertex>.stride * verts.count,
                          options: .storageModeShared
                      ),
                      let ib = device.makeBuffer(
                          bytes: indices,
                          length: MemoryLayout<UInt32>.stride * indices.count,
                          options: .storageModeShared
                      ) else {
                    return nil
                }
                return MetalWaterPrimBuffers(vertexBuffer: vb, indexBuffer: ib)
            }
        }

        private func refreshCustomSelfAvatarBuffersIfNeeded() {
            guard hasCustomSelfAvatarRig else {
                customSelfAvatarSubmeshes.removeAll()
                customSelfAvatarRigRevision = 0
                return
            }
            if !customSelfAvatarSubmeshes.isEmpty,
               customSelfAvatarRigRevision == selfAvatarRigRevision,
               customSelfAvatarIsFlying == isFlying {
                return
            }
            let builtSubmeshes = buildSelfAvatarSubmeshes(isFlying: isFlying)
            var uploaded: [MetalSubmeshBuffers] = []
            uploaded.reserveCapacity(builtSubmeshes.count)
            for sub in builtSubmeshes {
                guard !sub.vertices.isEmpty,
                      !sub.indices.isEmpty,
                      let vb = device.makeBuffer(
                          bytes: sub.vertices,
                          length: MemoryLayout<WorldLitVertex>.stride * sub.vertices.count,
                          options: .storageModeShared
                      ),
                      let ib = device.makeBuffer(
                          bytes: sub.indices,
                          length: MemoryLayout<UInt32>.stride * sub.indices.count,
                          options: .storageModeShared
                      ) else {
                    continue
                }
                uploaded.append(MetalSubmeshBuffers(
                    faceIndex: sub.faceIndex,
                    vertexBuffer: vb,
                    indexBuffer: ib,
                    indexCount: sub.indices.count
                ))
            }
            guard !uploaded.isEmpty else { return }
            customSelfAvatarSubmeshes = uploaded
            customSelfAvatarRigRevision = selfAvatarRigRevision
            customSelfAvatarIsFlying = isFlying
        }

        private func acquireInstanceBuffer(forSlot slot: Int, instanceCount: Int) -> MTLBuffer? {
            let requiredCount = max(instanceCount, 64)
            if let existing = instanceRingBuffers[slot], instanceRingCapacities[slot] >= requiredCount {
                return existing
            }
            var nextCapacity = max(instanceRingCapacities[slot], 64)
            while nextCapacity < requiredCount {
                nextCapacity *= 2
            }
            let byteLength = MemoryLayout<MetalModelUniforms>.stride * nextCapacity
            guard let buffer = device.makeBuffer(length: byteLength, options: .storageModeShared) else {
                return nil
            }
            instanceRingBuffers[slot] = buffer
            instanceRingCapacities[slot] = nextCapacity
            return buffer
        }

        private func rebuildTerrainBuffersIfNeeded(heights: [Float], waterHeight: Float) {
            var hasher = Hasher()
            hasher.combine(heights.count)
            hasher.combine(waterHeight.bitPattern)
            let strideStep = max(heights.count / 32, 1)
            var i = 0
            while i < heights.count {
                hasher.combine(heights[i].bitPattern)
                i += strideStep
            }
            let fingerprint = hasher.finalize()
            guard fingerprint != lastTerrainFingerprint else { return }

            guard let mesh = WorldProceduralGeometry.buildHeightfieldTerrainMesh(
                      heights: heights,
                      waterHeight: waterHeight,
                      maxCellsPerSide: backend == .metalReduced ? 48 : 96
                  ),
                  let tvb = device.makeBuffer(
                      bytes: mesh.vertices,
                      length: MemoryLayout<WorldLitVertex>.stride * mesh.vertices.count,
                      options: .storageModeShared
                  ),
                  let tib = device.makeBuffer(
                      bytes: mesh.indices,
                      length: MemoryLayout<UInt32>.stride * mesh.indices.count,
                      options: .storageModeShared
                  ) else {
                return
            }
            terrainVertexBuffer = tvb
            terrainIndexBuffer = tib
            terrainIndexCount = mesh.indices.count
            lastTerrainFingerprint = fingerprint
        }

        private func submeshesForPrim(_ prim: WorldRenderPrim) -> [MetalSubmeshBuffers] {
            let rev = prim.sculptAssetId.flatMap { meshSupply?.revision(for: $0) } ?? 0
            let key = PrimGeometryCacheKey(prim: prim, sculptRevision: rev)
            if let cached = primMeshCache[key] {
                return cached
            }

            let built = WorldPrimGeometryBuilder.buildSubmeshes(for: prim, meshSupply: meshSupply)
            var gpuSubmeshes: [MetalSubmeshBuffers] = []
            gpuSubmeshes.reserveCapacity(built.count)
            for sub in built {
                guard !sub.vertices.isEmpty, !sub.indices.isEmpty,
                      let vb = device.makeBuffer(
                          bytes: sub.vertices,
                          length: MemoryLayout<WorldLitVertex>.stride * sub.vertices.count,
                          options: .storageModeShared
                      ),
                      let ib = device.makeBuffer(
                          bytes: sub.indices,
                          length: MemoryLayout<UInt32>.stride * sub.indices.count,
                          options: .storageModeShared
                      ) else {
                    continue
                }
                gpuSubmeshes.append(MetalSubmeshBuffers(
                    faceIndex: sub.faceIndex,
                    vertexBuffer: vb,
                    indexBuffer: ib,
                    indexCount: sub.indices.count
                ))
            }

            if gpuSubmeshes.isEmpty {
                gpuSubmeshes.append(MetalSubmeshBuffers(
                    faceIndex: 0,
                    vertexBuffer: cubeVertexBuffer,
                    indexBuffer: cubeIndexBuffer,
                    indexCount: cubeIndexCount
                ))
            }

            if primMeshCache.count >= Self.maxCachedPrimMeshes {
                primMeshCache.removeAll(keepingCapacity: true)
            }
            primMeshCache[key] = gpuSubmeshes
            return gpuSubmeshes
        }

        /// CPU-skin a rigged mesh body, attachment, or animesh into a reused
        /// `.storageModeShared` vertex buffer pool, governed by
        /// `PoseRiggedUnifyPolicy.withinReskinDistance` and `PoseRiggedUnifyPolicy.reskin`.
        private func skinnedSubmeshes(
            for prim: WorldRenderPrim,
            decision: PoseRiggedUnifyPolicy.RiggedBuild,
            ownerAvatar: WorldRenderPrim?,
            poseState: AvatarPoseState,
            isFlying avatarIsFlying: Bool,
            cameraPosition: SIMD3<Float>
        ) -> [MetalSubmeshBuffers]? {
            guard let assetId = prim.sculptAssetId,
                  let mesh = meshSupply?.peek(assetId: assetId),
                  let skin = meshSupply?.peekSkin(assetId: assetId) else {
                return nil
            }
            let sculptRev = meshSupply?.revision(for: assetId) ?? 0
            let existing = skinnedMeshCache[prim.localId]
            let assetChanged = existing == nil
                || existing?.sculptAssetId != assetId
                || existing?.sculptRevision != sculptRev

            let anchorPos = ownerAvatar?.position ?? prim.position
            let dVec = anchorPos - cameraPosition
            let isSelf = prim.isSelfAvatar || decision.isSelfAttachment
            let withinDistance = isSelf || PoseRiggedUnifyPolicy.withinReskinDistance(
                dx: dVec.x,
                dy: dVec.y,
                dz: dVec.z,
                isGpuSkinned: false,
                maxSkinDistance: PoseRiggedUnifyPolicy.avatarSkinDistance,
                maxGpuSkinDistance: PoseRiggedUnifyPolicy.avatarSkinDistance
            )

            let appliedRev: Int64 = assetChanged ? -1 : (existing?.appliedPoseRevision ?? -1)
            let reskinAction = PoseRiggedUnifyPolicy.reskin(
                hasSkin: prim.hasSkin,
                isAnimesh: decision.isAnimesh,
                hasState: avatarPoseCoordinator.hasState(for: decision.poseOwnerId),
                jellyDolled: poseState.jellyDolled,
                appliedPoseRevision: appliedRev,
                poseRevision: poseState.poseRevision,
                isGpuSkinned: false,
                decodedFaceCount: mesh.faces.count,
                drawnFaceCount: assetChanged ? mesh.faces.count : (existing?.submeshes.count ?? mesh.faces.count)
            )

            switch reskinAction {
            case .skipJellyDolled, .skipNoSkin, .skipNoState:
                return nil
            case .skipRevisionCurrent:
                if let existing, !assetChanged {
                    return existing.submeshes.map {
                        MetalSubmeshBuffers(
                            faceIndex: $0.faceIndex,
                            vertexBuffer: $0.vertexBuffer,
                            indexBuffer: $0.indexBuffer,
                            indexCount: $0.indexCount
                        )
                    }
                }
            case .skipFaceCountMismatch, .uploadBonePalette, .reskinCpuFaces:
                break
            }

            if !withinDistance, let existing, !assetChanged {
                return existing.submeshes.map {
                    MetalSubmeshBuffers(
                        faceIndex: $0.faceIndex,
                        vertexBuffer: $0.vertexBuffer,
                        indexBuffer: $0.indexBuffer,
                        indexCount: $0.indexCount
                    )
                }
            }

            let built = WorldAvatarRigBuilder.skinPrimFaces(
                prim: prim,
                mesh: mesh,
                skin: skin,
                poseState: poseState,
                ownerHeightMeters: decision.fallbackScaleZ,
                isFlying: avatarIsFlying
            )
            guard !built.isEmpty else { return nil }

            var pooledByFace: [Int: MetalSkinnedSubmeshBuffers] = [:]
            if let existing {
                for buf in existing.submeshes {
                    pooledByFace[buf.faceIndex] = buf
                }
            }

            var updatedSubs: [MetalSkinnedSubmeshBuffers] = []
            updatedSubs.reserveCapacity(built.count)
            for sub in built {
                guard !sub.vertices.isEmpty, !sub.indices.isEmpty else { continue }
                let vBytes = MemoryLayout<WorldLitVertex>.stride * sub.vertices.count
                let iBytes = MemoryLayout<UInt32>.stride * sub.indices.count

                let vb: MTLBuffer
                let vCap: Int
                if let reused = pooledByFace[sub.faceIndex], reused.vertexCapacity >= sub.vertices.count {
                    vb = reused.vertexBuffer
                    vCap = reused.vertexCapacity
                    sub.vertices.withUnsafeBytes { raw in
                        if let src = raw.baseAddress {
                            memcpy(vb.contents(), src, vBytes)
                        }
                    }
                } else if let fresh = device.makeBuffer(bytes: sub.vertices, length: vBytes, options: .storageModeShared) {
                    vb = fresh
                    vCap = sub.vertices.count
                } else {
                    continue
                }

                let ib: MTLBuffer
                let iCap: Int
                if let reused = pooledByFace[sub.faceIndex], reused.indexCapacity >= sub.indices.count {
                    ib = reused.indexBuffer
                    iCap = reused.indexCapacity
                    sub.indices.withUnsafeBytes { raw in
                        if let src = raw.baseAddress {
                            memcpy(ib.contents(), src, iBytes)
                        }
                    }
                } else if let fresh = device.makeBuffer(bytes: sub.indices, length: iBytes, options: .storageModeShared) {
                    ib = fresh
                    iCap = sub.indices.count
                } else {
                    continue
                }

                updatedSubs.append(MetalSkinnedSubmeshBuffers(
                    faceIndex: sub.faceIndex,
                    vertexBuffer: vb,
                    vertexCapacity: vCap,
                    indexBuffer: ib,
                    indexCapacity: iCap,
                    indexCount: sub.indices.count
                ))
            }

            guard !updatedSubs.isEmpty else { return nil }
            skinnedMeshCache[prim.localId] = MetalSkinnedMeshCacheEntry(
                sculptAssetId: assetId,
                sculptRevision: sculptRev,
                appliedPoseRevision: poseState.poseRevision,
                submeshes: updatedSubs
            )
            return updatedSubs.map {
                MetalSubmeshBuffers(
                    faceIndex: $0.faceIndex,
                    vertexBuffer: $0.vertexBuffer,
                    indexBuffer: $0.indexBuffer,
                    indexCount: $0.indexCount
                )
            }
        }

        private func resolveGpuTexture(
            id: UUID?,
            priorityTier: Int,
            distanceSq: Float
        ) -> MTLTexture? {
            guard let id else { return nil }
            if let existing = gpuTextures[id] {
                return existing
            }
            if let fetcher = textureFetchSource {
                _ = resourcePool.textureStreamer.requestStreamAsync(
                    fetcher: fetcher,
                    id: id,
                    priorityTier: priorityTier,
                    distanceSq: distanceSq,
                    targetMaxDimension: backend == .metalReduced ? 512 : 1024,
                    prepareTopDownSlab: true,
                    enqueueGpuUploadIfPooled: true
                )
            }
            return nil
        }

        private func pumpAndUploadTextures() {
            guard started, !destroyed, let fetcher = textureFetchSource else { return }
            textureUploadCoordinator.beginFrameBudget()
            _ = resourcePool.textureStreamer.pumpAsyncStreams(fetcher: fetcher)
            _ = resourcePool.textureStreamer.drainReadyForGpu(
                maxItems: Self.maxGpuTextureUploadsPerFrame,
                shouldContinue: { [weak self] in
                    guard let self else { return false }
                    return self.started && !self.destroyed
                },
                consumer: { [weak self] req, entry in
                    guard let self, self.started, !self.destroyed else { return false }
                    let width = entry.data.width
                    let height = entry.data.height
                    guard width > 0, height > 0 else { return true }
                    guard let rgba = entry.metalTopDownLevel0 ?? entry.data.levels.first,
                          rgba.count >= width * height * 4 else {
                        return true
                    }
                    // G-525-1: budget admission (count/bytes/time/scene).
                    // Deferred items requeue intact for the next frame,
                    // whose first upload is always admitted.
                    let pixels = Int64(width).multipliedReportingOverflow(by: Int64(height))
                    let byteProduct = pixels.partialValue.multipliedReportingOverflow(by: 4)
                    let estimatedBytes: Int64 =
                        (pixels.overflow || byteProduct.overflow) ? .max : byteProduct.partialValue
                    guard self.textureUploadCoordinator
                        .canAcceptForegroundUpload(estimatedBytes: estimatedBytes) else {
                        self.textureUploadCoordinator.budget.markDeferred()
                        self.resourcePool.textureStreamer.requeueReadyForGpu(req)
                        return false
                    }
                    let desc = MTLTextureDescriptor.texture2DDescriptor(
                        pixelFormat: .rgba8Unorm,
                        width: width,
                        height: height,
                        mipmapped: false
                    )
                    desc.usage = [.shaderRead]
                    guard let tex = self.device.makeTexture(descriptor: desc) else {
                        return true
                    }
                    rgba.withUnsafeBytes { rawBuf in
                        guard let base = rawBuf.baseAddress else { return }
                        tex.replace(
                            region: MTLRegionMake2D(0, 0, width, height),
                            mipmapLevel: 0,
                            withBytes: base,
                            bytesPerRow: width * 4
                        )
                    }
                    if self.gpuTextures.count >= Self.maxResidentGpuTextures {
                        self.gpuTextures.removeAll(keepingCapacity: true)
                    }
                    self.gpuTextures[req.id] = tex
                    self.textureUploadCoordinator.budget.recordUpload(estimatedBytes: estimatedBytes)
                    return true
                }
            )
        }

        // MARK: - Display Loop

        private func startDisplayLink() {
            #if canImport(UIKit)
                guard displayLink == nil, !destroyed else { return }
                lastFrameNs = 0
                let link = CADisplayLink(target: viewportProxy, selector: #selector(MetalViewportProxy.handleDisplayLinkTick(_:)))
                link.preferredFramesPerSecond = backend == .metalReduced ? 30 : 60
                link.add(to: .main, forMode: .common)
                displayLink = link
            #else
                guard displayTimer == nil, !destroyed else { return }
                lastFrameNs = 0
                let fps = backend == .metalReduced ? 30.0 : 60.0
                let timer = Timer(
                    timeInterval: 1.0 / fps,
                    target: viewportProxy,
                    selector: #selector(MetalViewportProxy.handleTimerTick(_:)),
                    userInfo: nil,
                    repeats: true
                )
                RunLoop.main.add(timer, forMode: .common)
                displayTimer = timer
            #endif
        }

        private func stopDisplayLink() {
            #if canImport(UIKit)
                displayLink?.invalidate()
                displayLink = nil
            #else
                displayTimer?.invalidate()
                displayTimer = nil
            #endif
            lastFrameNs = 0
        }

        fileprivate func handleDisplayTick() {
            guard SwapChainFrameGate.shouldRunFrame(started: started, destroyed: destroyed),
                  let view = mtkView,
                  let token = swapChainPolicy.windowSwapChain,
                  !token.isRetired else {
                return
            }

            if swapChainPolicy.hasPendingDestroy {
                _ = swapChainPolicy.drainPending()
            }

            let nowNs = Int64(DispatchTime.now().uptimeNanoseconds)
            let dt = SwapChainFrameGate.windowFrameDt(lastFrameNs: lastFrameNs, frameNs: nowNs)
            lastFrameNs = nowNs

            if let locomotion = locomotionProvider?() {
                updateMovementStep(locomotion: locomotion, dt: dt)
            }
            stepAvatarPoses(dt: dt, cameraPosition: cameraPose.eye)

            view.draw()

            // Measure FPS once per second.
            fpsFrameCount += 1
            if fpsWindowStartNs == 0 {
                fpsWindowStartNs = nowNs
            } else if nowNs - fpsWindowStartNs >= 1_000_000_000 {
                let fps = fpsFrameCount
                measuredFps = fps
                measuredVramMb = Int(device.currentAllocatedSize / (1024 * 1024))
                fpsFrameCount = 0
                fpsWindowStartNs = nowNs
                onFpsSample?(fps)
            }
        }

        // MARK: - MTKViewDelegate

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            // Projection aspect ratio reads `view.drawableSize` dynamically on draw.
            _ = size
        }

        func draw(in view: MTKView) {
            guard SwapChainFrameGate.shouldRunFrame(started: started, destroyed: destroyed),
                  let token = swapChainPolicy.windowSwapChain,
                  !token.isRetired,
                  view.drawableSize.width > 0,
                  view.drawableSize.height > 0,
                  let renderPassDesc = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue.makeCommandBuffer(),
                  let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDesc) else {
                return
            }

            // Wait for the next slot in the triple-buffered instance ring before touching its shared MTLBuffer.
            inFlightSemaphore.wait()
            let ringSlot = currentRingSlot
            currentRingSlot = (currentRingSlot + 1) % Self.maxInFlightFrames

            pumpAndUploadTextures()

            let pose = cameraPose
            let aspect = Float(view.drawableSize.width / max(view.drawableSize.height, 1.0))
            let viewMat = WorldCameraMath.viewMatrix(pose: pose)
            let projMat = WorldCameraMath.perspectiveMatrix(
                fovDegrees: pose.fovDegrees,
                aspect: aspect
            )
            let viewProj = simd_mul(projMat, viewMat)
            let invViewProj = simd_inverse(viewProj)
            let elapsedSeconds = Float(Double(DispatchTime.now().uptimeNanoseconds &- startUptimeNs) / 1_000_000_000.0)

            let studioLightSpec = studioLightState.resolveLightSpec(
                avatarPosition: avatarPosition,
                avatarYaw: avatarYaw,
                cameraPose: pose
            )
            let studioLightPosAndRadius: SIMD4<Float>
            let studioLightColorAndIntensity: SIMD4<Float>
            if let studioLightSpec {
                studioLightPosAndRadius = SIMD4<Float>(
                    Float(studioLightSpec.position[0]),
                    Float(studioLightSpec.position[1]),
                    Float(studioLightSpec.position[2]),
                    Float(max(studioLightSpec.radius, 0.5))
                )
                studioLightColorAndIntensity = SIMD4<Float>(
                    Float(studioLightSpec.colorR),
                    Float(studioLightSpec.colorG),
                    Float(studioLightSpec.colorB),
                    Float(studioLightState.clampedIntensity)
                )
            } else {
                studioLightPosAndRadius = SIMD4<Float>(0, 0, 0, 1)
                studioLightColorAndIntensity = SIMD4<Float>(0, 0, 0, 0)
            }

            var frameUniforms = MetalFrameUniforms(
                viewProjection: viewProj,
                invViewProjection: invViewProj,
                cameraPosition: SIMD4<Float>(pose.eye.x, pose.eye.y, pose.eye.z, 1.0),
                sunDirection: SIMD4<Float>(skyConfig.sunDirection.x, skyConfig.sunDirection.y, skyConfig.sunDirection.z, 0.0),
                sunColor: SIMD4<Float>(skyConfig.sunColor.x, skyConfig.sunColor.y, skyConfig.sunColor.z, 1.0),
                zenithColor: skyConfig.zenithColor,
                horizonColor: skyConfig.horizonColor,
                groundColor: skyConfig.groundColor,
                timeAndWater: SIMD4<Float>(elapsedSeconds, waterState.waterHeight, waterState.fogDensity, 0.5),
                waterFogColor: SIMD4<Float>(waterState.fogColor.x, waterState.fogColor.y, waterState.fogColor.z, 0.4),
                waterWaveDirs: SIMD4<Float>(waterState.waveDir1.x, waterState.waveDir1.y, waterState.waveDir2.x, waterState.waveDir2.y),
                studioLightPosAndRadius: studioLightPosAndRadius,
                studioLightColorAndIntensity: studioLightColorAndIntensity
            )

            // 1. Sky dome pass (drawn first, depth write off)
            encoder.setRenderPipelineState(skyPipeline)
            encoder.setDepthStencilState(skyDepthState)
            encoder.setFragmentBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

            // 2. Octree + frustum visibility query and instanced batch assembly
            let culling = queryVisibleScene(pose: pose, viewportAspect: aspect)
            recordCullingDiagnostics(from: culling)

            batchBuilder.reset()
            batchResources.removeAll(keepingCapacity: true)
            refreshCustomSelfAvatarBuffersIfNeeded()

            var drewSelfAvatarFromScene = false
            for candidate in culling.candidates {
                guard let prim = primsByLocalId[candidate.object.localId] else { continue }
                // Marked water prims hide their opaque faces while remaining pickable in `scenePrims`.
                if prim.isWaterPrim { continue }
                // HUD attachments remain excluded from the 3D world pass.
                if !prim.isAvatar && isHudAttachmentPoint(prim.attachmentPoint) { continue }

                let distSq = candidate.distSq
                let ownerAvatar = prim.parentId > 0 ? primsByLocalId[prim.parentId] : nil
                let isRiggedAttachment = !prim.isAvatar && prim.attachmentPoint > 0 && prim.hasSkin
                let isRigidAttachment = !prim.isAvatar && prim.attachmentPoint > 0 && !prim.hasSkin

                if isRiggedAttachment || isRigidAttachment {
                    let isSelfAttach = (ownerAvatar?.isSelfAvatar == true)
                        || (selfAvatarLocalId != nil && prim.parentId == selfAvatarLocalId)
                    if isSelfAttach && cameraState.mode == .mouselook {
                        continue
                    }
                }

                if prim.isAvatar
                    || (prim.isAnimesh && PoseRiggedUnifyPolicy.tracksAnimesh(sculpt: prim.sculptKind))
                    || isRiggedAttachment {
                    if prim.isSelfAvatar {
                        if cameraState.mode == .mouselook {
                            drewSelfAvatarFromScene = true
                            continue
                        }
                        drewSelfAvatarFromScene = true
                    }
                    guard let decision = WorldAvatarRigBuilder.riggedDecision(
                        for: prim,
                        ownerAvatar: ownerAvatar,
                        selfLocalId: selfAvatarLocalId,
                        cameraPosition: pose.eye
                    ) else {
                        continue
                    }

                    let anchorPrim = ownerAvatar ?? prim
                    let isSelfPose = anchorPrim.isSelfAvatar
                        || (selfAvatarLocalId != nil && anchorPrim.localId == selfAvatarLocalId)
                    let avatarIsFlying = isSelfPose ? (isFlying || anchorPrim.isFlying) : anchorPrim.isFlying
                    let poseState = avatarPoseCoordinator.state(for: decision.poseOwnerId)
                    let priorityTier = (decision.isSelfAttachment || prim.isSelfAvatar)
                        ? TexturePriorityTier.selfAvatar
                        : TexturePriorityTier.otherAvatarOrHud

                    let useCustomSelfRig = prim.isSelfAvatar
                        && hasCustomSelfAvatarRig
                        && !customSelfAvatarSubmeshes.isEmpty
                    let avatarScaleFactor: Float = (prim.isSelfAvatar && selfShapePreviewVisualParams != nil)
                        ? 1.0
                        : PoseRiggedUnifyPolicy.fallbackPoseScaleZ(
                            isAnimesh: decision.isAnimesh,
                            scaleZ: max(decision.fallbackScaleZ, 0.5)
                        ) / 1.8
                    let rigBasePos = SIMD3<Float>(
                        anchorPrim.position.x,
                        anchorPrim.position.y,
                        anchorPrim.position.z - (anchorPrim.scale.z * 0.5)
                    )
                    let rigModelMatrix = WorldCameraMath.modelMatrix(
                        position: rigBasePos,
                        rotation: anchorPrim.rotation,
                        scale: SIMD3<Float>(avatarScaleFactor, avatarScaleFactor, avatarScaleFactor)
                    )

                    if prim.hasSkin {
                        if !decision.isAnimesh && poseState.jellyDolled {
                            continue
                        }
                        if let cpuSkinnedSubs = skinnedSubmeshes(
                            for: prim,
                            decision: decision,
                            ownerAvatar: ownerAvatar,
                            poseState: poseState,
                            isFlying: avatarIsFlying,
                            cameraPosition: pose.eye
                        ) {
                            let skinModelMat = decision.isAnimesh
                                ? WorldCameraMath.modelMatrix(
                                    position: prim.position,
                                    rotation: prim.rotation,
                                    scale: prim.scale
                                )
                                : WorldCameraMath.modelMatrix(
                                    position: rigBasePos,
                                    rotation: anchorPrim.rotation,
                                    scale: SIMD3<Float>(1, 1, 1)
                                )
                            for sub in cpuSkinnedSubs {
                                let appearance = prim.appearance(forFace: sub.faceIndex)
                                let tex = resolveGpuTexture(
                                    id: appearance.textureId,
                                    priorityTier: priorityTier,
                                    distanceSq: distSq
                                )
                                let boundTex = tex ?? whiteTexture
                                let modelUniforms = MetalModelUniforms(
                                    modelMatrix: skinModelMat,
                                    tintColor: tex != nil ? appearance.color : prim.color,
                                    uvRepeatOffset: SIMD4<Float>(
                                        appearance.repeatU,
                                        appearance.repeatV,
                                        appearance.offsetU,
                                        appearance.offsetV
                                    ),
                                    uvFlags: SIMD4<Float>(
                                        appearance.rotation,
                                        tex != nil ? 1.0 : 0.0,
                                        appearance.fullbright ? 1.0 : 0.0,
                                        tex != nil ? GpuSkinningPolicy.defaultMaskCutoff : 0.0
                                    )
                                )
                                let key = MetalBatchKey(
                                    vertexBufferId: ObjectIdentifier(sub.vertexBuffer),
                                    indexBufferId: ObjectIdentifier(sub.indexBuffer),
                                    indexCount: sub.indexCount,
                                    textureId: ObjectIdentifier(boundTex)
                                )
                                if batchResources[key] == nil {
                                    batchResources[key] = MetalBatchResources(
                                        vertexBuffer: sub.vertexBuffer,
                                        indexBuffer: sub.indexBuffer,
                                        indexCount: sub.indexCount,
                                        texture: boundTex
                                    )
                                }
                                batchBuilder.append(key: key, uniform: modelUniforms)
                            }
                            continue
                        }
                        if isRiggedAttachment {
                            // Wait for decoded mesh/skin before falling back to rigid draw.
                            continue
                        }
                    }

                    // Classic per-channel avatar rig (head 8, upper 9, lower 10, eyes 11, skirt 19, hair 20)
                    let channelSubmeshes = useCustomSelfRig
                        ? customSelfAvatarSubmeshes
                        : (avatarIsFlying ? flyingAvatarSubmeshes : standingAvatarSubmeshes)
                    let isJellyDoll = !decision.isAnimesh && poseState.jellyDolled
                    for sub in channelSubmeshes {
                        let appearance = prim.bakedAppearance(forChannelSlot: sub.faceIndex)
                        if WorldAvatarRigBuilder.shouldHideAvatarChannel(slot: sub.faceIndex, appearance: appearance) {
                            continue
                        }
                        let tex = isJellyDoll ? nil : resolveGpuTexture(
                            id: appearance.textureId,
                            priorityTier: priorityTier,
                            distanceSq: distSq
                        )
                        let boundTex = tex ?? whiteTexture
                        let tintColor: SIMD4<Float>
                        if isJellyDoll {
                            tintColor = SIMD4<Float>(0.62, 0.66, 0.72, 1.0)
                        } else if tex != nil {
                            tintColor = appearance.color
                        } else {
                            tintColor = WorldAvatarRigBuilder.fallbackColor(
                                forBakedSlot: sub.faceIndex,
                                accentColor: prim.color
                            )
                        }
                        let rigUniforms = MetalModelUniforms(
                            modelMatrix: rigModelMatrix,
                            tintColor: tintColor,
                            uvRepeatOffset: SIMD4<Float>(
                                appearance.repeatU,
                                appearance.repeatV,
                                appearance.offsetU,
                                appearance.offsetV
                            ),
                            uvFlags: SIMD4<Float>(
                                appearance.rotation,
                                tex != nil ? 1.0 : 0.0,
                                appearance.fullbright ? 1.0 : 0.0,
                                tex != nil ? GpuSkinningPolicy.defaultMaskCutoff : 0.0
                            )
                        )
                        let key = MetalBatchKey(
                            vertexBufferId: ObjectIdentifier(sub.vertexBuffer),
                            indexBufferId: ObjectIdentifier(sub.indexBuffer),
                            indexCount: sub.indexCount,
                            textureId: ObjectIdentifier(boundTex)
                        )
                        if batchResources[key] == nil {
                            batchResources[key] = MetalBatchResources(
                                vertexBuffer: sub.vertexBuffer,
                                indexBuffer: sub.indexBuffer,
                                indexCount: sub.indexCount,
                                texture: boundTex
                            )
                        }
                        batchBuilder.append(key: key, uniform: rigUniforms)
                    }
                    continue
                }

                if isRigidAttachment,
                   let ownerAvatar,
                   avatarPoseCoordinator.hasState(for: ownerAvatar.localId),
                   avatarPoseCoordinator.state(for: ownerAvatar.localId).jellyDolled {
                    continue
                }

                let submeshes = submeshesForPrim(prim)
                let modelMat: simd_float4x4
                if isRigidAttachment, let ownerAvatar {
                    let ownerFlying = ownerAvatar.isSelfAvatar
                        ? (isFlying || ownerAvatar.isFlying)
                        : ownerAvatar.isFlying
                    modelMat = WorldAvatarRigBuilder.rigidAttachmentModelMatrix(
                        attachment: prim,
                        parentAvatar: ownerAvatar,
                        isFlying: ownerFlying
                    )
                } else {
                    modelMat = cachedPrimModelMatrices[prim.localId] ?? WorldCameraMath.modelMatrix(
                        position: prim.position,
                        rotation: prim.rotation,
                        scale: prim.scale
                    )
                }
                let priorityTier = isRigidAttachment
                    ? TexturePriorityTier.otherAvatarOrHud
                    : (distSq < 400.0 ? TexturePriorityTier.worldNear : TexturePriorityTier.worldDistant)
                for sub in submeshes {
                    let appearance = prim.appearance(forFace: sub.faceIndex)
                    let tex = resolveGpuTexture(
                        id: appearance.textureId,
                        priorityTier: priorityTier,
                        distanceSq: distSq
                    )
                    let boundTex = tex ?? whiteTexture
                    let modelUniforms = MetalModelUniforms(
                        modelMatrix: modelMat,
                        tintColor: appearance.color,
                        uvRepeatOffset: SIMD4<Float>(
                            appearance.repeatU,
                            appearance.repeatV,
                            appearance.offsetU,
                            appearance.offsetV
                        ),
                        uvFlags: SIMD4<Float>(
                            appearance.rotation,
                            tex != nil ? 1.0 : 0.0,
                            appearance.fullbright ? 1.0 : 0.0,
                            0.0
                        )
                    )
                    let key = MetalBatchKey(
                        vertexBufferId: ObjectIdentifier(sub.vertexBuffer),
                        indexBufferId: ObjectIdentifier(sub.indexBuffer),
                        indexCount: sub.indexCount,
                        textureId: ObjectIdentifier(boundTex)
                    )
                    if batchResources[key] == nil {
                        batchResources[key] = MetalBatchResources(
                            vertexBuffer: sub.vertexBuffer,
                            indexBuffer: sub.indexBuffer,
                            indexCount: sub.indexCount,
                            texture: boundTex
                        )
                    }
                    batchBuilder.append(key: key, uniform: modelUniforms)
                }
            }

            // Append articulated local avatar rig when not in mouselook and not already drawn from live scene
            if cameraState.mode != .mouselook && !drewSelfAvatarFromScene {
                let avatarRot = simd_quatf(angle: avatarYaw, axis: SIMD3<Float>(0, 0, 1))
                let avatarBase = SIMD3<Float>(
                    avatarPosition.x,
                    avatarPosition.y,
                    avatarPosition.z + hoverHeight
                )
                let fallbackModelMat = WorldCameraMath.modelMatrix(
                    position: avatarBase,
                    rotation: avatarRot,
                    scale: SIMD3<Float>(1, 1, 1)
                )
                let channelSubmeshes = (hasCustomSelfAvatarRig && !customSelfAvatarSubmeshes.isEmpty)
                    ? customSelfAvatarSubmeshes
                    : (isFlying ? flyingAvatarSubmeshes : standingAvatarSubmeshes)
                for sub in channelSubmeshes where sub.faceIndex != AvatarTextureSlots.skirtBaked {
                    let avatarUniforms = MetalModelUniforms(
                        modelMatrix: fallbackModelMat,
                        tintColor: WorldAvatarRigBuilder.fallbackColor(forBakedSlot: sub.faceIndex),
                        uvRepeatOffset: SIMD4<Float>(1, 1, 0, 0),
                        uvFlags: SIMD4<Float>(0, 0, 0, 0)
                    )
                    let key = MetalBatchKey(
                        vertexBufferId: ObjectIdentifier(sub.vertexBuffer),
                        indexBufferId: ObjectIdentifier(sub.indexBuffer),
                        indexCount: sub.indexCount,
                        textureId: ObjectIdentifier(whiteTexture)
                    )
                    if batchResources[key] == nil {
                        batchResources[key] = MetalBatchResources(
                            vertexBuffer: sub.vertexBuffer,
                            indexBuffer: sub.indexBuffer,
                            indexCount: sub.indexCount,
                            texture: whiteTexture
                        )
                    }
                    batchBuilder.append(key: key, uniform: avatarUniforms)
                }
            }

            let batchPlan = batchBuilder.buildPlan()
            let terrainModel = MetalModelUniforms(
                modelMatrix: matrix_identity_float4x4,
                tintColor: SIMD4<Float>(1, 1, 1, 1),
                uvRepeatOffset: SIMD4<Float>(1, 1, 0, 0),
                uvFlags: SIMD4<Float>(0, 0, 0, 0)
            )
            frameInstanceStaging.removeAll(keepingCapacity: true)
            frameInstanceStaging.reserveCapacity(1 + batchPlan.instances.count)
            frameInstanceStaging.append(terrainModel)
            frameInstanceStaging.append(contentsOf: batchPlan.instances)

            // 3. Textured lit terrain + instanced prims, remote avatars & animesh pass
            if let instanceBuffer = acquireInstanceBuffer(forSlot: ringSlot, instanceCount: frameInstanceStaging.count) {
                frameInstanceStaging.withUnsafeBytes { rawBytes in
                    if let baseAddress = rawBytes.baseAddress {
                        memcpy(instanceBuffer.contents(), baseAddress, rawBytes.count)
                    }
                }

                encoder.setRenderPipelineState(worldLitPipeline)
                encoder.setDepthStencilState(worldDepthState)
                encoder.setCullMode(.none)
                encoder.setVertexBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 1)
                encoder.setVertexBuffer(instanceBuffer, offset: 0, index: 2)
                encoder.setFragmentBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 0)
                encoder.setFragmentBuffer(instanceBuffer, offset: 0, index: 1)
                encoder.setFragmentSamplerState(linearSampler, index: 0)

                // Terrain (instance 0)
                encoder.setVertexBuffer(terrainVertexBuffer, offset: 0, index: 0)
                encoder.setFragmentTexture(whiteTexture, index: 0)
                encoder.drawIndexedPrimitives(
                    type: .triangle,
                    indexCount: terrainIndexCount,
                    indexType: .uint32,
                    indexBuffer: terrainIndexBuffer,
                    indexBufferOffset: 0,
                    instanceCount: 1,
                    baseVertex: 0,
                    baseInstance: 0
                )

                // Instanced prim submeshes & avatar rigs (offset +1 past terrain instance)
                for batch in batchPlan.batches {
                    guard let res = batchResources[batch.key] else { continue }
                    encoder.setVertexBuffer(res.vertexBuffer, offset: 0, index: 0)
                    encoder.setFragmentTexture(res.texture, index: 0)
                    encoder.drawIndexedPrimitives(
                        type: .triangle,
                        indexCount: res.indexCount,
                        indexType: .uint32,
                        indexBuffer: res.indexBuffer,
                        indexBufferOffset: 0,
                        instanceCount: batch.instanceCount,
                        baseVertex: 0,
                        baseInstance: 1 + batch.firstInstance
                    )
                }
            }

            // 4. Water render pass (region water from `waterFogSettings` + cached water-prim GPU buffers)
            encoder.setRenderPipelineState(waterPipeline)
            encoder.setDepthStencilState(waterDepthState)
            encoder.setCullMode(.none)
            encoder.setVertexBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 0)

            var regionWaterModel = MetalModelUniforms(
                modelMatrix: WorldCameraMath.modelMatrix(
                    position: SIMD3<Float>(0, 0, waterState.waterHeight),
                    rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                    scale: SIMD3<Float>(1, 1, 1)
                ),
                tintColor: SIMD4<Float>(1, 1, 1, 0.88),
                uvRepeatOffset: SIMD4<Float>(1, 1, 0, 0),
                uvFlags: SIMD4<Float>(0, 0, 0, 0)
            )
            encoder.setVertexBuffer(regionWaterVertexBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&regionWaterModel, length: MemoryLayout<MetalModelUniforms>.stride, index: 2)
            encoder.drawIndexedPrimitives(
                type: .triangle,
                indexCount: regionWaterIndexCount,
                indexType: .uint32,
                indexBuffer: regionWaterIndexBuffer,
                indexBufferOffset: 0
            )

            var primWaterModel = MetalModelUniforms(
                modelMatrix: matrix_identity_float4x4,
                tintColor: SIMD4<Float>(1, 1, 1, 1),
                uvRepeatOffset: SIMD4<Float>(1, 1, 0, 0),
                uvFlags: SIMD4<Float>(0, 0, 0, 0)
            )
            for waterEntry in waterPrimBufferCache.orderedEntries {
                encoder.setVertexBuffer(waterEntry.buffers.vertexBuffer, offset: 0, index: 0)
                encoder.setVertexBytes(&primWaterModel, length: MemoryLayout<MetalModelUniforms>.stride, index: 2)
                encoder.drawIndexedPrimitives(
                    type: .triangle,
                    indexCount: waterEntry.indexCount,
                    indexType: .uint32,
                    indexBuffer: waterEntry.buffers.indexBuffer,
                    indexBufferOffset: 0
                )
            }

            // 4b. Interactive 3D Build Studio gizmo pass (always-on-top colored move/rotate/scale handles)
            if gizmoState.isVisible {
                let (gizmoVerts, gizmoIndices) = WorldGizmoGeometryBuilder.buildMesh(
                    for: gizmoState,
                    cameraEye: pose.eye
                )
                if !gizmoVerts.isEmpty,
                   !gizmoIndices.isEmpty,
                   let vBuf = device.makeBuffer(
                       bytes: gizmoVerts,
                       length: MemoryLayout<WorldLitVertex>.stride * gizmoVerts.count,
                       options: .storageModeShared
                   ),
                   let iBuf = device.makeBuffer(
                       bytes: gizmoIndices,
                       length: MemoryLayout<UInt32>.stride * gizmoIndices.count,
                       options: .storageModeShared
                   ) {
                    var gizmoModel = MetalModelUniforms(
                        modelMatrix: matrix_identity_float4x4,
                        tintColor: SIMD4<Float>(1, 1, 1, 1),
                        uvRepeatOffset: SIMD4<Float>(1, 1, 0, 0),
                        uvFlags: SIMD4<Float>(0, 0, 1, 0)
                    )
                    encoder.setRenderPipelineState(worldLitPipeline)
                    encoder.setDepthStencilState(hudDepthState)
                    encoder.setCullMode(.none)
                    encoder.setVertexBuffer(vBuf, offset: 0, index: 0)
                    encoder.setVertexBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 1)
                    encoder.setVertexBytes(&gizmoModel, length: MemoryLayout<MetalModelUniforms>.stride, index: 2)
                    encoder.setFragmentBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 0)
                    encoder.setFragmentBytes(&gizmoModel, length: MemoryLayout<MetalModelUniforms>.stride, index: 1)
                    encoder.setFragmentTexture(whiteTexture, index: 0)
                    encoder.setFragmentSamplerState(hudSampler, index: 0)
                    encoder.drawIndexedPrimitives(
                        type: .triangle,
                        indexCount: gizmoIndices.count,
                        indexType: .uint32,
                        indexBuffer: iBuf,
                        indexBufferOffset: 0
                    )
                }
            }

            // 5. Worn HUD overlay pass (orthographic multi-prim HUD geometry with per-face textures)
            let visibleHudPrims = WorldHudMath.visibleHudPrims(hudPrims: hudPrims, layout: hudLayout)
            if !visibleHudPrims.isEmpty {
                let vpW = Float(max(view.bounds.width, 1.0))
                let vpH = Float(max(view.bounds.height, 1.0))
                let hudAspect = max(vpW / vpH, 0.2)
                let frustum = WorldHudMath.orthoFrustum(aspect: hudAspect, layout: hudLayout)
                let hudViewProj = WorldHudMath.orthographicMatrix(frustum: frustum) * WorldHudMath.viewMatrix()

                var hudFrameUniforms = frameUniforms
                hudFrameUniforms.viewProjection = hudViewProj
                hudFrameUniforms.invViewProjection = hudViewProj.inverse
                hudFrameUniforms.cameraPosition = SIMD4<Float>(WorldHudMath.cameraEye, 1.0)

                // Sort visible HUD prims back-to-front (larger X is deeper into the screen).
                let sortedHudPrims = visibleHudPrims.sorted { $0.position.x > $1.position.x }

                encoder.setRenderPipelineState(worldLitPipeline)
                encoder.setDepthStencilState(hudDepthState)
                encoder.setCullMode(.none)
                encoder.setVertexBytes(&hudFrameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 1)
                encoder.setFragmentBytes(&hudFrameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 0)
                encoder.setFragmentSamplerState(linearSampler, index: 0)

                for prim in sortedHudPrims {
                    let modelMat = WorldHudMath.hudPrimModelMatrix(prim: prim, aspect: hudAspect)
                    let submeshes = submeshesForPrim(prim)
                    for sub in submeshes {
                        let appearance = prim.appearance(forFace: sub.faceIndex)
                        if appearance.color.w <= 0.01 || appearance.textureId == AvatarTextureSlots.imgInvisible {
                            continue
                        }
                        let hudTex = resolveGpuTexture(
                            id: appearance.textureId,
                            priorityTier: TexturePriorityTier.otherAvatarOrHud,
                            distanceSq: 0
                        )
                        var hudModel = MetalModelUniforms(
                            modelMatrix: modelMat,
                            tintColor: appearance.color,
                            uvRepeatOffset: SIMD4<Float>(
                                appearance.repeatU,
                                appearance.repeatV,
                                appearance.offsetU,
                                appearance.offsetV
                            ),
                            uvFlags: SIMD4<Float>(
                                appearance.rotation,
                                hudTex != nil ? 1.0 : 0.0,
                                1.0,
                                0.0
                            )
                        )
                        encoder.setVertexBuffer(sub.vertexBuffer, offset: 0, index: 0)
                        encoder.setVertexBytes(&hudModel, length: MemoryLayout<MetalModelUniforms>.stride, index: 2)
                        encoder.setFragmentBytes(&hudModel, length: MemoryLayout<MetalModelUniforms>.stride, index: 1)
                        encoder.setFragmentTexture(hudTex ?? whiteTexture, index: 0)
                        encoder.drawIndexedPrimitives(
                            type: .triangle,
                            indexCount: sub.indexCount,
                            indexType: .uint32,
                            indexBuffer: sub.indexBuffer,
                            indexBufferOffset: 0
                        )
                    }
                }
            }

            encoder.endEncoding()
            commandBuffer.present(drawable)
            inFlightGroup.enter()
            let ringSemaphore = inFlightSemaphore
            commandBuffer.addCompletedHandler { [weak self] _ in
                ringSemaphore.signal()
                self?.inFlightGroup.leave()
            }
            commandBuffer.commit()
        }

        // MARK: - Deferred Drain & App Lifecycle Observers

        private func scheduleDeferredSwapChainDrain(delayMs: Int64) {
            deferredDrainWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                _ = self?.swapChainPolicy.drainPending()
            }
            deferredDrainWorkItem = item
            DispatchQueue.main.asyncAfter(
                deadline: .now() + .milliseconds(Int(delayMs)),
                execute: item
            )
        }

        private func installLifecycleObservers() {
            let nc = NotificationCenter.default
            #if canImport(UIKit)
                lifecycleObservers = [
                    nc.addObserver(
                        forName: UIApplication.willResignActiveNotification,
                        object: nil,
                        queue: .main
                    ) { [weak self] _ in
                        self?.pauseForBackground()
                    },
                    nc.addObserver(
                        forName: UIApplication.didEnterBackgroundNotification,
                        object: nil,
                        queue: .main
                    ) { [weak self] _ in
                        self?.pauseForBackground()
                    },
                    nc.addObserver(
                        forName: UIApplication.didBecomeActiveNotification,
                        object: nil,
                        queue: .main
                    ) { [weak self] _ in
                        self?.resumeFromBackground()
                    },
                ]
            #elseif canImport(AppKit)
                lifecycleObservers = [
                    nc.addObserver(
                        forName: NSApplication.willResignActiveNotification,
                        object: nil,
                        queue: .main
                    ) { [weak self] _ in
                        self?.pauseForBackground()
                    },
                    nc.addObserver(
                        forName: NSApplication.didHideNotification,
                        object: nil,
                        queue: .main
                    ) { [weak self] _ in
                        self?.pauseForBackground()
                    },
                    nc.addObserver(
                        forName: NSApplication.didBecomeActiveNotification,
                        object: nil,
                        queue: .main
                    ) { [weak self] _ in
                        self?.resumeFromBackground()
                    },
                ]
            #endif
        }

        private func removeLifecycleObservers() {
            let nc = NotificationCenter.default
            for obs in lifecycleObservers {
                nc.removeObserver(obs)
            }
            lifecycleObservers = []
        }
    }

    // MARK: - Shared Accessibility Virtual Node Projection (any WorldRenderEngine)

    extension WorldRenderEngine {
        func buildVirtualNodes(for viewSize: CGSize) -> [WorldVirtualNode] {
            var nodes: [WorldVirtualNode] = []

            // 1. Worn HUD nodes first (hit priority beats scene objects)
            let visibleHudPrims = WorldHudMath.visibleHudPrims(hudPrims: hudPrims, layout: hudLayout)
            if !visibleHudPrims.isEmpty {
                let layoutSnapshot = hudLayout
                let vpSize = SIMD2<Float>(Float(max(viewSize.width, 1.0)), Float(max(viewSize.height, 1.0)))
                let hudAspect = max(vpSize.x / vpSize.y, 0.2)
                let placements = visibleHudPrims.map { prim in
                    let anchor = WorldHudMath.slotAnchor(attachmentPoint: prim.attachmentPoint, aspect: hudAspect)
                    return WorldHudA11yPlacement(
                        localId: prim.localId,
                        position: anchor + prim.position,
                        rotation: prim.rotation,
                        scale: prim.scale,
                        knownName: prim.name,
                        hoverText: prim.hoverText
                    )
                }
                let rootLabel = hudLayout.displayedHud?.label ?? "HUD"
                let hudNodes = WorldHudNodeBuilder.hudNodes(
                    placements: placements,
                    project: { hudPt in
                        let p = WorldHudMath.projectToViewport(
                            hudPoint: hudPt,
                            viewportSize: vpSize,
                            layout: layoutSnapshot
                        )
                        return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
                    },
                    viewSize: viewSize,
                    rootLabel: rootLabel
                )
                nodes.append(contentsOf: hudNodes)
            }

            // 2. Nearby interactive scene nodes (sorted by squared distance ascending)
            let pose = cameraPose
            let a11yPose = WorldCameraPose(
                eye: pose.eye,
                center: pose.center,
                up: pose.up,
                fovDegrees: pose.fovDegrees
            )
            let candidates: [WorldSceneA11yCandidate] = scenePrims
                .map { prim in
                    let d = prim.position - pose.eye
                    let distSq = simd_dot(d, d)
                    return WorldSceneA11yCandidate(
                        localId: prim.localId,
                        worldPos: prim.position,
                        worldRot: prim.rotation,
                        scale: prim.scale,
                        isAvatar: prim.isAvatar,
                        hasParent: false,
                        isAttachedOrOwned: false,
                        isSelf: false,
                        distSq: distSq,
                        knownName: prim.name,
                        hoverText: prim.hoverText,
                        scripted: prim.isScripted
                    )
                }
                .sorted { $0.distSq < $1.distSq }

            let selected = WorldSceneNodeBuilder.selectInteractiveTargets(candidates: candidates)
            let sceneNodes = WorldSceneNodeBuilder.sceneNodes(
                targets: selected,
                pose: a11yPose,
                viewSize: viewSize
            )
            nodes.append(contentsOf: sceneNodes)
            return nodes
        }
    }

    // MARK: - Platform Container (Filament CAMetalLayer / MTKView + WorldSurfaceView)

    #if canImport(UIKit)
        /// Composite `UIView` hosting either a `FilamentMetalLayerView` (for
        /// `FilamentWorldRenderEngine` on iOS) or an `MTKView` (for `MetalWorldRenderEngine`)
        /// underneath the accessible `WorldSurfaceView` for touch drags, pinches, and VoiceOver.
        final class MetalWorldViewportContainerView: UIView {
            let mtkView = MTKView()
            #if os(iOS)
                let filamentLayerView = FilamentMetalLayerView()
            #endif
            let surfaceView = WorldSurfaceView()

            override init(frame: CGRect) {
                super.init(frame: frame)
                backgroundColor = .black

                #if os(iOS)
                    filamentLayerView.frame = bounds
                    filamentLayerView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                    filamentLayerView.isUserInteractionEnabled = false
                    filamentLayerView.isHidden = true
                    addSubview(filamentLayerView)
                #endif

                mtkView.frame = bounds
                mtkView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                mtkView.isUserInteractionEnabled = false
                mtkView.isHidden = true
                addSubview(mtkView)

                surfaceView.frame = bounds
                surfaceView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                surfaceView.backgroundColor = .clear
                surfaceView.isOpaque = false
                addSubview(surfaceView)
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) {
                fatalError("init(coder:) has not been implemented")
            }

            func attachEngine(_ engine: any WorldRenderEngine) {
                #if os(iOS)
                    if let filamentEngine = engine as? FilamentWorldRenderEngine {
                        mtkView.isHidden = true
                        filamentLayerView.isHidden = false
                        filamentEngine.attach(to: filamentLayerView)
                        return
                    }
                    filamentLayerView.isHidden = true
                #endif
                if let metalEngine = engine as? MetalWorldRenderEngine {
                    mtkView.isHidden = false
                    metalEngine.attach(to: mtkView)
                }
            }
        }

        /// SwiftUI `UIViewRepresentable` bridging any `WorldRenderEngine` + `WorldSurfaceView`.
        struct MetalWorldViewportRepresentable: UIViewRepresentable {
            let engine: any WorldRenderEngine
            let focusController: WorldInputFocusController
            var onPickResult: (WorldPickResult?) -> Void
            var onActivateHudPrim: (WorldPickResult) -> Void
            var onGizmoTransformChanged: ((_ localId: Int64, _ transform: BuildStudioObjectTransform, _ isFinal: Bool) -> Void)?
            var onTerrainTap: ((_ worldPosition: SIMD3<Float>) -> Bool)?

            final class GizmoDragSession {
                var axis: WorldGizmoAxis?
                var localId: Int64 = 0
                var startPoint: SIMD2<Float> = .zero
                var initialTransform: BuildStudioObjectTransform?
                var latestTransform: BuildStudioObjectTransform?
            }

            func makeUIView(context: Context) -> MetalWorldViewportContainerView {
                let container = MetalWorldViewportContainerView()
                container.attachEngine(engine)

                let surface = container.surfaceView
                let dragSession = GizmoDragSession()
                if let baseEngine = engine as? BaseWorldRenderEngine {
                    baseEngine.onVirtualNodesInvalidated = { [weak surface] in
                        DispatchQueue.main.async {
                            surface?.invalidateVirtualNodes()
                        }
                    }
                }

                surface.onViewportTouchDown = { [weak focusController] in
                    Task { @MainActor in
                        focusController?.noteSurfaceTap()
                    }
                }
                surface.onViewportFocusChanged = { [weak focusController] focused in
                    Task { @MainActor in
                        focusController?.viewportFocused = focused
                    }
                }
                surface.onWindowFocusStateChanged = { [weak focusController] focused in
                    Task { @MainActor in
                        focusController?.noteWindowFocusChanged(focused)
                    }
                }
                surface.onWorldDragBegan = { [weak engine, weak surface] point in
                    guard let engine, let surface, engine.gizmoState.isVisible,
                          let targetId = engine.gizmoState.targetLocalId else {
                        return false
                    }
                    let size = SIMD2<Float>(Float(surface.bounds.width), Float(surface.bounds.height))
                    let pt = SIMD2<Float>(Float(point.x), Float(point.y))
                    guard let axis = engine.pickGizmoAxis(at: pt, viewportSize: size) else {
                        return false
                    }
                    dragSession.axis = axis
                    dragSession.localId = targetId
                    dragSession.startPoint = pt
                    let initial = BuildStudioObjectTransform(
                        position: engine.gizmoState.anchorPosition,
                        rotation: engine.gizmoState.anchorRotation,
                        scale: engine.gizmoState.anchorScale
                    )
                    dragSession.initialTransform = initial
                    dragSession.latestTransform = initial
                    engine.gizmoState.activeAxis = axis
                    return true
                }
                surface.onWorldDragMoved = { [weak engine, weak surface] point, _, _ in
                    guard let engine, let surface,
                          let axis = dragSession.axis,
                          let initial = dragSession.initialTransform else {
                        return
                    }
                    let size = SIMD2<Float>(Float(surface.bounds.width), Float(surface.bounds.height))
                    let pt = SIMD2<Float>(Float(point.x), Float(point.y))
                    let next = WorldGizmoMath.computeDragTransform(
                        mode: engine.gizmoState.mode,
                        axis: axis,
                        startPoint: dragSession.startPoint,
                        currentPoint: pt,
                        viewportSize: size,
                        pose: engine.cameraPose,
                        initialTransform: initial,
                        snap: engine.gizmoState.snap
                    )
                    dragSession.latestTransform = next
                    engine.applyOptimisticPrimTransform(
                        localId: dragSession.localId,
                        position: next.position,
                        rotation: next.quaternion,
                        scale: next.scale
                    )
                    onGizmoTransformChanged?(dragSession.localId, next, false)
                }
                surface.onWorldDragEnded = { [weak engine] in
                    let finalTransform = dragSession.latestTransform
                    let targetId = dragSession.localId
                    dragSession.axis = nil
                    dragSession.initialTransform = nil
                    dragSession.latestTransform = nil
                    engine?.gizmoState.activeAxis = nil
                    if let finalTransform, targetId > 0 {
                        onGizmoTransformChanged?(targetId, finalTransform, true)
                    }
                }
                surface.onWorldDragDelta = { [weak engine] dx, dy in
                    engine?.handleWorldDrag(deltaX: Float(dx), deltaY: Float(dy))
                }
                surface.onPinchScale = { [weak engine] factor in
                    engine?.handlePinchScale(Float(factor))
                }
                surface.onSurfaceTap = { [weak engine, weak surface] point in
                    guard let engine, let surface else { return false }
                    let size = SIMD2<Float>(Float(surface.bounds.width), Float(surface.bounds.height))
                    let pt = SIMD2<Float>(Float(point.x), Float(point.y))
                    if let onTerrainTap {
                        let worldPos = engine.pickTerrainPoint(at: pt, viewportSize: size)
                        if onTerrainTap(worldPos) {
                            return true
                        }
                    }
                    let hit = engine.pickObject(at: pt, viewportSize: size)
                    if let hit, hit.isHudPrim {
                        onActivateHudPrim(hit)
                        return true
                    }
                    onPickResult(hit)
                    return hit != nil
                }
                surface.virtualNodesProvider = { [weak engine] size in
                    engine?.buildVirtualNodes(for: size) ?? []
                }
                surface.virtualNodeClickHandler = { [weak engine] node, size in
                    guard let engine else { return false }
                    let pt = SIMD2<Float>(Float(node.center.x), Float(node.center.y))
                    let vp = SIMD2<Float>(Float(size.width), Float(size.height))
                    if node.isHudPrim {
                        if let hit = engine.pickObject(at: pt, viewportSize: vp), hit.isHudPrim {
                            onActivateHudPrim(hit)
                            return true
                        }
                        let prim = engine.hudPrims.first { $0.localId == node.localId }
                        let synthHud = WorldPickResult(
                            localId: node.localId,
                            fullId: prim?.fullId,
                            label: prim?.name ?? node.label,
                            isHudPrim: true,
                            isAvatar: false,
                            isScripted: prim?.isScripted ?? true,
                            isAnimesh: false,
                            hoverText: prim?.hoverText,
                            face: 0,
                            uv: SIMD2<Float>(0.5, 0.5),
                            st: SIMD2<Float>(0.5, 0.5),
                            worldPosition: prim?.position ?? .zero,
                            distanceMeters: 0
                        )
                        onActivateHudPrim(synthHud)
                        return true
                    }
                    // Scene object activation (spec S6): try ray-pick at centre, else synthesise pick.
                    if let hit = engine.pickObject(at: pt, viewportSize: vp), hit.localId == node.localId {
                        onPickResult(hit)
                        return true
                    }
                    let prim = engine.scenePrims.first { $0.localId == node.localId }
                    let synth = WorldPickResult(
                        localId: node.localId,
                        fullId: prim?.fullId,
                        label: prim?.name ?? node.label,
                        isHudPrim: false,
                        isAvatar: prim?.isAvatar ?? false,
                        isScripted: prim?.isScripted ?? false,
                        isAnimesh: prim?.isAnimesh ?? false,
                        hoverText: prim?.hoverText,
                        face: 0,
                        uv: SIMD2<Float>(0.5, 0.5),
                        st: SIMD2<Float>(0.5, 0.5),
                        worldPosition: prim?.position ?? engine.avatarPosition,
                        distanceMeters: prim.map { simd_length($0.position - engine.cameraPose.eye) } ?? 0
                    )
                    onPickResult(synth)
                    return true
                }

                return container
            }

            func updateUIView(_ uiView: MetalWorldViewportContainerView, context: Context) {
                // Keep surface callbacks and layout synced; engine owns rendering state.
                _ = uiView
            }

            static func dismantleUIView(_ uiView: MetalWorldViewportContainerView, coordinator: ()) {
                uiView.surfaceView.onWorldDragBegan = nil
                uiView.surfaceView.onWorldDragMoved = nil
                uiView.surfaceView.onWorldDragEnded = nil
                uiView.surfaceView.onWorldDragDelta = nil
                uiView.surfaceView.onPinchScale = nil
                uiView.surfaceView.onSurfaceTap = nil
                uiView.surfaceView.virtualNodesProvider = nil
                uiView.surfaceView.virtualNodeClickHandler = nil
            }
        }
    #elseif canImport(AppKit)
        /// Composite `NSView` hosting either a `FilamentMetalLayerView` (for
        /// `FilamentWorldRenderEngine` on macOS) or an `MTKView` (for `MetalWorldRenderEngine`)
        /// underneath the accessible `WorldSurfaceView` for mouse drags, scroll/pinch zoom, and VoiceOver.
        final class MetalWorldViewportContainerView: NSView {
            let mtkView = MTKView()
            #if os(macOS)
                let filamentLayerView = FilamentMetalLayerView()
            #endif
            let surfaceView = WorldSurfaceView()

            override init(frame frameRect: NSRect) {
                super.init(frame: frameRect)
                wantsLayer = true
                layer?.backgroundColor = NSColor.black.cgColor

                #if os(macOS)
                    filamentLayerView.frame = bounds
                    filamentLayerView.autoresizingMask = [.width, .height]
                    filamentLayerView.isHidden = true
                    addSubview(filamentLayerView)
                #endif

                mtkView.frame = bounds
                mtkView.autoresizingMask = [.width, .height]
                mtkView.isHidden = true
                addSubview(mtkView)

                surfaceView.frame = bounds
                surfaceView.autoresizingMask = [.width, .height]
                addSubview(surfaceView)
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) {
                fatalError("init(coder:) has not been implemented")
            }

            func attachEngine(_ engine: any WorldRenderEngine) {
                #if os(macOS)
                    if let filamentEngine = engine as? FilamentWorldRenderEngine {
                        mtkView.isHidden = true
                        filamentLayerView.isHidden = false
                        filamentEngine.attach(to: filamentLayerView)
                        return
                    }
                    filamentLayerView.isHidden = true
                #endif
                if let metalEngine = engine as? MetalWorldRenderEngine {
                    mtkView.isHidden = false
                    metalEngine.attach(to: mtkView)
                }
            }
        }

        /// SwiftUI `NSViewRepresentable` bridging any `WorldRenderEngine` + `WorldSurfaceView` on macOS.
        struct MetalWorldViewportRepresentable: NSViewRepresentable {
            let engine: any WorldRenderEngine
            let focusController: WorldInputFocusController
            var onPickResult: (WorldPickResult?) -> Void
            var onActivateHudPrim: (WorldPickResult) -> Void
            var onGizmoTransformChanged: ((_ localId: Int64, _ transform: BuildStudioObjectTransform, _ isFinal: Bool) -> Void)?
            var onTerrainTap: ((_ worldPosition: SIMD3<Float>) -> Bool)?
            var onSecondaryPick: ((_ pick: WorldPickResult, _ point: CGPoint, _ sourceView: NSView) -> Void)?

            final class GizmoDragSession {
                var axis: WorldGizmoAxis?
                var localId: Int64 = 0
                var startPoint: SIMD2<Float> = .zero
                var initialTransform: BuildStudioObjectTransform?
                var latestTransform: BuildStudioObjectTransform?
            }

            func makeNSView(context: Context) -> MetalWorldViewportContainerView {
                let container = MetalWorldViewportContainerView(frame: .zero)
                container.attachEngine(engine)

                let surface = container.surfaceView
                let dragSession = GizmoDragSession()
                if let baseEngine = engine as? BaseWorldRenderEngine {
                    baseEngine.onVirtualNodesInvalidated = { [weak surface] in
                        DispatchQueue.main.async {
                            surface?.invalidateVirtualNodes()
                        }
                    }
                }

                surface.onViewportTouchDown = { [weak focusController] in
                    Task { @MainActor in
                        focusController?.noteSurfaceTap()
                    }
                }
                surface.onViewportFocusChanged = { [weak focusController] focused in
                    Task { @MainActor in
                        focusController?.viewportFocused = focused
                    }
                }
                surface.onWindowFocusStateChanged = { [weak focusController] focused in
                    Task { @MainActor in
                        focusController?.noteWindowFocusChanged(focused)
                    }
                }
                surface.onWorldDragBegan = { [weak engine, weak surface] point in
                    guard let engine, let surface, engine.gizmoState.isVisible,
                          let targetId = engine.gizmoState.targetLocalId else {
                        return false
                    }
                    let size = SIMD2<Float>(Float(surface.bounds.width), Float(surface.bounds.height))
                    let pt = SIMD2<Float>(Float(point.x), Float(point.y))
                    guard let axis = engine.pickGizmoAxis(at: pt, viewportSize: size) else {
                        return false
                    }
                    dragSession.axis = axis
                    dragSession.localId = targetId
                    dragSession.startPoint = pt
                    let initial = BuildStudioObjectTransform(
                        position: engine.gizmoState.anchorPosition,
                        rotation: engine.gizmoState.anchorRotation,
                        scale: engine.gizmoState.anchorScale
                    )
                    dragSession.initialTransform = initial
                    dragSession.latestTransform = initial
                    engine.gizmoState.activeAxis = axis
                    return true
                }
                surface.onWorldDragMoved = { [weak engine, weak surface] point, _, _ in
                    guard let engine, let surface,
                          let axis = dragSession.axis,
                          let initial = dragSession.initialTransform else {
                        return
                    }
                    let size = SIMD2<Float>(Float(surface.bounds.width), Float(surface.bounds.height))
                    let pt = SIMD2<Float>(Float(point.x), Float(point.y))
                    let next = WorldGizmoMath.computeDragTransform(
                        mode: engine.gizmoState.mode,
                        axis: axis,
                        startPoint: dragSession.startPoint,
                        currentPoint: pt,
                        viewportSize: size,
                        pose: engine.cameraPose,
                        initialTransform: initial,
                        snap: engine.gizmoState.snap
                    )
                    dragSession.latestTransform = next
                    engine.applyOptimisticPrimTransform(
                        localId: dragSession.localId,
                        position: next.position,
                        rotation: next.quaternion,
                        scale: next.scale
                    )
                    onGizmoTransformChanged?(dragSession.localId, next, false)
                }
                surface.onWorldDragEnded = { [weak engine] in
                    let finalTransform = dragSession.latestTransform
                    let targetId = dragSession.localId
                    dragSession.axis = nil
                    dragSession.initialTransform = nil
                    dragSession.latestTransform = nil
                    engine?.gizmoState.activeAxis = nil
                    if let finalTransform, targetId > 0 {
                        onGizmoTransformChanged?(targetId, finalTransform, true)
                    }
                }
                surface.onWorldDragDelta = { [weak engine] dx, dy in
                    engine?.handleWorldDrag(deltaX: Float(dx), deltaY: Float(dy))
                }
                surface.onCameraOrbitDelta = { [weak engine] dx, dy in
                    engine?.handleDesktopOrbit(deltaX: Float(dx), deltaY: Float(dy))
                }
                surface.onCameraPanDelta = { [weak engine] dx, dy in
                    engine?.handleDesktopPan(deltaX: Float(dx), deltaY: Float(dy))
                }
                surface.onPinchScale = { [weak engine] factor in
                    engine?.handlePinchScale(Float(factor))
                }
                surface.onSurfaceTap = { [weak engine, weak surface] point in
                    guard let engine, let surface else { return false }
                    let size = SIMD2<Float>(Float(surface.bounds.width), Float(surface.bounds.height))
                    let pt = SIMD2<Float>(Float(point.x), Float(point.y))
                    if let onTerrainTap {
                        let worldPos = engine.pickTerrainPoint(at: pt, viewportSize: size)
                        if onTerrainTap(worldPos) {
                            return true
                        }
                    }
                    let hit = engine.pickObject(at: pt, viewportSize: size)
                    if let hit, hit.isHudPrim {
                        onActivateHudPrim(hit)
                        return true
                    }
                    onPickResult(hit)
                    return hit != nil
                }
                surface.onSecondaryClick = { [weak engine, weak surface] point in
                    guard let engine, let surface else { return false }
                    let size = SIMD2<Float>(Float(surface.bounds.width), Float(surface.bounds.height))
                    let hit = engine.pickObject(at: SIMD2<Float>(Float(point.x), Float(point.y)), viewportSize: size)
                    guard let hit else {
                        onPickResult(nil)
                        return false
                    }
                    if let onSecondaryPick {
                        onSecondaryPick(hit, point, surface)
                    } else {
                        onPickResult(hit)
                    }
                    return true
                }
                surface.virtualNodesProvider = { [weak engine] size in
                    engine?.buildVirtualNodes(for: size) ?? []
                }
                surface.virtualNodeClickHandler = { [weak engine] node, size in
                    guard let engine else { return false }
                    let pt = SIMD2<Float>(Float(node.center.x), Float(node.center.y))
                    let vp = SIMD2<Float>(Float(size.width), Float(size.height))
                    if node.isHudPrim {
                        if let hit = engine.pickObject(at: pt, viewportSize: vp), hit.isHudPrim {
                            onActivateHudPrim(hit)
                            return true
                        }
                        let prim = engine.hudPrims.first { $0.localId == node.localId }
                        let synthHud = WorldPickResult(
                            localId: node.localId,
                            fullId: prim?.fullId,
                            label: prim?.name ?? node.label,
                            isHudPrim: true,
                            isAvatar: false,
                            isScripted: prim?.isScripted ?? true,
                            isAnimesh: false,
                            hoverText: prim?.hoverText,
                            face: 0,
                            uv: SIMD2<Float>(0.5, 0.5),
                            st: SIMD2<Float>(0.5, 0.5),
                            worldPosition: prim?.position ?? .zero,
                            distanceMeters: 0
                        )
                        onActivateHudPrim(synthHud)
                        return true
                    }
                    if let hit = engine.pickObject(at: pt, viewportSize: vp), hit.localId == node.localId {
                        onPickResult(hit)
                        return true
                    }
                    let prim = engine.scenePrims.first { $0.localId == node.localId }
                    let synth = WorldPickResult(
                        localId: node.localId,
                        fullId: prim?.fullId,
                        label: prim?.name ?? node.label,
                        isHudPrim: false,
                        isAvatar: prim?.isAvatar ?? false,
                        isScripted: prim?.isScripted ?? false,
                        isAnimesh: prim?.isAnimesh ?? false,
                        hoverText: prim?.hoverText,
                        face: 0,
                        uv: SIMD2<Float>(0.5, 0.5),
                        st: SIMD2<Float>(0.5, 0.5),
                        worldPosition: prim?.position ?? engine.avatarPosition,
                        distanceMeters: prim.map { simd_length($0.position - engine.cameraPose.eye) } ?? 0
                    )
                    onPickResult(synth)
                    return true
                }

                return container
            }

            func updateNSView(_ nsView: MetalWorldViewportContainerView, context: Context) {
                _ = nsView
            }

            static func dismantleNSView(_ nsView: MetalWorldViewportContainerView, coordinator: ()) {
                nsView.surfaceView.onViewportTouchDown = nil
                nsView.surfaceView.onViewportFocusChanged = nil
                nsView.surfaceView.onWindowFocusStateChanged = nil
                nsView.surfaceView.onWorldDragBegan = nil
                nsView.surfaceView.onWorldDragMoved = nil
                nsView.surfaceView.onWorldDragEnded = nil
                nsView.surfaceView.onWorldDragDelta = nil
                nsView.surfaceView.onCameraOrbitDelta = nil
                nsView.surfaceView.onCameraPanDelta = nil
                nsView.surfaceView.onPinchScale = nil
                nsView.surfaceView.onSurfaceTap = nil
                nsView.surfaceView.onSecondaryClick = nil
                nsView.surfaceView.virtualNodesProvider = nil
                nsView.surfaceView.virtualNodeClickHandler = nil
            }
        }
    #endif
#endif
