// Linkpoint for iOS & macOS — Shared transparent Metal multi-prim HUD overlay renderer.
//
// Hosted in a transparent `MTKView` (`isOpaque = false`, clear alpha 0, own depth buffer)
// positioned above both `FilamentMetalLayerView` (Metal 3) and `MTKView` (Reduced Metal)
// and below `WorldSurfaceView`. Consumes `UnifiedHudPresentationPolicy.fitMatrix`,
// `texAnimSteps`, and `VisibilityState` directly from `WorldRenderEngine`, shares decoded
// CPU/GPU texture buffers via `engine.resourcePool`, and pauses/hides when zero HUDs are
// visible or when backgrounded/suppressed so idle GPU cost is zero.

#if (canImport(UIKit) || canImport(AppKit)) && canImport(MetalKit)
    import Foundation
    import Metal
    import MetalKit
    import QuartzCore
    import simd
    #if canImport(UIKit)
        import UIKit
    #elseif canImport(AppKit)
        import AppKit
    #endif

    private struct MetalHudPrimUniforms {
        var mvpMatrix: simd_float4x4
        var normalMatrix: simd_float4x4
        var tintColor: SIMD4<Float>
        /// (repeatU, repeatV, offsetU, offsetV)
        var uvRepeatOffset: SIMD4<Float>
        /// (rotationRad, hasTexture, fullbright, alphaCutoff)
        var uvFlags: SIMD4<Float>
    }

    private let kMetalHudOverlayShaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct HudPrimUniforms {
        float4x4 mvpMatrix;
        float4x4 normalMatrix;
        float4 tintColor;
        float4 uvRepeatOffset;
        float4 uvFlags;
    };

    struct HudVertexIn {
        float3 position [[attribute(0)]];
        float3 normal   [[attribute(1)]];
        float4 color    [[attribute(2)]];
        float2 uv       [[attribute(3)]];
    };

    struct HudVertexOut {
        float4 position [[position]];
        float3 normal;
        float4 color;
        float2 uv;
    };

    vertex HudVertexOut hudPrimVertexShader(
        HudVertexIn in [[stage_in]],
        constant HudPrimUniforms& u [[buffer(1)]]
    ) {
        HudVertexOut out;
        out.position = u.mvpMatrix * float4(in.position, 1.0);
        float3x3 nMat = float3x3(
            u.normalMatrix[0].xyz,
            u.normalMatrix[1].xyz,
            u.normalMatrix[2].xyz
        );
        out.normal = normalize(nMat * in.normal);
        out.color = in.color * u.tintColor;
        out.uv = in.uv;
        return out;
    }

    fragment float4 hudPrimFragmentShader(
        HudVertexOut in [[stage_in]],
        constant HudPrimUniforms& u [[buffer(0)]],
        texture2d<float> baseColorTex [[texture(0)]],
        sampler linearSampler [[sampler(0)]]
    ) {
        float4 baseCol = in.color;
        if (u.uvFlags.y > 0.5) {
            float2 centered = in.uv - float2(0.5, 0.5);
            float c = cos(u.uvFlags.x);
            float s = sin(u.uvFlags.x);
            float2 rotated = float2(
                centered.x * c - centered.y * s,
                centered.x * s + centered.y * c
            ) + float2(0.5, 0.5);
            float2 uv = rotated * u.uvRepeatOffset.xy + u.uvRepeatOffset.zw;
            float4 texel = baseColorTex.sample(linearSampler, uv);
            baseCol *= texel;
        }

        if (u.uvFlags.w > 0.0 && baseCol.a < u.uvFlags.w) {
            discard_fragment();
        }

        float3 rgb;
        if (u.uvFlags.z > 0.5) {
            rgb = baseCol.rgb;
        } else {
            // Soft front-facing HUD key light so non-fullbright 3D HUD prims remain legible.
            float3 n = normalize(in.normal);
            float ndotl = max(dot(n, normalize(float3(-0.35, 0.25, 0.90))), 0.0);
            float shade = 0.72 + 0.28 * ndotl;
            rgb = baseCol.rgb * shade;
        }
        return float4(rgb, baseCol.a);
    }
    """

    private struct HudMeshCacheKey: Hashable {
        var sculptAssetId: UUID?
        var sculptRevision: UInt64
        var primParamsHash: Int

        init(prim: WorldRenderPrim, sculptRevision: UInt64) {
            sculptAssetId = prim.sculptAssetId
            self.sculptRevision = sculptRevision
            var hasher = Hasher()
            hasher.combine(prim.primParams.profileCurve)
            hasher.combine(prim.primParams.pathCurve)
            hasher.combine(prim.primParams.pathBegin.bitPattern)
            hasher.combine(prim.primParams.pathEnd.bitPattern)
            hasher.combine(prim.primParams.profileBegin.bitPattern)
            hasher.combine(prim.primParams.profileEnd.bitPattern)
            hasher.combine(prim.primParams.profileHollow.bitPattern)
            hasher.combine(prim.primParams.twist.bitPattern)
            hasher.combine(prim.primParams.twistBegin.bitPattern)
            hasher.combine(prim.primParams.taperX.bitPattern)
            hasher.combine(prim.primParams.taperY.bitPattern)
            primParamsHash = hasher.finalize()
        }
    }

    private struct HudSubmeshBuffers {
        let faceIndex: Int
        let vertexBuffer: MTLBuffer
        let indexBuffer: MTLBuffer
        let indexCount: Int
    }

    /// Shared transparent Metal renderer for multi-prim Second Life HUD linksets.
    final class MetalHudOverlayRenderer: NSObject, MTKViewDelegate {
        private static let maxCachedMeshes = 256
        private static let maxResidentTextures = 192
        private static let maxTextureUploadsPerFrame = 8

        let device: MTLDevice
        private let commandQueue: MTLCommandQueue
        private let opaquePipeline: MTLRenderPipelineState
        private let alphaPipeline: MTLRenderPipelineState
        private let opaqueDepthState: MTLDepthStencilState
        private let alphaDepthState: MTLDepthStencilState
        private let linearSampler: MTLSamplerState
        private let whiteTexture: MTLTexture
        private let fallbackCubeVertexBuffer: MTLBuffer
        private let fallbackCubeIndexBuffer: MTLBuffer
        private let fallbackCubeIndexCount: Int

        private weak var mtkView: MTKView?
        private weak var engine: (any WorldRenderEngine)?

        private var meshCache: [HudMeshCacheKey: [HudSubmeshBuffers]] = [:]
        private var overlayGpuTextures: [UUID: MTLTexture] = [:]
        private let startTimeSeconds: TimeInterval = CACurrentMediaTime()

        private var isBackgroundPaused = false
        private var isSuppressedForSnapshot = false
        private var isDestroyed = false
        private var lifecycleObservers: [NSObjectProtocol] = []

        init?(device: MTLDevice) {
            self.device = device
            guard let queue = device.makeCommandQueue() else { return nil }
            commandQueue = queue

            let library: MTLLibrary
            do {
                library = try device.makeLibrary(source: kMetalHudOverlayShaderSource, options: nil)
            } catch {
                return nil
            }

            let vertexDesc = MTLVertexDescriptor()
            vertexDesc.attributes[0].format = .float3
            vertexDesc.attributes[0].offset = MemoryLayout<WorldLitVertex>.offset(of: \.position) ?? 0
            vertexDesc.attributes[0].bufferIndex = 0
            vertexDesc.attributes[1].format = .float3
            vertexDesc.attributes[1].offset = MemoryLayout<WorldLitVertex>.offset(of: \.normal) ?? 16
            vertexDesc.attributes[1].bufferIndex = 0
            vertexDesc.attributes[2].format = .float4
            vertexDesc.attributes[2].offset = MemoryLayout<WorldLitVertex>.offset(of: \.color) ?? 32
            vertexDesc.attributes[2].bufferIndex = 0
            vertexDesc.attributes[3].format = .float2
            vertexDesc.attributes[3].offset = MemoryLayout<WorldLitVertex>.offset(of: \.uv) ?? 48
            vertexDesc.attributes[3].bufferIndex = 0
            vertexDesc.layouts[0].stride = MemoryLayout<WorldLitVertex>.stride
            vertexDesc.layouts[0].stepFunction = .perVertex

            let colorFormat: MTLPixelFormat = .bgra8Unorm
            let depthFormat: MTLPixelFormat = .depth32Float

            let opaqueDesc = MTLRenderPipelineDescriptor()
            opaqueDesc.vertexFunction = library.makeFunction(name: "hudPrimVertexShader")
            opaqueDesc.fragmentFunction = library.makeFunction(name: "hudPrimFragmentShader")
            opaqueDesc.vertexDescriptor = vertexDesc
            opaqueDesc.colorAttachments[0].pixelFormat = colorFormat
            opaqueDesc.colorAttachments[0].isBlendingEnabled = true
            opaqueDesc.colorAttachments[0].rgbBlendOperation = .add
            opaqueDesc.colorAttachments[0].alphaBlendOperation = .add
            opaqueDesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            opaqueDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            opaqueDesc.colorAttachments[0].sourceAlphaBlendFactor = .one
            opaqueDesc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            opaqueDesc.depthAttachmentPixelFormat = depthFormat

            let alphaDesc = opaqueDesc.copy() as? MTLRenderPipelineDescriptor ?? opaqueDesc

            guard let opaquePso = try? device.makeRenderPipelineState(descriptor: opaqueDesc),
                  let alphaPso = try? device.makeRenderPipelineState(descriptor: alphaDesc) else {
                return nil
            }
            opaquePipeline = opaquePso
            alphaPipeline = alphaPso

            let opaqueDepthDesc = MTLDepthStencilDescriptor()
            opaqueDepthDesc.depthCompareFunction = .lessEqual
            opaqueDepthDesc.isDepthWriteEnabled = true
            let alphaDepthDesc = MTLDepthStencilDescriptor()
            alphaDepthDesc.depthCompareFunction = .lessEqual
            alphaDepthDesc.isDepthWriteEnabled = false
            guard let opaqueDs = device.makeDepthStencilState(descriptor: opaqueDepthDesc),
                  let alphaDs = device.makeDepthStencilState(descriptor: alphaDepthDesc) else {
                return nil
            }
            opaqueDepthState = opaqueDs
            alphaDepthState = alphaDs

            let sampDesc = MTLSamplerDescriptor()
            sampDesc.minFilter = .linear
            sampDesc.magFilter = .linear
            sampDesc.sAddressMode = .repeat
            sampDesc.tAddressMode = .repeat
            guard let samp = device.makeSamplerState(descriptor: sampDesc) else { return nil }
            linearSampler = samp

            let whiteDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: 1,
                height: 1,
                mipmapped: false
            )
            whiteDesc.usage = [.shaderRead]
            guard let whiteTex = device.makeTexture(descriptor: whiteDesc) else { return nil }
            var pixel: [UInt8] = [255, 255, 255, 255]
            whiteTex.replace(
                region: MTLRegionMake2D(0, 0, 1, 1),
                mipmapLevel: 0,
                withBytes: &pixel,
                bytesPerRow: 4
            )
            whiteTexture = whiteTex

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
                return nil
            }
            fallbackCubeVertexBuffer = cvb
            fallbackCubeIndexBuffer = cib
            fallbackCubeIndexCount = cube.indices.count

            super.init()
            installLifecycleObservers()
        }

        deinit {
            removeLifecycleObservers()
        }

        func attach(to view: MTKView, engine: any WorldRenderEngine) {
            self.engine = engine
            mtkView = view

            view.device = device
            view.colorPixelFormat = .bgra8Unorm
            view.depthStencilPixelFormat = .depth32Float
            view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            view.clearDepth = 1.0
            view.framebufferOnly = true
            view.preferredFramesPerSecond = 60
            view.enableSetNeedsDisplay = false
            view.delegate = self

            #if canImport(UIKit)
                view.isOpaque = false
                view.backgroundColor = .clear
                view.layer.isOpaque = false
                view.isUserInteractionEnabled = false
            #elseif canImport(AppKit)
                view.wantsLayer = true
                view.layer?.isOpaque = false
                view.layer?.backgroundColor = NSColor.clear.cgColor
            #endif

            if let base = engine as? BaseWorldRenderEngine {
                let previous = base.onHudOverlayChanged
                base.onHudOverlayChanged = { [weak self] in
                    previous?()
                    DispatchQueue.main.async {
                        self?.syncOverlayVisibility()
                    }
                }
            }
            syncOverlayVisibility()
        }

        func setSuppressedForSnapshot(_ suppressed: Bool) {
            guard isSuppressedForSnapshot != suppressed else { return }
            isSuppressedForSnapshot = suppressed
            syncOverlayVisibility()
        }

        func pauseForBackground() {
            isBackgroundPaused = true
            syncOverlayVisibility()
        }

        func resumeFromBackground() {
            isBackgroundPaused = false
            syncOverlayVisibility()
        }

        func tearDown() {
            isDestroyed = true
            removeLifecycleObservers()
            mtkView?.isPaused = true
            mtkView?.isHidden = true
            mtkView?.delegate = nil
            meshCache.removeAll()
            overlayGpuTextures.removeAll()
        }

        func syncOverlayVisibility() {
            guard let view = mtkView else { return }
            let hasHuds = engine?.hasVisibleHuds ?? false
            let shouldRender = !isDestroyed && !isBackgroundPaused && !isSuppressedForSnapshot && hasHuds
            view.isHidden = !shouldRender
            view.isPaused = !shouldRender
        }

        // MARK: - MTKViewDelegate

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            _ = view
            _ = size
        }

        func draw(in view: MTKView) {
            guard !isDestroyed, !isBackgroundPaused, !isSuppressedForSnapshot,
                  let engine else {
                view.isPaused = true
                view.isHidden = true
                return
            }

            let vpW = Float(max(view.bounds.width, 1.0))
            let vpH = Float(max(view.bounds.height, 1.0))
            let elapsed = max(CACurrentMediaTime() - startTimeSeconds, 0)
            let plans = engine.visibleHudRenderPlans(
                viewportSize: SIMD2<Float>(vpW, vpH),
                elapsedSeconds: elapsed
            )

            guard !plans.isEmpty else {
                view.isPaused = true
                view.isHidden = true
                return
            }

            pumpSharedHudTextures(engine: engine)

            guard let renderPass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable,
                  let commandBuffer = commandQueue.makeCommandBuffer() else {
                return
            }
            renderPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            renderPass.colorAttachments[0].loadAction = .clear
            renderPass.depthAttachment.clearDepth = 1.0
            renderPass.depthAttachment.loadAction = .clear

            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else {
                return
            }

            let aspect = max(vpW / vpH, 0.1)
            let orthoClip = Self.orthoClipMatrix(aspect: aspect)

            struct HudDrawItem {
                var submesh: HudSubmeshBuffers
                var uniforms: MetalHudPrimUniforms
                var texture: MTLTexture
                var isTransparent: Bool
            }

            var opaqueDraws: [HudDrawItem] = []
            var transparentDraws: [HudDrawItem] = []

            for plan in plans {
                let fitMat = Self.simdMatrix(fromColumnMajor: plan.fitMatrix)
                let viewClipMat = orthoClip * fitMat
                let animatedFaceKeys = Set(plan.texAnimSteps.map { "\($0.localId)-\($0.faceIndex)" })

                for prim in plan.linkset.prims {
                    let primModel = WorldCameraMath.modelMatrix(
                        position: prim.position,
                        rotation: prim.rotation,
                        scale: prim.scale
                    )
                    let mvp = viewClipMat * primModel
                    let normalMat = WorldCameraMath.modelMatrix(
                        position: .zero,
                        rotation: prim.rotation,
                        scale: SIMD3<Float>(1, 1, 1)
                    )
                    let submeshes = submeshesForPrim(prim, meshSupply: engine.meshSupply)
                    let primUid = UInt64(bitPattern: prim.localId)

                    for sub in submeshes {
                        let appearance = prim.appearance(forFace: sub.faceIndex)
                        var repU = appearance.repeatU
                        var repV = appearance.repeatV
                        var offU = appearance.offsetU
                        var offV = appearance.offsetV
                        var rot = appearance.rotation

                        if let anim = prim.textureAnim,
                           anim.appliesTo(faceIndex: sub.faceIndex),
                           animatedFaceKeys.contains("\(primUid)-\(sub.faceIndex)")
                           || anim.face == WorldPrimTextureAnim.allSidesFace
                           || anim.face == 255 {
                            let animated = anim.evaluateUvTransform(
                                elapsedSeconds: elapsed,
                                base: appearance
                            )
                            repU = animated.repeatU
                            repV = animated.repeatV
                            offU = animated.offsetU
                            offV = animated.offsetV
                            rot = animated.rotation
                        }

                        let tex = resolveSharedGpuTexture(
                            id: appearance.textureId,
                            engine: engine
                        )
                        let hasTexture: Float = tex != nil ? 1.0 : 0.0
                        let fullbright: Float = appearance.fullbright ? 1.0 : 0.0
                        let isTransparent = appearance.color.w < 0.99 || tex != nil
                        let uniforms = MetalHudPrimUniforms(
                            mvpMatrix: mvp,
                            normalMatrix: normalMat,
                            tintColor: appearance.color,
                            uvRepeatOffset: SIMD4<Float>(repU, repV, offU, offV),
                            uvFlags: SIMD4<Float>(rot, hasTexture, fullbright, 0.01)
                        )
                        let item = HudDrawItem(
                            submesh: sub,
                            uniforms: uniforms,
                            texture: tex ?? whiteTexture,
                            isTransparent: isTransparent
                        )
                        if isTransparent {
                            transparentDraws.append(item)
                        } else {
                            opaqueDraws.append(item)
                        }
                    }
                }
            }

            encoder.setFrontFacing(.counterClockwise)
            encoder.setCullMode(.none)

            if !opaqueDraws.isEmpty {
                encoder.setRenderPipelineState(opaquePipeline)
                encoder.setDepthStencilState(opaqueDepthState)
                encoder.setFragmentSamplerState(linearSampler, index: 0)
                for item in opaqueDraws {
                    var uniforms = item.uniforms
                    encoder.setVertexBuffer(item.submesh.vertexBuffer, offset: 0, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<MetalHudPrimUniforms>.stride, index: 1)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MetalHudPrimUniforms>.stride, index: 0)
                    encoder.setFragmentTexture(item.texture, index: 0)
                    encoder.drawIndexedPrimitives(
                        type: .triangle,
                        indexCount: item.submesh.indexCount,
                        indexType: .uint32,
                        indexBuffer: item.submesh.indexBuffer,
                        indexBufferOffset: 0
                    )
                }
            }

            if !transparentDraws.isEmpty {
                encoder.setRenderPipelineState(alphaPipeline)
                encoder.setDepthStencilState(alphaDepthState)
                encoder.setFragmentSamplerState(linearSampler, index: 0)
                for item in transparentDraws {
                    var uniforms = item.uniforms
                    encoder.setVertexBuffer(item.submesh.vertexBuffer, offset: 0, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<MetalHudPrimUniforms>.stride, index: 1)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MetalHudPrimUniforms>.stride, index: 0)
                    encoder.setFragmentTexture(item.texture, index: 0)
                    encoder.drawIndexedPrimitives(
                        type: .triangle,
                        indexCount: item.submesh.indexCount,
                        indexType: .uint32,
                        indexBuffer: item.submesh.indexBuffer,
                        indexBufferOffset: 0
                    )
                }
            }

            encoder.endEncoding()
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }

        // MARK: - Projection & Geometry Helpers

        /// Maps ortho view space `(viewX in [-aspect, +aspect], viewY in [-1, +1], viewZ)`
        /// to Metal clip space `(ndcX in [-1, 1], ndcY in [-1, 1], ndcZ in [0, 1])` where
        /// larger `viewZ` (closer HUD layers / smaller SL `p.x`) maps to smaller `ndcZ`.
        static func orthoClipMatrix(aspect: Float) -> simd_float4x4 {
            let invAspect = 1.0 / max(aspect, 0.1)
            return simd_float4x4(
                SIMD4<Float>(invAspect, 0, 0, 0),
                SIMD4<Float>(0, 1, 0, 0),
                SIMD4<Float>(0, 0, -0.5, 0),
                SIMD4<Float>(0, 0, 0.5, 1)
            )
        }

        static func simdMatrix(fromColumnMajor m: [Double]) -> simd_float4x4 {
            guard m.count == 16 else { return matrix_identity_float4x4 }
            return simd_float4x4(
                SIMD4<Float>(Float(m[0]), Float(m[1]), Float(m[2]), Float(m[3])),
                SIMD4<Float>(Float(m[4]), Float(m[5]), Float(m[6]), Float(m[7])),
                SIMD4<Float>(Float(m[8]), Float(m[9]), Float(m[10]), Float(m[11])),
                SIMD4<Float>(Float(m[12]), Float(m[13]), Float(m[14]), Float(m[15]))
            )
        }

        private func submeshesForPrim(
            _ prim: WorldRenderPrim,
            meshSupply: WaterPrimMeshSupply?
        ) -> [HudSubmeshBuffers] {
            let rev = prim.sculptAssetId.flatMap { meshSupply?.revision(for: $0) } ?? 0
            let key = HudMeshCacheKey(prim: prim, sculptRevision: rev)
            if let cached = meshCache[key] {
                return cached
            }

            let built = WorldPrimGeometryBuilder.buildSubmeshes(for: prim, meshSupply: meshSupply)
            var gpuSubmeshes: [HudSubmeshBuffers] = []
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
                gpuSubmeshes.append(HudSubmeshBuffers(
                    faceIndex: sub.faceIndex,
                    vertexBuffer: vb,
                    indexBuffer: ib,
                    indexCount: sub.indices.count
                ))
            }

            if gpuSubmeshes.isEmpty {
                gpuSubmeshes.append(HudSubmeshBuffers(
                    faceIndex: 0,
                    vertexBuffer: fallbackCubeVertexBuffer,
                    indexBuffer: fallbackCubeIndexBuffer,
                    indexCount: fallbackCubeIndexCount
                ))
            }

            if meshCache.count >= Self.maxCachedMeshes {
                meshCache.removeAll(keepingCapacity: true)
            }
            meshCache[key] = gpuSubmeshes
            return gpuSubmeshes
        }

        // MARK: - Shared Texture Cache (Zero Duplicate Decode)

        private func resolveSharedGpuTexture(
            id: UUID?,
            engine: any WorldRenderEngine
        ) -> MTLTexture? {
            guard let id else { return nil }

            // 1. Reuse resident GPU texture directly when Reduced Metal shares our MTLDevice.
            if let metalEngine = engine as? MetalWorldRenderEngine,
               metalEngine.sharedMetalDevice === device,
               let sharedTex = metalEngine.sharedGpuTexture(for: id) {
                return sharedTex
            }

            // 2. Check overlay's own MTLTexture cache.
            if let existing = overlayGpuTextures[id] {
                return existing
            }

            // 3. Upload directly from the shared decoded CPU slab if already in `engine.resourcePool`.
            if let entry = engine.resourcePool.peekTexture(id: id),
               let uploaded = uploadOverlayTexture(id: id, entry: entry) {
                return uploaded
            }

            // 4. Otherwise request an async decode through the shared streamer (no duplicate fetch).
            if let fetcher = engine.textureFetchSource {
                _ = engine.resourcePool.textureStreamer.requestStreamAsync(
                    fetcher: fetcher,
                    id: id,
                    priorityTier: TexturePriorityTier.otherAvatarOrHud,
                    distanceSq: 0,
                    targetMaxDimension: 1024,
                    prepareTopDownSlab: true,
                    enqueueGpuUploadIfPooled: true
                )
            }
            return nil
        }

        private func pumpSharedHudTextures(engine: any WorldRenderEngine) {
            guard let fetcher = engine.textureFetchSource else { return }
            _ = engine.resourcePool.textureStreamer.pumpAsyncStreams(fetcher: fetcher)
            var uploads = 0
            for linkset in engine.hudLinksets {
                for prim in linkset.prims {
                    if let defId = prim.defaultTextureId,
                       overlayGpuTextures[defId] == nil,
                       let entry = engine.resourcePool.peekTexture(id: defId) {
                        _ = uploadOverlayTexture(id: defId, entry: entry)
                        uploads += 1
                        if uploads >= Self.maxTextureUploadsPerFrame { return }
                    }
                    for appearance in prim.faceAppearances.values {
                        if let texId = appearance.textureId,
                           overlayGpuTextures[texId] == nil,
                           let entry = engine.resourcePool.peekTexture(id: texId) {
                            _ = uploadOverlayTexture(id: texId, entry: entry)
                            uploads += 1
                            if uploads >= Self.maxTextureUploadsPerFrame { return }
                        }
                    }
                }
            }
        }

        private func uploadOverlayTexture(id: UUID, entry: SharedTextureEntry) -> MTLTexture? {
            let width = entry.data.width
            let height = entry.data.height
            guard width > 0, height > 0,
                  let rgba = entry.metalTopDownLevel0 ?? entry.data.levels.first,
                  rgba.count >= width * height * 4 else {
                return nil
            }
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: width,
                height: height,
                mipmapped: false
            )
            desc.usage = [.shaderRead]
            guard let tex = device.makeTexture(descriptor: desc) else { return nil }
            rgba.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                tex.replace(
                    region: MTLRegionMake2D(0, 0, width, height),
                    mipmapLevel: 0,
                    withBytes: base,
                    bytesPerRow: width * 4
                )
            }
            if overlayGpuTextures.count >= Self.maxResidentTextures {
                overlayGpuTextures.removeAll(keepingCapacity: true)
            }
            overlayGpuTextures[id] = tex
            return tex
        }

        // MARK: - App Lifecycle Observers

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
#endif
