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
        var ambientColor: SIMD4<Float>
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
        float4 ambientColor;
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
        float haze = clamp(frame.sunDirection.w, 0.0, 0.75);
        float3 skyCol;
        if (elev >= 0.0) {
            float t = pow(clamp(elev, 0.0, 1.0), 0.55);
            float hazeBlend = haze * (1.0 - t);
            float3 mixedHorizon = mix(frame.horizonColor.rgb, frame.ambientColor.rgb, hazeBlend);
            skyCol = mix(mixedHorizon, frame.zenithColor.rgb, t);
        } else {
            float t = clamp(-elev * 2.5, 0.0, 1.0);
            skyCol = mix(frame.horizonColor.rgb, frame.groundColor.rgb, t);
        }

        float3 sunDir = normalize(frame.sunDirection.xyz);
        float sunDot = max(dot(rayDir, sunDir), 0.0);
        float sunGlowScale = sunDir.z >= -0.07 ? clamp(frame.sunColor.w, 0.2, 1.35) : 0.18;
        float sunDisc = smoothstep(0.9965, 0.9992, sunDot);
        float sunGlow = pow(sunDot, 24.0) * 0.28;
        skyCol += frame.sunColor.rgb * (sunDisc * 1.15 + sunGlow) * sunGlowScale;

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

            // Hemisphere ambient blended with resolved EEP ambient color
            float hemi = n.z * 0.5 + 0.5;
            float3 skyBounce = mix(frame.groundColor.rgb * 0.55, frame.horizonColor.rgb * 0.50, hemi);
            float3 ambient = mix(skyBounce, frame.ambientColor.rgb, 0.55);
            float3 diffuse = frame.sunColor.rgb * (ndotl * 0.85 * clamp(frame.sunColor.w, 0.12, 1.35));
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
        waterCol += frame.sunColor.rgb * (spec * clamp(frame.sunColor.w, 0.12, 1.35));

        float dist = length(in.worldPos - frame.cameraPosition.xyz);
        float fogFactor = clamp((dist - 56.0) / 220.0, 0.0, 0.78);
        float3 finalCol = mix(waterCol, frame.horizonColor.rgb, fogFactor);
        float alpha = clamp(mix(0.68, 0.94, fresnel) * in.color.a, 0.35, 0.96);
        return float4(finalCol, alpha);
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
                engine?.handleDisplayTick(
                    linkTimestamp: link.timestamp,
                    targetTimestamp: link.targetTimestamp
                )
            }
        #endif

        @objc func handleTimerTick(_ timer: Timer) {
            _ = timer
            engine?.handleDisplayTick(linkTimestamp: nil, targetTimestamp: nil)
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            engine?.mtkView(view, drawableSizeWillChange: size)
        }

        func draw(in view: MTKView) {
            engine?.draw(in: view)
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

    private struct WorldLitDrawItem {
        let vertexBuffer: MTLBuffer
        let indexBuffer: MTLBuffer
        let indexCount: Int
        let texture: MTLTexture
        let instanceCount: Int
        let baseInstance: Int
    }

    // MARK: - Internal Metal Resource Helpers

    extension MTLDevice {
        func makeIndexedGeometryBuffers<Vertex>(
            vertices: [Vertex],
            indices: [UInt32]
        ) -> (vertexBuffer: MTLBuffer, indexBuffer: MTLBuffer)? {
            guard let vertexBuffer = makeBuffer(
                      bytes: vertices,
                      length: MemoryLayout<Vertex>.stride * vertices.count,
                      options: .storageModeShared
                  ),
                  let indexBuffer = makeBuffer(
                      bytes: indices,
                      length: MemoryLayout<UInt32>.stride * indices.count,
                      options: .storageModeShared
                  ) else {
                return nil
            }
            return (vertexBuffer, indexBuffer)
        }

        func makeRGBA8Texture(width: Int, height: Int, rgba: Data) -> MTLTexture? {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: width,
                height: height,
                mipmapped: false
            )
            desc.usage = [.shaderRead]
            guard let tex = makeTexture(descriptor: desc) else {
                return nil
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
            return tex
        }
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
        private let gizmoDepthState: MTLDepthStencilState
        private let linearSampler: MTLSamplerState
        private let whiteTexture: MTLTexture

        // Dynamic terrain heightfield buffers (rebuilt when `currentRegionTerrainHeights` updates)
        private var terrainVertexBuffer: MTLBuffer
        private var terrainIndexBuffer: MTLBuffer
        private var terrainIndexCount: Int
        private var terrainFingerprint = WorldTerrainFingerprint()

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
        private var primMeshCache = WorldPrimSubmeshCache<MetalSubmeshBuffers>(
            maxEntries: WorldRenderSceneDefaults.maxCachedPrimMeshes,
            evictionPolicy: .clearOnCap
        )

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

        // Texture streaming & GPU upload cache (`SharedRenderResourcePool` + `TextureUploadFrameCoordinator`)
        private let textureUploadDriver = WorldTextureUploadDriver<MTLTexture>()
        /// iOS memory-warning observer (session 1836, Metal
        /// parity with the Filament engine's cycle-971
        /// trigger); removed in `tearDown`. Nil on macOS,
        /// where the pressure signal is DispatchSource-based
        /// and the mac shell owns it (different parameters).
        private var memoryWarningObserver: NSObjectProtocol?
        private let scaledSceneCoordinator = WorldScaledSceneCoordinator()
        private var staticBatchBoundsDirty = false
        private var lastStaticBatchUnionBounds: StaticInstancingBatchPolicy.UnionBounds?

        var sharedMetalDevice: MTLDevice { device }

        func sharedGpuTexture(for id: UUID) -> MTLTexture? {
            textureUploadDriver.gpuTextures[id]
        }

        private weak var mtkView: MTKView?
        #if canImport(UIKit)
            private var displayLink: CADisplayLink?
        #else
            private var displayTimer: Timer?
        #endif
        private lazy var viewportProxy = MetalViewportProxy(engine: self)
        private let lifecycleHelper = WorldRenderLifecycleHelper()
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
                    self?.lifecycleHelper.scheduleDeferredSwapChainDrain(delayMs: delayMs) { [weak self] in
                        _ = self?.swapChainPolicy.drainPending()
                    }
                },
                cancelDeferredDrain: { [weak self] in
                    self?.lifecycleHelper.cancelDeferredSwapChainDrain()
                }
            )
        }()

        private var started = false
        private var destroyed = false
        private var lastFrameNs: Int64 = 0
        private var lastDisplayLinkTimestamp: CFTimeInterval = 0
        private var fpsWindowStartNs: Int64 = 0
        private var fpsFrameCount: Int = 0
        private var lastDrawCallsCount: Int = 0
        private var lastTriangleCount: Int = 0
        private var lastDrawSyncNanos: Int64 = 0
        private var lastDrawUiNanos: Int64 = 0
        private var lastDrawSwapNanos: Int64 = 0
        private let processMemorySampler = ProcessMemoryFootprintSampler()

        private var targetFrameRate: Int {
            backend == .metalReduced ? 30 : 60
        }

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

            let gizmoDepthDesc = MTLDepthStencilDescriptor()
            gizmoDepthDesc.depthCompareFunction = .always
            gizmoDepthDesc.isDepthWriteEnabled = false
            guard let gizmoDepth = device.makeDepthStencilState(descriptor: gizmoDepthDesc) else {
                throw InitError.pipelineCreationFailed("gizmoDepth")
            }
            self.gizmoDepthState = gizmoDepth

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
                guard let buffers = device.makeIndexedGeometryBuffers(
                    vertices: sub.vertices,
                    indices: sub.indices
                ) else {
                    throw InitError.pipelineCreationFailed("avatarRigBuffers")
                }
                standingSubs.append(MetalSubmeshBuffers(
                    faceIndex: sub.faceIndex,
                    vertexBuffer: buffers.vertexBuffer,
                    indexBuffer: buffers.indexBuffer,
                    indexCount: sub.indices.count
                ))
            }
            var flyingSubs: [MetalSubmeshBuffers] = []
            flyingSubs.reserveCapacity(flyingBuilt.count)
            for sub in flyingBuilt {
                guard let buffers = device.makeIndexedGeometryBuffers(
                    vertices: sub.vertices,
                    indices: sub.indices
                ) else {
                    throw InitError.pipelineCreationFailed("avatarRigBuffers")
                }
                flyingSubs.append(MetalSubmeshBuffers(
                    faceIndex: sub.faceIndex,
                    vertexBuffer: buffers.vertexBuffer,
                    indexBuffer: buffers.indexBuffer,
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

            super.init(backend: requestedBackend, resourcePool: textureUploadDriver.resourcePool)
            lifecycleHelper.installObservers(
                appKitPreset: .resignHideAndActive,
                onPause: { [weak self] in
                    self?.pauseForBackground()
                },
                onResume: { [weak self] in
                    self?.resumeFromBackground()
                }
            )
            #if os(iOS)
                // Memory-pressure trigger for unused-texture
                // eviction (session 1836): the Metal driver
                // never evicted resident textures under
                // pressure; the Filament engine got this in
                // cycle 971.
                memoryWarningObserver = NotificationCenter.default.addObserver(
                    forName: UIApplication.didReceiveMemoryWarningNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    self?.handleMemoryWarningEvictUnusedTextures()
                }
            #endif
        }

        /// iOS memory warning (session 1836): evict resident
        /// textures not resolved this frame. Metal parameters
        /// differ from Filament's flush gate: `MTLTexture`
        /// handles are ARC-managed and in-flight command
        /// buffers retain what they reference, so dropping
        /// the driver's reference cannot destroy a texture
        /// under the GPU -- the flush closure is therefore
        /// trivially satisfied and no destroy closure is
        /// needed (same rationale as the ungated admission
        /// path). Textures resolved this frame are
        /// protected; evicted ids re-upload from the CPU
        /// pool (or refetch) on the next resolve.
        private func handleMemoryWarningEvictUnusedTextures() {
            guard !destroyed else { return }
            textureUploadDriver.evictUnusedTextures(
                flushAndWait: { true }
            )
        }

        deinit {
            lifecycleHelper.removeObservers()
            tearDown()
        }

        // MARK: - View Attachment & SwapChain Lifecycle (Requirement 3)

        func attach(to view: MTKView) {
            view.device = device
            let probedColor = RenderPipelineHygienePolicy.selectColorFormat(
                hdrCapable: false,
                alphaRequired: true
            ) { candidate in
                candidate == .rgba8Unorm
            }
            view.colorPixelFormat = probedColor == .rgba16Float ? .rgba16Float : .bgra8Unorm
            let probedDepth = RenderPipelineHygienePolicy.selectDepthFormat(
                supports32Float: true,
                supports24: false
            ) { candidate in
                candidate == .depth32Float || candidate == .depth16Unorm
            }
            view.depthStencilPixelFormat = probedDepth == .depth16Unorm ? .depth16Unorm : .depth32Float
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
            textureUploadDriver.isSceneActive = false
            super.pauseForBackground()
        }

        override func resumeFromBackground() {
            guard !destroyed else { return }
            if let view = mtkView {
                let layer = view.layer as? CAMetalLayer
                _ = swapChainPolicy.onSurfaceCreated { MetalSwapChainToken(layer: layer) }
            }
            started = true
            textureUploadDriver.isSceneActive = true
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
            if lastSyncChangedPrims && !skinnedMeshCache.isEmpty {
                let activeIds = Set(scenePrims.map(\.localId))
                let staleSkinIds = skinnedMeshCache.keys.filter { !activeIds.contains($0) }
                for id in staleSkinIds {
                    skinnedMeshCache.removeValue(forKey: id)
                }
            }
        }

        override func tearDown() {
            if let memoryWarningObserver {
                NotificationCenter.default.removeObserver(memoryWarningObserver)
                self.memoryWarningObserver = nil
            }
            scaledSceneCoordinator.reset()
            staticBatchBoundsDirty = false
            lastStaticBatchUnionBounds = nil
            guard !destroyed else { return }
            destroyed = true
            started = false
            stopDisplayLink()
            _ = swapChainPolicy.onSurfaceDestroyed()
            swapChainPolicy.destroyAll()
            primMeshCache.clear()
            skinnedMeshCache.removeAll()
            waterPrimBufferCache.clear()
            instanceRingBuffers = Array(repeating: nil, count: Self.maxInFlightFrames)
            instanceRingCapacities = Array(repeating: 0, count: Self.maxInFlightFrames)
            currentRingSlot = 0
            batchBuilder.reset()
            batchResources.removeAll()
            frameInstanceStaging.removeAll()
            sceneCullIndex.clear()
            textureUploadDriver.tearDown()
            mtkView?.delegate = nil
            mtkView = nil
            lifecycleHelper.removeObservers()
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
            terrainFingerprint.rebuildIfNeeded(
                heights: heights,
                waterHeight: waterHeight,
                maxCellsPerSide: backend == .metalReduced ? 48 : 96
            ) { mesh in
                guard let tvb = device.makeBuffer(
                          bytes: mesh.vertices,
                          length: MemoryLayout<WorldLitVertex>.stride * mesh.vertices.count,
                          options: .storageModeShared
                      ),
                      let tib = device.makeBuffer(
                          bytes: mesh.indices,
                          length: MemoryLayout<UInt32>.stride * mesh.indices.count,
                          options: .storageModeShared
                      ) else {
                    return false
                }
                terrainVertexBuffer = tvb
                terrainIndexBuffer = tib
                terrainIndexCount = mesh.indices.count
                return true
            }
        }

        private func submeshesForPrim(_ prim: WorldRenderPrim) -> [MetalSubmeshBuffers] {
            primMeshCache.retainOrBuild(
                for: prim,
                meshSupply: meshSupply,
                makeSubmesh: { sub in
                    guard let buffers = device.makeIndexedGeometryBuffers(
                        vertices: sub.vertices,
                        indices: sub.indices
                    ) else {
                        return nil
                    }
                    return MetalSubmeshBuffers(
                        faceIndex: sub.faceIndex,
                        vertexBuffer: buffers.vertexBuffer,
                        indexBuffer: buffers.indexBuffer,
                        indexCount: sub.indices.count
                    )
                },
                makeFallback: {
                    MetalSubmeshBuffers(
                        faceIndex: 0,
                        vertexBuffer: cubeVertexBuffer,
                        indexBuffer: cubeIndexBuffer,
                        indexCount: cubeIndexCount
                    )
                }
            ).submeshes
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

        override func evictTextures(_ ids: Set<UUID>) {
            guard !ids.isEmpty else { return }
            _ = textureUploadDriver.evictTextures(ids)
            super.evictTextures(ids)
        }

        override func evictLocalTextures() {
            _ = textureUploadDriver.evictLocalTextures()
            super.evictLocalTextures()
        }

        private func resolveGpuTexture(
            id: UUID?,
            priorityTier: Int,
            distanceSq: Float
        ) -> MTLTexture? {
            textureUploadDriver.resolveTexture(
                id: id,
                fetcher: textureFetchSource,
                priorityTier: priorityTier,
                distanceSq: distanceSq,
                targetMaxDimension: backend == .metalReduced ? 512 : 1024
            )
        }

        private func pumpAndUploadTextures() {
            textureUploadDriver.pumpAndUpload(
                fetcher: textureFetchSource,
                canContinue: { [weak self] in
                    guard let self else { return false }
                    return self.started && !self.destroyed
                },
                createTexture: { [weak self] width, height, rgba in
                    guard let self else { return nil }
                    return self.device.makeRGBA8Texture(width: width, height: height, rgba: rgba)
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
            lastDisplayLinkTimestamp = 0
            framePacingTelemetry.resetWindow()
        }

        fileprivate func handleDisplayTick(
            linkTimestamp: CFTimeInterval? = nil,
            targetTimestamp: CFTimeInterval? = nil
        ) {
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
            let mediaTime = linkTimestamp ?? CACurrentMediaTime()
            let frameDeltaNs: Int64
            if lastDisplayLinkTimestamp > 0, mediaTime > lastDisplayLinkTimestamp {
                frameDeltaNs = Int64((mediaTime - lastDisplayLinkTimestamp) * 1_000_000_000.0)
            } else if lastFrameNs > 0, nowNs > lastFrameNs {
                frameDeltaNs = nowNs - lastFrameNs
            } else {
                frameDeltaNs = 0
            }
            lastDisplayLinkTimestamp = mediaTime

            let targetIntervalNs: Int64
            if let linkTimestamp, let targetTimestamp, targetTimestamp > linkTimestamp {
                targetIntervalNs = Int64((targetTimestamp - linkTimestamp) * 1_000_000_000.0)
            } else {
                targetIntervalNs = Int64(1_000_000_000 / max(targetFrameRate, 1))
            }

            let dt = SwapChainFrameGate.windowFrameDt(lastFrameNs: lastFrameNs, frameNs: nowNs)
            lastFrameNs = nowNs

            let syncStartNs = Int64(DispatchTime.now().uptimeNanoseconds)
            if let locomotion = locomotionProvider?() {
                updateMovementStep(locomotion: locomotion, dt: dt)
            }
            let skinStartNs = Int64(DispatchTime.now().uptimeNanoseconds)
            stepAvatarPoses(dt: dt, cameraPosition: cameraPose.eye)
            let skinEndNs = Int64(DispatchTime.now().uptimeNanoseconds)

            view.draw()

            processMemorySampler.pollIfNeeded(nowNanos: nowNs, telemetry: framePacingTelemetry)

            let totalGpuBytes = Int64(device.currentAllocatedSize)
            let textureBytes = min(resourcePool.texturePoolBytes, totalGpuBytes)
            let geometryBytes = max(totalGpuBytes - textureBytes, 0)
            let deadlineMissed = frameDeltaNs > (targetIntervalNs + targetIntervalNs / 4)
            framePacingTelemetry.recordRenderLoopFrame(
                frameDurationNanos: frameDeltaNs,
                deadlineMissed: deadlineMissed,
                syncNanos: max(skinStartNs - syncStartNs, 0) + lastDrawSyncNanos,
                avatarSkinNanos: max(skinEndNs - skinStartNs, 0),
                uiNanos: lastDrawUiNanos,
                swapNanos: lastDrawSwapNanos,
                drawCalls: lastDrawCallsCount,
                triangleCount: lastTriangleCount,
                textureBytes: textureBytes,
                geometryBytes: geometryBytes,
                shadowBufferBytes: 0
            )

            // Measure FPS and publish rolling telemetry once per second.
            fpsFrameCount += 1
            if fpsWindowStartNs == 0 {
                fpsWindowStartNs = nowNs
            } else if nowNs - fpsWindowStartNs >= 1_000_000_000 {
                let elapsedNs = max(nowNs - fpsWindowStartNs, 1)
                let fps = fpsFrameCount
                let meanMs = Float(Double(elapsedNs) / (Double(max(fps, 1)) * 1_000_000.0))
                measuredFps = fps
                measuredVramMb = Int(device.currentAllocatedSize / (1024 * 1024))
                frameTelemetry = framePacingTelemetry.toDiagnosticsTelemetry(
                    fps: fps,
                    targetFps: targetFrameRate,
                    meanFrameMs: meanMs,
                    nowNanos: nowNs
                )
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

        private static func resolvedFullbrightFlag(
            fullbright: Bool,
            isRigged: Bool,
            hasBoneMatrices: Bool
        ) -> Float {
            let routing = RenderPipelineHygienePolicy.FaceRouting(
                fullbright: fullbright,
                isPbr: false,
                hasEmissiveMap: false,
                emissive: [0, 0, 0],
                hasBaseKhrTransform: false,
                hasEmissiveKhrTransform: false,
                isRigged: isRigged,
                hasBoneMatrices: hasBoneMatrices
            )
            switch RenderPipelineHygienePolicy.resolveProgram(routing) {
            case .primUnlit:
                return 1.0
            case .primLit, .riggedMesh:
                return fullbright ? 1.0 : 0.0
            }
        }

        func draw(in view: MTKView) {
            let swapChainReady = SwapChainFrameGate.shouldRunFrame(started: started, destroyed: destroyed)
                && swapChainPolicy.windowSwapChain.map { !$0.isRetired } == true
                && view.drawableSize.width > 0
                && view.drawableSize.height > 0
            guard swapChainReady,
                  let renderPassDesc = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue.makeCommandBuffer(),
                  let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDesc) else {
                let status = RenderPipelineHygienePolicy.classifyPresent(
                    succeeded: false,
                    deviceLostError: false,
                    ready: swapChainReady
                )
                _ = RenderPipelineHygienePolicy.recoveryPlan(
                    status: status,
                    sceneActive: started && !destroyed,
                    alreadyRecovering: false,
                    drawableStillValid: view.currentDrawable != nil
                )
                return
            }

            let pose = cameraPose
            guard let viewCam = RenderPipelineHygienePolicy.viewCamera(
                poseEye: [pose.eye.x, pose.eye.y, pose.eye.z],
                viewIndex: 0
            ) else {
                encoder.endEncoding()
                return
            }
            let viewEye = SIMD3<Float>(viewCam.eye[0], viewCam.eye[1], viewCam.eye[2])

            // Wait for the next slot in the triple-buffered instance ring before touching its shared MTLBuffer.
            let drawSyncStartNs = Int64(DispatchTime.now().uptimeNanoseconds)
            var frameDrawCalls = 0
            var frameTriangleCount = 0
            inFlightSemaphore.wait()
            let ringSlot = currentRingSlot
            currentRingSlot = (currentRingSlot + 1) % Self.maxInFlightFrames

            // Residency frame (session 1836, Metal parity
            // with session 1835's Filament wiring): the
            // Metal tick never reset used-this-frame, so
            // the set only grew and budget eviction had no
            // victims. Unused-eviction is still not driven
            // per frame (resolves are rebuild-time, not
            // per-frame binds); it is the memory-warning
            // trigger above.
            textureUploadDriver.beginResidencyFrame()

            pumpAndUploadTextures()

            let aspect = Float(view.drawableSize.width / max(view.drawableSize.height, 1.0))
            let thermalState = ProcessInfo.processInfo.thermalState
            let scaledThermal: ScaledSceneMetalTargetPolicy.ThermalPressure
            let instancingThermal: StaticInstancingBatchPolicy.ThermalState
            switch thermalState {
            case .nominal:
                scaledThermal = .none
                instancingThermal = .nominal
            case .fair:
                scaledThermal = .elevated
                instancingThermal = .fair
            case .serious:
                scaledThermal = .throttling
                instancingThermal = .serious
            case .critical:
                scaledThermal = .throttling
                instancingThermal = .critical
            @unknown default:
                scaledThermal = .none
                instancingThermal = .nominal
            }
            _ = scaledSceneCoordinator.updateFrame(
                nativeWidth: max(Int(view.drawableSize.width.rounded()), 1),
                nativeHeight: max(Int(view.drawableSize.height.rounded()), 1),
                maxDimension: 4096,
                dynamicResolutionEnabled: true,
                thermal: scaledThermal,
                gpuOverloaded: false,
                emaFrameTimeMs: 16.67,
                targetFrameTimeMs: 16.67,
                nowNanos: Int64(DispatchTime.now().uptimeNanoseconds),
                sceneActive: textureUploadDriver.isSceneActive
            )
            let allowNewStaticBatches = StaticInstancingBatchPolicy.mayFormNewBatch(thermal: instancingThermal)
            var staticBatchPositions: [StaticInstancingBatchPolicy.Vec] = []
            var staticBatchRadii: [Float] = []
            var frameUniforms = makeFrameUniforms(pose: pose, aspect: aspect, cameraEye: viewEye)

            // 1. Sky dome pass (drawn first, depth write off)
            encodeSkyPass(encoder: encoder, frameUniforms: &frameUniforms)
            frameDrawCalls += 1
            frameTriangleCount += 1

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
                    let rigBasePos = WorldCameraMath.avatarRigBasePosition(for: anchorPrim)
                    let rigModelMatrix = WorldCameraMath.avatarRigModelMatrix(
                        for: anchorPrim,
                        fallbackScaleZ: decision.fallbackScaleZ,
                        isAnimesh: decision.isAnimesh,
                        useUnscaledSelfPreview: prim.isSelfAvatar && selfShapePreviewVisualParams != nil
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
                                        Self.resolvedFullbrightFlag(
                                            fullbright: appearance.fullbright,
                                            isRigged: true,
                                            hasBoneMatrices: true
                                        ),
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

                let batchCandidate = StaticInstancingBatchPolicy.Candidate(
                    isAvatar: prim.isAvatar,
                    isPrim: !prim.isAvatar,
                    hasOwnerAvatar: ownerAvatar != nil,
                    hasAttachRoot: prim.attachmentPoint > 0,
                    isFlexible: prim.flexibleParams != nil,
                    isAnimesh: prim.isAnimesh,
                    velocity: StaticInstancingBatchPolicy.Vec(
                        x: prim.velocity.x,
                        y: prim.velocity.y,
                        z: prim.velocity.z
                    ),
                    isWaterHidden: prim.isWaterPrim,
                    textureAnimEnabled: prim.textureAnim != nil,
                    hasMediaTexture: false
                )
                if allowNewStaticBatches,
                   StaticInstancingBatchPolicy.isEligible(batchCandidate),
                   let radius = StaticInstancingBatchPolicy.boundRadius(
                       scale: StaticInstancingBatchPolicy.Vec(x: prim.scale.x, y: prim.scale.y, z: prim.scale.z),
                       localHalfExtents: StaticInstancingBatchPolicy.Vec(x: 0.5, y: 0.5, z: 0.5)
                   ) {
                    staticBatchPositions.append(
                        StaticInstancingBatchPolicy.Vec(x: prim.position.x, y: prim.position.y, z: prim.position.z)
                    )
                    staticBatchRadii.append(radius)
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
                            Self.resolvedFullbrightFlag(
                                fullbright: appearance.fullbright,
                                isRigged: false,
                                hasBoneMatrices: false
                            ),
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

            let refreshDecision = StaticInstancingBatchPolicy.boundsRefresh(
                transformsChanged: !staticBatchPositions.isEmpty,
                boundsDirty: staticBatchBoundsDirty,
                renderableReady: textureUploadDriver.isSceneActive
            )
            if refreshDecision == .refreshNow {
                lastStaticBatchUnionBounds = StaticInstancingBatchPolicy.unionBounds(
                    positions: staticBatchPositions,
                    radii: staticBatchRadii
                )
                staticBatchBoundsDirty = false
            } else if refreshDecision == .deferredUntilRenderableReady {
                staticBatchBoundsDirty = true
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
            let drawSyncEndNs = Int64(DispatchTime.now().uptimeNanoseconds)
            if let instanceBuffer = acquireInstanceBuffer(forSlot: ringSlot, instanceCount: frameInstanceStaging.count) {
                frameInstanceStaging.withUnsafeBytes { rawBytes in
                    if let baseAddress = rawBytes.baseAddress {
                        memcpy(instanceBuffer.contents(), baseAddress, rawBytes.count)
                    }
                }

                // Instanced prim submeshes & avatar rigs (offset +1 past terrain instance)
                let drawItems: [WorldLitDrawItem] = batchPlan.batches.compactMap { batch in
                    guard let res = batchResources[batch.key] else { return nil }
                    frameDrawCalls += 1
                    frameTriangleCount += (res.indexCount / 3) * batch.instanceCount
                    return WorldLitDrawItem(
                        vertexBuffer: res.vertexBuffer,
                        indexBuffer: res.indexBuffer,
                        indexCount: res.indexCount,
                        texture: res.texture,
                        instanceCount: batch.instanceCount,
                        baseInstance: 1 + batch.firstInstance
                    )
                }
                encodeWorldLitPass(
                    encoder: encoder,
                    frameUniforms: &frameUniforms,
                    instanceBuffer: instanceBuffer,
                    drawItems: drawItems
                )
                frameDrawCalls += 1
                frameTriangleCount += terrainIndexCount / 3
            }

            // 4. Water render pass (region water from `waterFogSettings` + cached water-prim GPU buffers)
            encodeWaterPass(encoder: encoder, frameUniforms: &frameUniforms, includeWaterPrims: true)
            frameDrawCalls += 1
            frameTriangleCount += regionWaterIndexCount / 3
            for waterEntry in waterPrimBufferCache.orderedEntries {
                frameDrawCalls += 1
                frameTriangleCount += waterEntry.indexCount / 3
            }

            // 4b. Interactive 3D Build Studio gizmo pass (always-on-top colored move/rotate/scale handles)
            let uiPassStartNs = Int64(DispatchTime.now().uptimeNanoseconds)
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
                    encoder.setDepthStencilState(gizmoDepthState)
                    encoder.setCullMode(.none)
                    encoder.setVertexBuffer(vBuf, offset: 0, index: 0)
                    encoder.setVertexBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 1)
                    encoder.setVertexBytes(&gizmoModel, length: MemoryLayout<MetalModelUniforms>.stride, index: 2)
                    encoder.setFragmentBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 0)
                    encoder.setFragmentBytes(&gizmoModel, length: MemoryLayout<MetalModelUniforms>.stride, index: 1)
                    encoder.setFragmentTexture(whiteTexture, index: 0)
                    encoder.setFragmentSamplerState(linearSampler, index: 0)
                    encoder.drawIndexedPrimitives(
                        type: .triangle,
                        indexCount: gizmoIndices.count,
                        indexType: .uint32,
                        indexBuffer: iBuf,
                        indexBufferOffset: 0
                    )
                    frameDrawCalls += 1
                    frameTriangleCount += gizmoIndices.count / 3
                }
            }
            let swapStartNs = Int64(DispatchTime.now().uptimeNanoseconds)
            encoder.endEncoding()
            commandBuffer.present(drawable)
            inFlightGroup.enter()
            let ringSemaphore = inFlightSemaphore
            let jankBudgetNs = Int64(1_250_000_000 / max(targetFrameRate, 1))
            commandBuffer.addCompletedHandler { [weak self] completedBuffer in
                let kernelStart = completedBuffer.kernelStartTime
                let gpuStart = completedBuffer.gpuStartTime
                let gpuEnd = completedBuffer.gpuEndTime
                if gpuEnd > gpuStart {
                    let gpuDurationNs = Int64((gpuEnd - gpuStart) * 1_000_000_000.0)
                    let uiToSwapNs: Int64
                    let totalDurationNs: Int64
                    if kernelStart > 0, gpuStart >= kernelStart {
                        uiToSwapNs = Int64((gpuStart - kernelStart) * 1_000_000_000.0)
                        totalDurationNs = Int64((gpuEnd - kernelStart) * 1_000_000_000.0)
                    } else {
                        uiToSwapNs = 0
                        totalDurationNs = gpuDurationNs
                    }
                    self?.framePacingTelemetry.recordFrameMetricsSample(
                        totalDurationNanos: totalDurationNs,
                        uiToSwapNanos: uiToSwapNs,
                        jank: totalDurationNs > jankBudgetNs,
                        sampleTimestampNanos: Int64(DispatchTime.now().uptimeNanoseconds)
                    )
                }
                ringSemaphore.signal()
                self?.inFlightGroup.leave()
            }
            commandBuffer.commit()
            let swapEndNs = Int64(DispatchTime.now().uptimeNanoseconds)
            lastDrawCallsCount = frameDrawCalls
            lastTriangleCount = frameTriangleCount
            lastDrawSyncNanos = max(drawSyncEndNs - drawSyncStartNs, 0)
            lastDrawUiNanos = max(swapStartNs - uiPassStartNs, 0)
            lastDrawSwapNanos = max(swapEndNs - swapStartNs, 0)
        }

        /// Renders a native offscreen 3D frame at the requested pixel dimensions via
        /// an offscreen `MTLTexture` + depth target, enforcing recording-consent
        /// silhouette/hide rules and reading back pixels off the main thread.
        func captureOffscreenSnapshot(
            request: SnapshotOffscreenCaptureRequest
        ) async -> SnapshotOffscreenFrame? {
            guard !destroyed else { return nil }
            let thermalCap = SnapshotPreviewPolicy.maxOffscreenDimension(
                thermalState: ProcessInfo.processInfo.thermalState,
                isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
            let safeCap = min(request.maxAllowedDimension, thermalCap)
            let clamped = SnapshotPreviewPolicy.clampCustomDimensions(
                width: request.width,
                height: request.height,
                maxDimension: safeCap
            )
            let width = clamped.width
            let height = clamped.height

            let colorDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: width,
                height: height,
                mipmapped: false
            )
            colorDesc.usage = [.renderTarget, .shaderRead]
            #if os(macOS)
                colorDesc.storageMode = .managed
            #else
                colorDesc.storageMode = .shared
            #endif

            let depthDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .depth32Float,
                width: width,
                height: height,
                mipmapped: false
            )
            depthDesc.usage = .renderTarget
            depthDesc.storageMode = .private

            guard let colorTexture = device.makeTexture(descriptor: colorDesc),
                  let depthTexture = device.makeTexture(descriptor: depthDesc),
                  let commandBuffer = commandQueue.makeCommandBuffer() else {
                return nil
            }

            let passDesc = MTLRenderPassDescriptor()
            passDesc.colorAttachments[0].texture = colorTexture
            passDesc.colorAttachments[0].loadAction = .clear
            passDesc.colorAttachments[0].storeAction = .store
            passDesc.colorAttachments[0].clearColor = MTLClearColor(red: 0.08, green: 0.14, blue: 0.24, alpha: 1.0)
            passDesc.depthAttachment.texture = depthTexture
            passDesc.depthAttachment.loadAction = .clear
            passDesc.depthAttachment.storeAction = .dontCare
            passDesc.depthAttachment.clearDepth = 1.0

            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) else {
                return nil
            }

            let pose = cameraPose
            let aspect = Float(width) / Float(max(height, 1))
            var frameUniforms = makeFrameUniforms(pose: pose, aspect: aspect, cameraEye: pose.eye)

            // 1. Sky dome pass
            encodeSkyPass(encoder: encoder, frameUniforms: &frameUniforms)

            // 2. Terrain + visible scene prims & avatars (with recording-consent enforcement)
            let culling = queryVisibleScene(pose: pose, viewportAspect: aspect)
            var offscreenInstances: [MetalModelUniforms] = []
            offscreenInstances.reserveCapacity(1 + culling.candidates.count)
            offscreenInstances.append(
                MetalModelUniforms(
                    modelMatrix: matrix_identity_float4x4,
                    tintColor: SIMD4<Float>(1, 1, 1, 1),
                    uvRepeatOffset: SIMD4<Float>(1, 1, 0, 0),
                    uvFlags: SIMD4<Float>(0, 0, 0, 0)
                )
            )
            var primDraws: [WorldLitDrawItem] = []

            for candidate in culling.candidates {
                guard let prim = primsByLocalId[candidate.object.localId] else { continue }
                if prim.isWaterPrim { continue }
                if !prim.isAvatar && isHudAttachmentPoint(prim.attachmentPoint) { continue }

                let ownerAvatar = prim.parentId > 0 ? primsByLocalId[prim.parentId] : nil
                let avatarRootId = ownerAvatar?.localId ?? prim.localId
                let isAvatarOrAttachment = prim.isAvatar || ownerAvatar?.isAvatar == true
                var tintColor = prim.color
                var forceSilhouette = false

                if isAvatarOrAttachment {
                    let isSelf = prim.isSelfAvatar
                        || ownerAvatar?.isSelfAvatar == true
                        || (selfAvatarLocalId != nil && avatarRootId == selfAvatarLocalId)
                    let isMuted = request.mutedAvatarLocalIds.contains(avatarRootId)
                    let consent: Bool? = request.optedOutAvatarLocalIds.contains(avatarRootId) ? false : nil
                    let decision = SnapshotRecordingConsentEvaluator.avatarRenderDecision(
                        recordingConsent: consent,
                        isSelf: isSelf,
                        isMuted: isMuted
                    )
                    if decision == .hidden {
                        continue
                    }
                    if decision == .silhouette {
                        forceSilhouette = true
                        tintColor = SIMD4<Float>(0.55, 0.57, 0.62, 1.0)
                    }
                }

                let modelMat = WorldCameraMath.modelMatrix(
                    position: prim.position,
                    rotation: prim.rotation,
                    scale: prim.scale
                )
                let appearance = prim.appearance(forFace: 0)
                let tex = forceSilhouette ? whiteTexture : (resolveGpuTexture(
                    id: appearance.textureId,
                    priorityTier: TexturePriorityTier.otherAvatarOrHud,
                    distanceSq: candidate.distSq
                ) ?? whiteTexture)
                let idx = offscreenInstances.count
                offscreenInstances.append(
                    MetalModelUniforms(
                        modelMatrix: modelMat,
                        tintColor: forceSilhouette ? tintColor : appearance.color,
                        uvRepeatOffset: SIMD4<Float>(
                            appearance.repeatU,
                            appearance.repeatV,
                            appearance.offsetU,
                            appearance.offsetV
                        ),
                        uvFlags: SIMD4<Float>(0, 0, appearance.fullbright ? 1.0 : 0.0, 0)
                    )
                )
                primDraws.append(WorldLitDrawItem(
                    vertexBuffer: cubeVertexBuffer,
                    indexBuffer: cubeIndexBuffer,
                    indexCount: cubeIndexCount,
                    texture: tex,
                    instanceCount: 1,
                    baseInstance: idx
                ))
            }

            if let instanceBuffer = device.makeBuffer(
                bytes: offscreenInstances,
                length: MemoryLayout<MetalModelUniforms>.stride * offscreenInstances.count,
                options: .storageModeShared
            ) {
                encodeWorldLitPass(
                    encoder: encoder,
                    frameUniforms: &frameUniforms,
                    instanceBuffer: instanceBuffer,
                    drawItems: primDraws
                )
            }

            // 3. Water pass
            encodeWaterPass(encoder: encoder, frameUniforms: &frameUniforms, includeWaterPrims: false)

            encoder.endEncoding()

            #if os(macOS)
                if let blit = commandBuffer.makeBlitCommandEncoder() {
                    blit.synchronize(resource: colorTexture)
                    blit.endEncoding()
                }
            #endif

            return await withCheckedContinuation { continuation in
                commandBuffer.addCompletedHandler { _ in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let bytesPerRow = width * 4
                        let byteCount = bytesPerRow * height
                        var bgra = [UInt8](repeating: 0, count: byteCount)
                        colorTexture.getBytes(
                            &bgra,
                            bytesPerRow: bytesPerRow,
                            from: MTLRegionMake2D(0, 0, width, height),
                            mipmapLevel: 0
                        )
                        // Convert BGRA8 -> RGBA8 off the main thread.
                        var idx = 0
                        while idx + 3 < byteCount {
                            let b = bgra[idx]
                            bgra[idx] = bgra[idx + 2]
                            bgra[idx + 2] = b
                            idx += 4
                        }
                        let frame = SnapshotOffscreenFrame(
                            rgbaPixels: Data(bgra),
                            width: width,
                            height: height
                        )
                        continuation.resume(returning: frame.isValid ? frame : nil)
                    }
                }
                commandBuffer.commit()
            }
        }

        // MARK: - Shared Render Pass Helpers

        private func makeFrameUniforms(
            pose: WorldEngineCameraPose,
            aspect: Float,
            cameraEye: SIMD3<Float>
        ) -> MetalFrameUniforms {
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

            let sunIntensityFactor = min(max(sqrt(max(skyConfig.sunIntensityLux, 0.0) / 60_000.0), 0.12), 1.35)
            return MetalFrameUniforms(
                viewProjection: viewProj,
                invViewProjection: invViewProj,
                cameraPosition: SIMD4<Float>(cameraEye.x, cameraEye.y, cameraEye.z, 1.0),
                sunDirection: SIMD4<Float>(
                    skyConfig.sunDirection.x,
                    skyConfig.sunDirection.y,
                    skyConfig.sunDirection.z,
                    skyConfig.hazeHorizon
                ),
                sunColor: SIMD4<Float>(
                    skyConfig.sunColor.x,
                    skyConfig.sunColor.y,
                    skyConfig.sunColor.z,
                    sunIntensityFactor
                ),
                ambientColor: SIMD4<Float>(
                    skyConfig.ambientColor.x,
                    skyConfig.ambientColor.y,
                    skyConfig.ambientColor.z,
                    skyConfig.starBrightness
                ),
                zenithColor: skyConfig.zenithColor,
                horizonColor: skyConfig.horizonColor,
                groundColor: skyConfig.groundColor,
                timeAndWater: SIMD4<Float>(elapsedSeconds, waterState.waterHeight, waterState.fogDensity, 0.5),
                waterFogColor: SIMD4<Float>(waterState.fogColor.x, waterState.fogColor.y, waterState.fogColor.z, 0.4),
                waterWaveDirs: SIMD4<Float>(waterState.waveDir1.x, waterState.waveDir1.y, waterState.waveDir2.x, waterState.waveDir2.y),
                studioLightPosAndRadius: studioLightPosAndRadius,
                studioLightColorAndIntensity: studioLightColorAndIntensity
            )
        }

        private func encodeSkyPass(
            encoder: MTLRenderCommandEncoder,
            frameUniforms: inout MetalFrameUniforms
        ) {
            encoder.setRenderPipelineState(skyPipeline)
            encoder.setDepthStencilState(skyDepthState)
            encoder.setFragmentBytes(&frameUniforms, length: MemoryLayout<MetalFrameUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        private func encodeWorldLitPass(
            encoder: MTLRenderCommandEncoder,
            frameUniforms: inout MetalFrameUniforms,
            instanceBuffer: MTLBuffer,
            drawItems: [WorldLitDrawItem]
        ) {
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

            for item in drawItems {
                encoder.setVertexBuffer(item.vertexBuffer, offset: 0, index: 0)
                encoder.setFragmentTexture(item.texture, index: 0)
                encoder.drawIndexedPrimitives(
                    type: .triangle,
                    indexCount: item.indexCount,
                    indexType: .uint32,
                    indexBuffer: item.indexBuffer,
                    indexBufferOffset: 0,
                    instanceCount: item.instanceCount,
                    baseVertex: 0,
                    baseInstance: item.baseInstance
                )
            }
        }

        private func encodeWaterPass(
            encoder: MTLRenderCommandEncoder,
            frameUniforms: inout MetalFrameUniforms,
            includeWaterPrims: Bool
        ) {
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

            guard includeWaterPrims else { return }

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
        }
    }

    // MARK: - Shared Accessibility Virtual Node Projection (any WorldRenderEngine)

    extension WorldRenderEngine {
        func buildVirtualNodes(for viewSize: CGSize) -> [WorldVirtualNode] {
            var nodes: [WorldVirtualNode] = []

            // 1. Worn HUD nodes first (hit priority beats scene objects), projected via UnifiedHudPresentationPolicy.fitMatrix
            let vpSize = SIMD2<Float>(Float(max(viewSize.width, 1)), Float(max(viewSize.height, 1)))
            let aspect = max(Double(vpSize.x / vpSize.y), 0.1)
            let hudPlans = visibleHudRenderPlans(viewportSize: vpSize, elapsedSeconds: 0)
            for plan in hudPlans.reversed() {
                let placements = plan.linkset.prims.map { prim in
                    WorldHudA11yPlacement(
                        localId: prim.localId,
                        position: prim.position,
                        rotation: prim.rotation,
                        scale: prim.scale,
                        knownName: prim.name,
                        hoverText: prim.hoverText
                    )
                }
                let hudNodes = WorldHudNodeBuilder.hudNodes(
                    placements: placements,
                    project: { hudPt in
                        let v = UnifiedHudPresentationPolicy.project(
                            UnifiedHudPresentationPolicy.Vec3(
                                x: Double(hudPt.x),
                                y: Double(hudPt.y),
                                z: Double(hudPt.z)
                            ),
                            matrix: plan.fitMatrix
                        )
                        let px = ((v.x / aspect) + 1.0) * 0.5 * Double(vpSize.x)
                        let py = (1.0 - v.y) * 0.5 * Double(vpSize.y)
                        return CGPoint(x: CGFloat(px), y: CGFloat(py))
                    },
                    viewSize: viewSize,
                    rootLabel: plan.linkset.label
                )
                nodes.append(contentsOf: hudNodes)
            }

            // 2. Nearby interactive scene nodes (sorted by squared distance ascending, excluding HUD prims)
            let pose = cameraPose
            let a11yPose = WorldCameraPose(
                eye: pose.eye,
                center: pose.center,
                up: pose.up,
                fovDegrees: pose.fovDegrees
            )
            let hudMemberIds = Set(hudLinksets.flatMap { $0.prims.map(\.localId) })
            let candidates: [WorldSceneA11yCandidate] = scenePrims
                .filter { !hudMemberIds.contains($0.localId) && ($0.isAvatar || !isHudAttachmentPoint($0.attachmentPoint)) }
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
        /// `FilamentWorldRenderEngine` on iOS) or an `MTKView` (for `MetalWorldRenderEngine`),
        /// a shared transparent `hudOverlayView` (`MTKView`) above both world backends, and
        /// the accessible `WorldSurfaceView` on top for touch drags, pinches, and VoiceOver.
        final class MetalWorldViewportContainerView: UIView {
            let mtkView = MTKView()
            #if os(iOS)
                let filamentLayerView = FilamentMetalLayerView()
            #endif
            let hudOverlayView = MTKView()
            let surfaceView = WorldSurfaceView()
            private(set) var hudOverlayRenderer: MetalHudOverlayRenderer?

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

                hudOverlayView.frame = bounds
                hudOverlayView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                hudOverlayView.isOpaque = false
                hudOverlayView.backgroundColor = .clear
                hudOverlayView.layer.isOpaque = false
                hudOverlayView.isUserInteractionEnabled = false
                hudOverlayView.isHidden = true
                hudOverlayView.isPaused = true
                addSubview(hudOverlayView)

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
                let overlayDevice: MTLDevice?
                #if os(iOS)
                    if let filamentEngine = engine as? FilamentWorldRenderEngine {
                        mtkView.isHidden = true
                        filamentLayerView.isHidden = false
                        filamentEngine.attach(to: filamentLayerView)
                        overlayDevice = MTLCreateSystemDefaultDevice()
                    } else {
                        filamentLayerView.isHidden = true
                        if let metalEngine = engine as? MetalWorldRenderEngine {
                            mtkView.isHidden = false
                            metalEngine.attach(to: mtkView)
                            overlayDevice = metalEngine.sharedMetalDevice
                        } else {
                            overlayDevice = MTLCreateSystemDefaultDevice()
                        }
                    }
                #else
                    if let metalEngine = engine as? MetalWorldRenderEngine {
                        mtkView.isHidden = false
                        metalEngine.attach(to: mtkView)
                        overlayDevice = metalEngine.sharedMetalDevice
                    } else {
                        overlayDevice = MTLCreateSystemDefaultDevice()
                    }
                #endif

                if let device = overlayDevice {
                    let renderer = hudOverlayRenderer ?? MetalHudOverlayRenderer(device: device)
                    hudOverlayRenderer = renderer
                    renderer?.attach(to: hudOverlayView, engine: engine)
                }
            }

            func setHudSuppressedForSnapshot(_ suppressed: Bool) {
                hudOverlayRenderer?.setSuppressedForSnapshot(suppressed)
            }

            func setNameTagsSuppressedForSnapshot(_ suppressed: Bool) {
                hudOverlayRenderer?.setNameTagsSuppressedForSnapshot(suppressed)
            }

            func tearDownHudOverlay() {
                hudOverlayRenderer?.tearDown()
                hudOverlayRenderer = nil
            }
        }

        /// SwiftUI `UIViewRepresentable` bridging any `WorldRenderEngine` + `WorldSurfaceView`.
        struct MetalWorldViewportRepresentable: UIViewRepresentable {
            let engine: any WorldRenderEngine
            let focusController: WorldInputFocusController
            var suppressHudForSnapshot: Bool = false
            var suppressNameTagsForSnapshot: Bool = false
            var onPickResult: (WorldPickResult?) -> Void
            var onActivateHudPrim: (WorldPickResult) -> Void
            var onGizmoTransformChanged: ((_ localId: Int64, _ transform: BuildStudioObjectTransform, _ isFinal: Bool) -> Void)?
            var onGizmoAlignHandleTapped: ((WorldGizmoAlignHandle) -> Void)?
            var onTerrainTap: ((_ worldPosition: SIMD3<Float>) -> Bool)?
            var onSurfaceDoubleTap: ((_ pick: WorldPickResult?, _ terrainPoint: SIMD3<Float>) -> Bool)?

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
                container.setHudSuppressedForSnapshot(suppressHudForSnapshot)
                container.setNameTagsSuppressedForSnapshot(suppressNameTagsForSnapshot)

                let surface = container.surfaceView
                let dragSession = GizmoDragSession()
                if let baseEngine = engine as? BaseWorldRenderEngine {
                    baseEngine.onVirtualNodesInvalidatedWithReason = { [weak surface] reason in
                        DispatchQueue.main.async {
                            surface?.invalidateVirtualNodes(reason: reason)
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
                          engine.gizmoState.mode != .align,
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
                        snap: engine.gizmoState.snap,
                        referenceRotation: engine.gizmoState.referenceRotation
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
                    if engine.gizmoState.mode == .align,
                       engine.gizmoState.isVisible,
                       let handle = engine.pickGizmoAlignHandle(at: pt, viewportSize: size) {
                        onGizmoAlignHandleTapped?(handle)
                        return true
                    }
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
                surface.onSurfaceDoubleTap = { [weak engine, weak surface] point in
                    guard let engine, let surface, let onSurfaceDoubleTap else { return false }
                    let size = SIMD2<Float>(Float(surface.bounds.width), Float(surface.bounds.height))
                    let pt = SIMD2<Float>(Float(point.x), Float(point.y))
                    let hit = engine.pickObject(at: pt, viewportSize: size)
                    let terrainPos = engine.pickTerrainPoint(at: pt, viewportSize: size)
                    return onSurfaceDoubleTap(hit, terrainPos)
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
                        let prim = engine.hudLinksets
                            .flatMap(\.prims)
                            .first { $0.localId == node.localId }
                            ?? engine.hudPrims.first { $0.localId == node.localId }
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
                        distanceMeters: prim.map { simd_length($0.position - engine.cameraPose.eye) } ?? 0,
                        clickAction: prim?.clickAction ?? 0
                    )
                    onPickResult(synth)
                    return true
                }

                return container
            }

            func updateUIView(_ uiView: MetalWorldViewportContainerView, context: Context) {
                uiView.setHudSuppressedForSnapshot(suppressHudForSnapshot)
                uiView.setNameTagsSuppressedForSnapshot(suppressNameTagsForSnapshot)
            }

            static func dismantleUIView(_ uiView: MetalWorldViewportContainerView, coordinator: ()) {
                uiView.tearDownHudOverlay()
                uiView.surfaceView.onWorldDragBegan = nil
                uiView.surfaceView.onWorldDragMoved = nil
                uiView.surfaceView.onWorldDragEnded = nil
                uiView.surfaceView.onWorldDragDelta = nil
                uiView.surfaceView.onPinchScale = nil
                uiView.surfaceView.onSurfaceTap = nil
                uiView.surfaceView.onSurfaceDoubleTap = nil
                uiView.surfaceView.virtualNodesProvider = nil
                uiView.surfaceView.virtualNodeClickHandler = nil
            }
        }
    #elseif canImport(AppKit)
        /// Composite `NSView` hosting either a `FilamentMetalLayerView` (for
        /// `FilamentWorldRenderEngine` on macOS) or an `MTKView` (for `MetalWorldRenderEngine`),
        /// a shared transparent `hudOverlayView` (`MTKView`) above both world backends, and
        /// the accessible `WorldSurfaceView` on top for mouse drags, scroll/pinch zoom, and VoiceOver.
        final class MetalWorldViewportContainerView: NSView {
            let mtkView = MTKView()
            #if os(macOS)
                let filamentLayerView = FilamentMetalLayerView()
            #endif
            let hudOverlayView = MTKView()
            let surfaceView = WorldSurfaceView()
            private(set) var hudOverlayRenderer: MetalHudOverlayRenderer?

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

                hudOverlayView.frame = bounds
                hudOverlayView.autoresizingMask = [.width, .height]
                hudOverlayView.wantsLayer = true
                hudOverlayView.layer?.isOpaque = false
                hudOverlayView.layer?.backgroundColor = NSColor.clear.cgColor
                hudOverlayView.isHidden = true
                hudOverlayView.isPaused = true
                addSubview(hudOverlayView)

                surfaceView.frame = bounds
                surfaceView.autoresizingMask = [.width, .height]
                addSubview(surfaceView)
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) {
                fatalError("init(coder:) has not been implemented")
            }

            func attachEngine(_ engine: any WorldRenderEngine) {
                let overlayDevice: MTLDevice?
                #if os(macOS)
                    if let filamentEngine = engine as? FilamentWorldRenderEngine {
                        mtkView.isHidden = true
                        filamentLayerView.isHidden = false
                        filamentEngine.attach(to: filamentLayerView)
                        overlayDevice = MTLCreateSystemDefaultDevice()
                    } else {
                        filamentLayerView.isHidden = true
                        if let metalEngine = engine as? MetalWorldRenderEngine {
                            mtkView.isHidden = false
                            metalEngine.attach(to: mtkView)
                            overlayDevice = metalEngine.sharedMetalDevice
                        } else {
                            overlayDevice = MTLCreateSystemDefaultDevice()
                        }
                    }
                #else
                    if let metalEngine = engine as? MetalWorldRenderEngine {
                        mtkView.isHidden = false
                        metalEngine.attach(to: mtkView)
                        overlayDevice = metalEngine.sharedMetalDevice
                    } else {
                        overlayDevice = MTLCreateSystemDefaultDevice()
                    }
                #endif

                if let device = overlayDevice {
                    let renderer = hudOverlayRenderer ?? MetalHudOverlayRenderer(device: device)
                    hudOverlayRenderer = renderer
                    renderer?.attach(to: hudOverlayView, engine: engine)
                }
            }

            func setHudSuppressedForSnapshot(_ suppressed: Bool) {
                hudOverlayRenderer?.setSuppressedForSnapshot(suppressed)
            }

            func setNameTagsSuppressedForSnapshot(_ suppressed: Bool) {
                hudOverlayRenderer?.setNameTagsSuppressedForSnapshot(suppressed)
            }

            func tearDownHudOverlay() {
                hudOverlayRenderer?.tearDown()
                hudOverlayRenderer = nil
            }
        }

        /// SwiftUI `NSViewRepresentable` bridging any `WorldRenderEngine` + `WorldSurfaceView` on macOS.
        struct MetalWorldViewportRepresentable: NSViewRepresentable {
            let engine: any WorldRenderEngine
            let focusController: WorldInputFocusController
            var suppressHudForSnapshot: Bool = false
            var suppressNameTagsForSnapshot: Bool = false
            var onPickResult: (WorldPickResult?) -> Void
            var onActivateHudPrim: (WorldPickResult) -> Void
            var onGizmoTransformChanged: ((_ localId: Int64, _ transform: BuildStudioObjectTransform, _ isFinal: Bool) -> Void)?
            var onGizmoAlignHandleTapped: ((WorldGizmoAlignHandle) -> Void)?
            var onTerrainTap: ((_ worldPosition: SIMD3<Float>) -> Bool)?
            var onSurfaceDoubleTap: ((_ pick: WorldPickResult?, _ terrainPoint: SIMD3<Float>) -> Bool)?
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
                container.setHudSuppressedForSnapshot(suppressHudForSnapshot)
                container.setNameTagsSuppressedForSnapshot(suppressNameTagsForSnapshot)

                let surface = container.surfaceView
                let dragSession = GizmoDragSession()
                if let baseEngine = engine as? BaseWorldRenderEngine {
                    baseEngine.onVirtualNodesInvalidatedWithReason = { [weak surface] reason in
                        DispatchQueue.main.async {
                            surface?.invalidateVirtualNodes(reason: reason)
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
                          engine.gizmoState.mode != .align,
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
                        snap: engine.gizmoState.snap,
                        referenceRotation: engine.gizmoState.referenceRotation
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
                    if engine.gizmoState.mode == .align,
                       engine.gizmoState.isVisible,
                       let handle = engine.pickGizmoAlignHandle(at: pt, viewportSize: size) {
                        onGizmoAlignHandleTapped?(handle)
                        return true
                    }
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
                surface.onSurfaceDoubleTap = { [weak engine, weak surface] point in
                    guard let engine, let surface, let onSurfaceDoubleTap else { return false }
                    let size = SIMD2<Float>(Float(surface.bounds.width), Float(surface.bounds.height))
                    let pt = SIMD2<Float>(Float(point.x), Float(point.y))
                    let hit = engine.pickObject(at: pt, viewportSize: size)
                    let terrainPos = engine.pickTerrainPoint(at: pt, viewportSize: size)
                    return onSurfaceDoubleTap(hit, terrainPos)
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
                        let prim = engine.hudLinksets
                            .flatMap(\.prims)
                            .first { $0.localId == node.localId }
                            ?? engine.hudPrims.first { $0.localId == node.localId }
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
                        distanceMeters: prim.map { simd_length($0.position - engine.cameraPose.eye) } ?? 0,
                        clickAction: prim?.clickAction ?? 0
                    )
                    onPickResult(synth)
                    return true
                }

                return container
            }

            func updateNSView(_ nsView: MetalWorldViewportContainerView, context: Context) {
                nsView.setHudSuppressedForSnapshot(suppressHudForSnapshot)
                nsView.setNameTagsSuppressedForSnapshot(suppressNameTagsForSnapshot)
            }

            static func dismantleNSView(_ nsView: MetalWorldViewportContainerView, coordinator: ()) {
                nsView.tearDownHudOverlay()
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
                nsView.surfaceView.onSurfaceDoubleTap = nil
                nsView.surfaceView.onSecondaryClick = nil
                nsView.surfaceView.virtualNodesProvider = nil
                nsView.surfaceView.virtualNodeClickHandler = nil
            }
        }
    #endif
#endif
