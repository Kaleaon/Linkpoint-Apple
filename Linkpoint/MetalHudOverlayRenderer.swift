// Linkpoint for iOS & macOS — Shared transparent Metal multi-prim HUD overlay renderer.
//
// Hosted in a transparent `MTKView` (`isOpaque = false`, clear alpha 0, own depth buffer)
// positioned above both `FilamentMetalLayerView` (Metal 3) and `MTKView` (Reduced Metal)
// and below `WorldSurfaceView`. Consumes `UnifiedHudPresentationPolicy.fitMatrix`,
// `texAnimSteps`, and `VisibilityState` directly from `WorldRenderEngine`, shares decoded
// CPU/GPU texture buffers via `engine.resourcePool`, and pauses/hides when zero HUDs are
// visible or when backgrounded/suppressed so idle GPU cost is zero.

#if (canImport(UIKit) || canImport(AppKit)) && canImport(MetalKit)
    import CoreGraphics
    import CoreText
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

    private struct MetalBillboardInstance {
        var ndcCenter: SIMD2<Float>
        var ndcHalfSize: SIMD2<Float>
        var uvRect: SIMD4<Float>
        var tintAlpha: SIMD4<Float>
    }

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

    struct BillboardInstance {
        float2 ndcCenter;
        float2 ndcHalfSize;
        float4 uvRect;
        float4 tintAlpha;
    };

    struct BillboardVertexOut {
        float4 position [[position]];
        float2 uv;
        float4 tintAlpha;
    };

    vertex BillboardVertexOut billboardQuadVertexShader(
        uint vertexId [[vertex_id]],
        uint instanceId [[instance_id]],
        constant BillboardInstance* instances [[buffer(0)]]
    ) {
        constexpr float2 corners[4] = {
            float2(-1.0, -1.0),
            float2( 1.0, -1.0),
            float2(-1.0,  1.0),
            float2( 1.0,  1.0)
        };
        constexpr float2 cornerUVs[4] = {
            float2(0.0, 1.0),
            float2(1.0, 1.0),
            float2(0.0, 0.0),
            float2(1.0, 0.0)
        };
        BillboardInstance inst = instances[instanceId];
        float2 corner = corners[vertexId];
        float2 uvT = cornerUVs[vertexId];
        BillboardVertexOut out;
        out.position = float4(inst.ndcCenter + corner * inst.ndcHalfSize, 0.0, 1.0);
        out.uv = mix(inst.uvRect.xy, inst.uvRect.zw, uvT);
        out.tintAlpha = inst.tintAlpha;
        return out;
    }

    fragment float4 billboardQuadFragmentShader(
        BillboardVertexOut in [[stage_in]],
        texture2d<float> atlasTex [[texture(0)]],
        sampler linearSampler [[sampler(0)]]
    ) {
        float4 texel = atlasTex.sample(linearSampler, in.uv);
        return texel * in.tintAlpha.a;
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

    /// Bounded Retina CoreText + CoreGraphics rasterizer and shelf-packed `MTLTexture` atlas
    /// for 3D avatar name tags and multi-line `llSetText` floating object hover text.
    private final class WorldBillboardTextureAtlas {
        static let atlasDimension = 2048
        static let maxCachedLabels = 192
        static let maxLines = 8
        static let maxLineWidthPt: CGFloat = 260.0
        static let maxPixelWidth = 512
        static let maxPixelHeight = 256

        let atlasTexture: MTLTexture
        private var packer = BillboardAtlasPacker<WorldBillboardTextureKey>(
            atlasWidth: WorldBillboardTextureAtlas.atlasDimension,
            atlasHeight: WorldBillboardTextureAtlas.atlasDimension,
            maxEntries: WorldBillboardTextureAtlas.maxCachedLabels,
            padding: 2
        )

        init?(device: MTLDevice) {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm,
                width: Self.atlasDimension,
                height: Self.atlasDimension,
                mipmapped: false
            )
            desc.usage = [.shaderRead]
            guard let tex = device.makeTexture(descriptor: desc) else {
                return nil
            }
            atlasTexture = tex
        }

        func region(
            for descriptor: WorldBillboardLabelDescriptor,
            contentScale: CGFloat,
            baseFontPointSize: CGFloat
        ) -> (region: BillboardAtlasRegion, didReset: Bool)? {
            if let cached = packer.lookup(descriptor.cacheKey) {
                return (cached, false)
            }
            guard let raster = rasterize(
                descriptor: descriptor,
                contentScale: contentScale,
                baseFontPointSize: baseFontPointSize
            ) else {
                return nil
            }
            guard let allocated = packer.allocate(
                for: descriptor.cacheKey,
                pixelWidth: raster.pixelWidth,
                pixelHeight: raster.pixelHeight,
                pointWidth: raster.pointWidth,
                pointHeight: raster.pointHeight
            ) else {
                return nil
            }
            raster.rgbaBytes.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                atlasTexture.replace(
                    region: MTLRegionMake2D(
                        allocated.region.pixelX,
                        allocated.region.pixelY,
                        allocated.region.pixelWidth,
                        allocated.region.pixelHeight
                    ),
                    mipmapLevel: 0,
                    withBytes: base,
                    bytesPerRow: raster.pixelWidth * 4
                )
            }
            return (allocated.region, allocated.didResetAtlas)
        }

        func reset() {
            packer.reset()
        }

        private struct RasterizedLabel {
            let rgbaBytes: [UInt8]
            let pixelWidth: Int
            let pixelHeight: Int
            let pointWidth: Float
            let pointHeight: Float
        }

        private func rasterize(
            descriptor: WorldBillboardLabelDescriptor,
            contentScale: CGFloat,
            baseFontPointSize: CGFloat
        ) -> RasterizedLabel? {
            let scale = min(max(contentScale, 1.0), 3.0)
            let primarySize = min(max(baseFontPointSize, 10.0), 22.0)
            let secondarySize = max(primarySize - 2.0, 9.0)

            let primaryColor = CGColor(
                red: CGFloat(min(max(descriptor.textColor.x, 0), 1)),
                green: CGFloat(min(max(descriptor.textColor.y, 0), 1)),
                blue: CGFloat(min(max(descriptor.textColor.z, 0), 1)),
                alpha: 1.0
            )
            let secondaryColor = CGColor(red: 0.84, green: 0.88, blue: 0.94, alpha: 0.92)

            let primaryFont = Self.platformFont(size: primarySize, bold: descriptor.kind == .avatarNameTag)
            let secondaryFont = Self.platformFont(size: secondarySize, bold: false)

            var rawLines: [(text: String, font: CTFont, color: CGColor)] = []
            let splitPrimary = descriptor.primaryText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            for line in splitPrimary.prefix(Self.maxLines) {
                rawLines.append((line, primaryFont, primaryColor))
            }
            if let secondary = descriptor.secondaryText, !secondary.isEmpty, rawLines.count < Self.maxLines {
                rawLines.append((secondary, secondaryFont, secondaryColor))
            }
            guard !rawLines.isEmpty else { return nil }

            struct MeasuredLine {
                let ctLine: CTLine
                let width: CGFloat
                let ascent: CGFloat
                let descent: CGFloat
                let leading: CGFloat
                var lineHeight: CGFloat { ascent + descent + max(leading, 2.0) }
            }

            var measured: [MeasuredLine] = []
            measured.reserveCapacity(rawLines.count)
            var maxLineW: CGFloat = 0
            var totalTextH: CGFloat = 0

            for item in rawLines {
                let attrs: [NSAttributedString.Key: Any] = [
                    NSAttributedString.Key(kCTFontAttributeName as String): item.font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): item.color,
                ]
                let attrStr = NSAttributedString(string: item.text, attributes: attrs)
                var ctLine = CTLineCreateWithAttributedString(attrStr)
                var ascent: CGFloat = 0
                var descent: CGFloat = 0
                var leading: CGFloat = 0
                var width = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading))
                if width > Self.maxLineWidthPt {
                    let ellipsisAttr = NSAttributedString(string: "…", attributes: attrs)
                    let token = CTLineCreateWithAttributedString(ellipsisAttr)
                    if let truncated = CTLineCreateTruncatedLine(ctLine, Double(Self.maxLineWidthPt), .end, token) {
                        ctLine = truncated
                        width = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading))
                    }
                }
                let entry = MeasuredLine(
                    ctLine: ctLine,
                    width: width,
                    ascent: ascent,
                    descent: descent,
                    leading: leading
                )
                measured.append(entry)
                maxLineW = max(maxLineW, width)
                totalTextH += entry.lineHeight
            }

            let padX: CGFloat = descriptor.hasBackdrop ? 9.0 : 6.0
            let padY: CGFloat = descriptor.hasBackdrop ? 5.0 : 4.0
            let pointW = min(max(ceil(maxLineW + padX * 2.0), 16.0), CGFloat(Self.maxPixelWidth) / scale)
            let pointH = min(max(ceil(totalTextH + padY * 2.0), 16.0), CGFloat(Self.maxPixelHeight) / scale)
            let pixelW = min(max(Int(ceil(pointW * scale)), 16), Self.maxPixelWidth)
            let pixelH = min(max(Int(ceil(pointH * scale)), 16), Self.maxPixelHeight)

            var bytes = [UInt8](repeating: 0, count: pixelW * pixelH * 4)
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

            let rendered: Bool = bytes.withUnsafeMutableBytes { rawBuf in
                guard let base = rawBuf.baseAddress,
                      let ctx = CGContext(
                          data: base,
                          width: pixelW,
                          height: pixelH,
                          bitsPerComponent: 8,
                          bytesPerRow: pixelW * 4,
                          space: colorSpace,
                          bitmapInfo: bitmapInfo.rawValue
                      ) else {
                    return false
                }
                ctx.clear(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
                ctx.scaleBy(x: CGFloat(pixelW) / pointW, y: CGFloat(pixelH) / pointH)
                ctx.setAllowsAntialiasing(true)
                ctx.setShouldAntialias(true)
                ctx.setAllowsFontSmoothing(true)
                ctx.setShouldSmoothFonts(true)

                let pillRect = CGRect(x: 0.5, y: 0.5, width: pointW - 1.0, height: pointH - 1.0)
                let radius: CGFloat = descriptor.hasBackdrop ? 7.0 : 5.0
                let pillPath = CGPath(
                    roundedRect: pillRect,
                    cornerWidth: radius,
                    cornerHeight: radius,
                    transform: nil
                )
                if descriptor.hasBackdrop {
                    ctx.setFillColor(CGColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 0.74))
                    ctx.addPath(pillPath)
                    ctx.fillPath()
                    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.18))
                    ctx.setLineWidth(0.75)
                    ctx.addPath(pillPath)
                    ctx.strokePath()
                } else {
                    ctx.setFillColor(CGColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 0.46))
                    ctx.addPath(pillPath)
                    ctx.fillPath()
                }

                ctx.setShadow(
                    offset: CGSize(width: 0, height: -0.75),
                    blur: 1.5,
                    color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.85)
                )

                var cursorTopY = pointH - padY
                for line in measured {
                    let baselineY = cursorTopY - line.ascent
                    let x = max((pointW - line.width) * 0.5, padX)
                    ctx.textMatrix = .identity
                    ctx.textPosition = CGPoint(x: x, y: baselineY)
                    CTLineDraw(line.ctLine, ctx)
                    cursorTopY -= line.lineHeight
                }
                return true
            }

            guard rendered else { return nil }
            return RasterizedLabel(
                rgbaBytes: bytes,
                pixelWidth: pixelW,
                pixelHeight: pixelH,
                pointWidth: Float(pointW),
                pointHeight: Float(pointH)
            )
        }

        private static func platformFont(size: CGFloat, bold: Bool) -> CTFont {
            #if canImport(UIKit)
                let font = UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
                return font as CTFont
            #elseif canImport(AppKit)
                let font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
                return font as CTFont
            #else
                return CTFontCreateUIFontForLanguage(.system, size, nil)
                    ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            #endif
        }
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
        private let billboardPipeline: MTLRenderPipelineState
        private let opaqueDepthState: MTLDepthStencilState
        private let alphaDepthState: MTLDepthStencilState
        private let billboardDepthState: MTLDepthStencilState
        private let linearSampler: MTLSamplerState
        private let clampLinearSampler: MTLSamplerState
        private let whiteTexture: MTLTexture
        private let fallbackCubeVertexBuffer: MTLBuffer
        private let fallbackCubeIndexBuffer: MTLBuffer
        private let fallbackCubeIndexCount: Int

        private weak var mtkView: MTKView?
        private weak var engine: (any WorldRenderEngine)?

        private var meshCache: [HudMeshCacheKey: [HudSubmeshBuffers]] = [:]
        private var overlayGpuTextures: [UUID: MTLTexture] = [:]
        private var billboardAtlas: WorldBillboardTextureAtlas?
        private let startTimeSeconds: TimeInterval = CACurrentMediaTime()

        private var isBackgroundPaused = false
        private var isSuppressedForSnapshot = false
        private var isNameTagsSuppressedForSnapshot = false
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

            let billboardDesc = MTLRenderPipelineDescriptor()
            billboardDesc.vertexFunction = library.makeFunction(name: "billboardQuadVertexShader")
            billboardDesc.fragmentFunction = library.makeFunction(name: "billboardQuadFragmentShader")
            billboardDesc.colorAttachments[0].pixelFormat = colorFormat
            billboardDesc.colorAttachments[0].isBlendingEnabled = true
            billboardDesc.colorAttachments[0].rgbBlendOperation = .add
            billboardDesc.colorAttachments[0].alphaBlendOperation = .add
            billboardDesc.colorAttachments[0].sourceRGBBlendFactor = .one
            billboardDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            billboardDesc.colorAttachments[0].sourceAlphaBlendFactor = .one
            billboardDesc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            billboardDesc.depthAttachmentPixelFormat = depthFormat

            guard let opaquePso = try? device.makeRenderPipelineState(descriptor: opaqueDesc),
                  let alphaPso = try? device.makeRenderPipelineState(descriptor: alphaDesc),
                  let billboardPso = try? device.makeRenderPipelineState(descriptor: billboardDesc) else {
                return nil
            }
            opaquePipeline = opaquePso
            alphaPipeline = alphaPso
            billboardPipeline = billboardPso

            let opaqueDepthDesc = MTLDepthStencilDescriptor()
            opaqueDepthDesc.depthCompareFunction = .lessEqual
            opaqueDepthDesc.isDepthWriteEnabled = true
            let alphaDepthDesc = MTLDepthStencilDescriptor()
            alphaDepthDesc.depthCompareFunction = .lessEqual
            alphaDepthDesc.isDepthWriteEnabled = false
            let billboardDepthDesc = MTLDepthStencilDescriptor()
            billboardDepthDesc.depthCompareFunction = .always
            billboardDepthDesc.isDepthWriteEnabled = false
            guard let opaqueDs = device.makeDepthStencilState(descriptor: opaqueDepthDesc),
                  let alphaDs = device.makeDepthStencilState(descriptor: alphaDepthDesc),
                  let billboardDs = device.makeDepthStencilState(descriptor: billboardDepthDesc) else {
                return nil
            }
            opaqueDepthState = opaqueDs
            alphaDepthState = alphaDs
            billboardDepthState = billboardDs

            let sampDesc = MTLSamplerDescriptor()
            sampDesc.minFilter = .linear
            sampDesc.magFilter = .linear
            sampDesc.sAddressMode = .repeat
            sampDesc.tAddressMode = .repeat
            let clampSampDesc = MTLSamplerDescriptor()
            clampSampDesc.minFilter = .linear
            clampSampDesc.magFilter = .linear
            clampSampDesc.sAddressMode = .clampToEdge
            clampSampDesc.tAddressMode = .clampToEdge
            guard let samp = device.makeSamplerState(descriptor: sampDesc),
                  let clampSamp = device.makeSamplerState(descriptor: clampSampDesc) else {
                return nil
            }
            linearSampler = samp
            clampLinearSampler = clampSamp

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

        func setNameTagsSuppressedForSnapshot(_ suppressed: Bool) {
            guard isNameTagsSuppressedForSnapshot != suppressed else { return }
            isNameTagsSuppressedForSnapshot = suppressed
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
            billboardAtlas?.reset()
            billboardAtlas = nil
        }

        func syncOverlayVisibility() {
            guard let view = mtkView else { return }
            let hasHuds = !isSuppressedForSnapshot && (engine?.hasVisibleHuds ?? false)
            let hasLabels = !isNameTagsSuppressedForSnapshot && (engine?.hasVisibleInWorldLabels ?? false)
            let shouldRender = !isDestroyed && !isBackgroundPaused && (hasHuds || hasLabels)
            view.isHidden = !shouldRender
            view.isPaused = !shouldRender
        }

        // MARK: - MTKViewDelegate

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            _ = view
            _ = size
        }

        func draw(in view: MTKView) {
            guard !isDestroyed, !isBackgroundPaused, let engine else {
                view.isPaused = true
                view.isHidden = true
                return
            }

            let allowHuds = !isSuppressedForSnapshot
            let allowLabels = !isNameTagsSuppressedForSnapshot
            let hasEligibleLabels = allowLabels && engine.hasVisibleInWorldLabels

            let vpW = Float(max(view.bounds.width, 1.0))
            let vpH = Float(max(view.bounds.height, 1.0))
            let elapsed = max(CACurrentMediaTime() - startTimeSeconds, 0)
            let plans: [WorldHudRenderLinksetPlan] = allowHuds
                ? engine.visibleHudRenderPlans(
                    viewportSize: SIMD2<Float>(vpW, vpH),
                    elapsedSeconds: elapsed
                )
                : []

            guard !plans.isEmpty || hasEligibleLabels else {
                view.isPaused = true
                view.isHidden = true
                return
            }

            let contentScale = Self.resolveContentScale(for: view)
            let baseFontPointSize = Self.resolveDynamicBaseFontSize()
            let projectedLabels: [ProjectedBillboardLabel] = hasEligibleLabels
                ? WorldBillboardLabelProjector.collectAndProject(
                    prims: engine.scenePrims,
                    pose: engine.cameraPose,
                    viewportSize: SIMD2<Float>(vpW, vpH),
                    settings: engine.nameTagSettings,
                    contentScale: Float(contentScale),
                    baseFontPointSize: Float(baseFontPointSize)
                )
                : []

            if !plans.isEmpty {
                pumpSharedHudTextures(engine: engine)
            }

            var billboardInstances: [MetalBillboardInstance] = []
            if !projectedLabels.isEmpty {
                if billboardAtlas == nil {
                    billboardAtlas = WorldBillboardTextureAtlas(device: device)
                }
                if let atlas = billboardAtlas {
                    for attempt in 0 ..< 2 {
                        billboardInstances.removeAll(keepingCapacity: true)
                        billboardInstances.reserveCapacity(projectedLabels.count)
                        var restartedForReset = false
                        for label in projectedLabels {
                            guard let lookup = atlas.region(
                                for: label.descriptor,
                                contentScale: contentScale,
                                baseFontPointSize: baseFontPointSize
                            ) else {
                                continue
                            }
                            if lookup.didReset && !billboardInstances.isEmpty && attempt == 0 {
                                restartedForReset = true
                                break
                            }
                            let region = lookup.region
                            let halfNdcW = region.pointWidth / vpW
                            let halfNdcH = region.pointHeight / vpH
                            billboardInstances.append(MetalBillboardInstance(
                                ndcCenter: label.ndcCenter,
                                ndcHalfSize: SIMD2<Float>(halfNdcW, halfNdcH),
                                uvRect: region.uvRect,
                                tintAlpha: SIMD4<Float>(1, 1, 1, label.descriptor.alpha)
                            ))
                        }
                        if !restartedForReset {
                            break
                        }
                    }
                }
            }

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

            // 1. Draw in-world 3D name tags & floating hover text in a single GPU-instanced pass
            //    sorted back-to-front so worn HUD prims composite cleanly above them.
            if !billboardInstances.isEmpty, let atlas = billboardAtlas {
                encoder.setRenderPipelineState(billboardPipeline)
                encoder.setDepthStencilState(billboardDepthState)
                encoder.setCullMode(.none)
                encoder.setFragmentTexture(atlas.atlasTexture, index: 0)
                encoder.setFragmentSamplerState(clampLinearSampler, index: 0)
                billboardInstances.withUnsafeBytes { rawBuf in
                    guard let base = rawBuf.baseAddress else { return }
                    if rawBuf.count <= 4096 {
                        encoder.setVertexBytes(base, length: rawBuf.count, index: 0)
                        encoder.drawPrimitives(
                            type: .triangleStrip,
                            vertexStart: 0,
                            vertexCount: 4,
                            instanceCount: billboardInstances.count
                        )
                    } else if let instanceBuffer = device.makeBuffer(
                        bytes: base,
                        length: rawBuf.count,
                        options: .storageModeShared
                    ) {
                        encoder.setVertexBuffer(instanceBuffer, offset: 0, index: 0)
                        encoder.drawPrimitives(
                            type: .triangleStrip,
                            vertexStart: 0,
                            vertexCount: 4,
                            instanceCount: billboardInstances.count
                        )
                    }
                }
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

        private static func resolveContentScale(for view: MTKView) -> CGFloat {
            #if canImport(UIKit)
                return max(view.contentScaleFactor, 1.0)
            #elseif canImport(AppKit)
                return max(view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0, 1.0)
            #else
                return 2.0
            #endif
        }

        private static func resolveDynamicBaseFontSize() -> CGFloat {
            #if canImport(UIKit)
                let scaled = UIFontMetrics(forTextStyle: .footnote).scaledValue(for: 13.0)
                return min(max(scaled, 11.0), 22.0)
            #elseif canImport(AppKit)
                return 13.0
            #else
                return 13.0
            #endif
        }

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
