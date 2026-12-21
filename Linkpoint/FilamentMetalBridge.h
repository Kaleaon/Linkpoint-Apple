// Linkpoint for iOS — Objective-C++ bridge to Filament v1.81.0 (Metal backend).
//
// Pure Objective-C public interface (zero C++ headers leaked to Swift),
// imported into the `Linkpoint` app target via `Linkpoint-Bridging-Header.h`.
// Excluded from SwiftPM `LinkpointCore` so `swift test` stays pure Swift.
//
// Exposes `LPFilamentMetalBridge`: fine-grained 1:1 Filament C++ bridge for
// `FilamentWorldRenderEngine`.

#include <TargetConditionals.h>

#if ((defined(TARGET_OS_IOS) && TARGET_OS_IOS) || (defined(TARGET_OS_OSX) && TARGET_OS_OSX)) && (!defined(TARGET_OS_VISION) || !TARGET_OS_VISION)
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <QuartzCore/CAMetalLayer.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

// MARK: - Opaque Filament Handle Wrappers (AnyObject identity semantics in Swift)

@interface LPFilamentSwapChain : NSObject
@property (nonatomic, readonly, getter=isHeadless) BOOL headless;
@end

@interface LPFilamentScene : NSObject
@end

@interface LPFilamentView : NSObject
@end

@interface LPFilamentCamera : NSObject
@end

@interface LPFilamentMaterial : NSObject
@property (nonatomic, readonly, copy) NSString *name;
- (BOOL)hasParameter:(NSString *)parameterName;
@end

@interface LPFilamentMaterialInstance : NSObject
@end

@interface LPFilamentTexture : NSObject
@property (nonatomic, readonly) uint32_t width;
@property (nonatomic, readonly) uint32_t height;
@property (nonatomic, readonly) uint8_t levels;
@property (nonatomic, readonly, getter=isCubemap) BOOL cubemap;
@end

@interface LPFilamentRenderTarget : NSObject
@property (nonatomic, readonly) LPFilamentTexture *colorTexture;
@property (nonatomic, readonly) LPFilamentTexture *depthTexture;
@property (nonatomic, readonly) uint32_t width;
@property (nonatomic, readonly) uint32_t height;
@end

@interface LPFilamentIndirectLight : NSObject
@end

@interface LPFilamentSkybox : NSObject
@end

@interface LPFilamentVertexBuffer : NSObject
@property (nonatomic, readonly) uint32_t vertexCount;
@end

@interface LPFilamentIndexBuffer : NSObject
@property (nonatomic, readonly) uint32_t indexCount;
@end

@interface LPFilamentInstanceBuffer : NSObject
@property (nonatomic, readonly) uint32_t instanceCount;
@end

@interface LPFilamentEntity : NSObject
@property (nonatomic, readonly) int32_t rawId;
@end

// MARK: - Bridge Enums

typedef NS_ENUM(NSInteger, LPFilamentLightType) {
    LPFilamentLightTypeSun = 0,
    LPFilamentLightTypeDirectional = 1,
    LPFilamentLightTypePoint = 2,
    LPFilamentLightTypeFocusedSpot = 3,
    LPFilamentLightTypeSpot = 4,
};

typedef NS_ENUM(NSInteger, LPFilamentSamplerMode) {
    LPFilamentSamplerModeRepeatLinear = 0,
    LPFilamentSamplerModeClampLinear = 1,
    LPFilamentSamplerModeClampNearest = 2,
};

typedef NS_ENUM(NSInteger, LPFilamentSsaoQuality) {
    LPFilamentSsaoQualityOff = 0,
    LPFilamentSsaoQualityLow = 1,
    LPFilamentSsaoQualityMedium = 2,
    LPFilamentSsaoQualityHigh = 3,
};

typedef NS_ENUM(NSInteger, LPFilamentAntiAliasingMode) {
    LPFilamentAntiAliasingModeNone = 0,
    LPFilamentAntiAliasingModeFXAA = 1,
    LPFilamentAntiAliasingModeTAA = 2,
    LPFilamentAntiAliasingModeMSAA4x = 3,
};

typedef NS_ENUM(NSInteger, LPFilamentViewBlendMode) {
    LPFilamentViewBlendModeOpaque = 0,
    LPFilamentViewBlendModeTranslucent = 1,
};

typedef NS_ENUM(NSInteger, LPFilamentToneMapper) {
    LPFilamentToneMapperLinear = 0,
    LPFilamentToneMapperNeutral = 1,
    LPFilamentToneMapperACES = 2,
    LPFilamentToneMapperFilmic = 3,
};

typedef NS_ENUM(NSInteger, LPFilamentColorGradingQuality) {
    LPFilamentColorGradingQualityMedium = 0,
    LPFilamentColorGradingQualityHigh = 1,
    LPFilamentColorGradingQualityUltra = 2,
};

// MARK: - Filament Metal Engine Bridge

@interface LPFilamentMetalBridge : NSObject

@property (nonatomic, readonly, getter=isDestroyed) BOOL destroyed;
@property (nonatomic, readonly) NSUInteger estimatedGpuBytes;

/// Creates a Filament v1.81.0 Engine with Backend::METAL and its Renderer.
/// Returns nil and populates `error` if Metal initialization fails.
- (nullable instancetype)initWithError:(NSError * _Nullable * _Nullable)error NS_DESIGNATED_INITIALIZER;
/// Plain `init` is implemented as `initWithError:nil` (returns nil on
/// Metal failure). It must stay declared/available: with `init`
/// NS_UNAVAILABLE, Swift imports no usable initializer at all and
/// `try LPFilamentMetalBridge()` fails with "'init()' is unavailable"
/// (Appetize step 12, 5c289c87) instead of the throwing designated init.
- (nullable instancetype)init;

// MARK: Lifecycle & SwapChain (bounded 1.2 s teardown per SwapChainLifecyclePolicy)

- (BOOL)flushAndWaitWithTimeoutNs:(uint64_t)timeoutNs;
- (nullable LPFilamentSwapChain *)createSwapChainWithMetalLayer:(CAMetalLayer *)metalLayer;
- (nullable LPFilamentSwapChain *)createHeadlessSwapChainWithWidth:(uint32_t)width height:(uint32_t)height;
- (void)destroySwapChain:(LPFilamentSwapChain *)swapChain;
- (void)destroyEngine;

// MARK: Renderer Frame Loop

- (void)setClearColorR:(float)r g:(float)g b:(float)b a:(float)a clear:(BOOL)clear discard:(BOOL)discard;
- (BOOL)beginFrameWithSwapChain:(LPFilamentSwapChain *)swapChain;
- (void)renderView:(LPFilamentView *)view;
- (void)renderStandaloneView:(LPFilamentView *)view;
- (void)endFrame;
- (BOOL)readPixelsFromRenderTarget:(LPFilamentRenderTarget *)renderTarget
                             width:(uint32_t)width
                            height:(uint32_t)height
                        completion:(void (^)(NSData * _Nullable rgbaBytes))completion;

// MARK: Scene & Entities (uses Filament 1.81 Scene::remove)

- (nullable LPFilamentScene *)createScene;
- (void)destroyScene:(LPFilamentScene *)scene;
- (LPFilamentEntity *)createEntity;
- (void)destroyEntity:(LPFilamentEntity *)entity;
- (void)addEntity:(LPFilamentEntity *)entity toScene:(LPFilamentScene *)scene;
- (void)removeEntity:(LPFilamentEntity *)entity fromScene:(LPFilamentScene *)scene;
- (void)setSkybox:(nullable LPFilamentSkybox *)skybox onScene:(LPFilamentScene *)scene;
- (void)setIndirectLight:(nullable LPFilamentIndirectLight *)indirectLight onScene:(LPFilamentScene *)scene;

// MARK: View & Post-Processing

- (nullable LPFilamentView *)createView;
- (void)destroyView:(LPFilamentView *)view;
- (void)setScene:(nullable LPFilamentScene *)scene onView:(LPFilamentView *)view;
- (void)setCamera:(nullable LPFilamentCamera *)camera onView:(LPFilamentView *)view;
- (void)setViewportX:(int32_t)x y:(int32_t)y width:(uint32_t)width height:(uint32_t)height onView:(LPFilamentView *)view;
- (void)setRenderTarget:(nullable LPFilamentRenderTarget *)renderTarget onView:(LPFilamentView *)view;
- (void)setVisibleLayersSelect:(uint8_t)select values:(uint8_t)values onView:(LPFilamentView *)view;
- (void)setBlendMode:(LPFilamentViewBlendMode)blendMode onView:(LPFilamentView *)view;
- (void)setPostProcessingEnabled:(BOOL)enabled onView:(LPFilamentView *)view;
- (void)setShadowingEnabled:(BOOL)enabled onView:(LPFilamentView *)view;
- (void)configureLinearColorGradingOnView:(LPFilamentView *)view;
- (void)clearColorGradingOnView:(LPFilamentView *)view;
- (void)destroyColorGradingOnView:(LPFilamentView *)view;
- (void)configureColorGradingWithToneMapper:(LPFilamentToneMapper)toneMapper
                                 exposureEv:(float)exposureEv
                                   contrast:(float)contrast
                                 saturation:(float)saturation
                                temperature:(float)temperature
                                       tint:(float)tint
                             shadowsBalance:(float)shadowsBalance
                            midtonesBalance:(float)midtonesBalance
                          highlightsBalance:(float)highlightsBalance
                                 lutQuality:(LPFilamentColorGradingQuality)lutQuality
                               gamutMapping:(BOOL)gamutMapping
                                     onView:(LPFilamentView *)view;
- (void)setBloomEnabled:(BOOL)enabled strength:(float)strength levels:(uint8_t)levels highlight:(float)highlight onView:(LPFilamentView *)view;
- (void)setDepthOfFieldEnabled:(BOOL)enabled cocScale:(float)cocScale focusDistance:(float)focusDistance onView:(LPFilamentView *)view camera:(LPFilamentCamera *)camera;
- (void)setFogEnabled:(BOOL)enabled distance:(float)distance density:(float)density color:(simd_float3)color iblColor:(BOOL)iblColor onView:(LPFilamentView *)view;
- (void)setFogEnabled:(BOOL)enabled
             distance:(float)distance
       cutOffDistance:(float)cutOffDistance
       maximumOpacity:(float)maximumOpacity
              density:(float)density
               height:(float)height
        heightFalloff:(float)heightFalloff
    inScatteringStart:(float)inScatteringStart
     inScatteringSize:(float)inScatteringSize
      fogColorFromIbl:(BOOL)fogColorFromIbl
                color:(simd_float3)color
               onView:(LPFilamentView *)view;
- (void)setDynamicResolutionEnabled:(BOOL)enabled minScale:(float)minScale maxScale:(float)maxScale onView:(LPFilamentView *)view;
/// Configure SSAO quality (0=off, 1=low, 2=medium, 3=high), anti-aliasing mode
/// (0=none, 1=fxaa, 2=taa, 3=msaa_4x), and screen-space reflections on `view`.
- (void)configureViewEffectsSsaoQuality:(uint8_t)ssaoQuality
                       antiAliasingMode:(uint8_t)antiAliasingMode
                             ssrEnabled:(BOOL)ssrEnabled
                                 onView:(LPFilamentView *)view;
- (void)setAmbientOcclusionQuality:(LPFilamentSsaoQuality)quality onView:(LPFilamentView *)view;
- (void)setScreenSpaceReflectionsEnabled:(BOOL)enabled onView:(LPFilamentView *)view;
- (void)setAntiAliasingMode:(LPFilamentAntiAliasingMode)mode onView:(LPFilamentView *)view;

// MARK: Camera

- (nullable LPFilamentCamera *)createCameraForEntity:(LPFilamentEntity *)entity;
- (void)destroyCameraForEntity:(LPFilamentEntity *)entity;
- (void)setProjectionFovDegrees:(double)fovDegrees aspect:(double)aspect near:(double)nearPlane far:(double)farPlane onCamera:(LPFilamentCamera *)camera;
- (void)setOrthographicProjectionLeft:(double)left
                                right:(double)right
                               bottom:(double)bottom
                                  top:(double)top
                                 near:(double)nearPlane
                                  far:(double)farPlane
                             onCamera:(LPFilamentCamera *)camera;
- (void)lookAtEye:(simd_double3)eye center:(simd_double3)center up:(simd_double3)up onCamera:(LPFilamentCamera *)camera;
- (void)setExposure:(float)exposure onCamera:(LPFilamentCamera *)camera;
- (void)setFocusDistance:(float)focusDistance onCamera:(LPFilamentCamera *)camera;

// MARK: Materials & MaterialInstances (pre-compiled v81 .filamat bundles only)

- (nullable LPFilamentMaterial *)createMaterialWithPackageData:(NSData *)packageData error:(NSError * _Nullable * _Nullable)error;
- (void)compileMaterial:(LPFilamentMaterial *)material variantMask:(uint32_t)variantMask highPriority:(BOOL)highPriority;
- (void)destroyMaterial:(LPFilamentMaterial *)material;
- (nullable LPFilamentMaterialInstance *)createMaterialInstanceFromMaterial:(LPFilamentMaterial *)material name:(nullable NSString *)name;
- (void)destroyMaterialInstance:(LPFilamentMaterialInstance *)instance;

- (void)setFloat:(float)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setFloat2:(simd_float2)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setFloat3:(simd_float3)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setFloat4:(simd_float4)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setMat4:(simd_float4x4)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setTexture:(LPFilamentTexture *)texture samplerMode:(LPFilamentSamplerMode)samplerMode forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setMaskThreshold:(float)threshold onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setDoubleSided:(BOOL)doubleSided onMaterialInstance:(LPFilamentMaterialInstance *)instance;

// MARK: Textures & RenderTargets (per-face cubemap uploads per Filament 1.81)

- (BOOL)isR11G11B10FCubemapSupported;
- (BOOL)isTextureFormatSupported:(NSString *)internalFormatName;
- (nullable LPFilamentTexture *)create2DRGBA8TextureWithWidth:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps;
- (nullable LPFilamentTexture *)create2DRGBA8TextureWithWidth:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps onUploadComplete:(void (^ _Nullable)(void))onUploadComplete;
- (nullable LPFilamentTexture *)create2DCompressedTextureWithWidth:(uint32_t)width height:(uint32_t)height internalFormatName:(NSString *)internalFormatName mipLevels:(NSArray<NSData *> *)mipLevels onUploadComplete:(void (^ _Nullable)(void))onUploadComplete;
- (void)update2DRGBA8Texture:(LPFilamentTexture *)texture width:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps;
- (nullable LPFilamentTexture *)create2DArrayRGBA8TextureWithWidth:(uint32_t)width height:(uint32_t)height layers:(uint32_t)layers generateMipmaps:(BOOL)generateMipmaps;
- (void)upload2DArrayLayer:(uint32_t)layer width:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps toTexture:(LPFilamentTexture *)texture;
- (nullable LPFilamentTexture *)createCubemapR11G11B10FWithSize:(uint32_t)size levels:(uint8_t)levels;
- (void)uploadCubemapFace:(uint32_t)face level:(uint32_t)level width:(uint32_t)width height:(uint32_t)height packedWords:(NSData *)packedWords toTexture:(LPFilamentTexture *)texture;
- (nullable LPFilamentTexture *)createSolidWhiteCubemap;
- (void)destroyTexture:(LPFilamentTexture *)texture;

- (nullable LPFilamentRenderTarget *)createOffscreenRenderTargetWithWidth:(uint32_t)width height:(uint32_t)height;
/// Creates a zero-copy offscreen render target backed by an external IOSurface/CVMetalTextureCache
/// `MTLTexture` (no CPU `readPixels` copy required for VideoToolbox encoding).
- (nullable LPFilamentRenderTarget *)createRenderTargetWithExternalMetalTexture:(id<MTLTexture>)metalTexture
                                                                          width:(uint32_t)width
                                                                         height:(uint32_t)height;
- (void)destroyRenderTarget:(LPFilamentRenderTarget *)renderTarget;

// MARK: Skybox & IndirectLight (IBL)

- (nullable LPFilamentSkybox *)createCubemapSkyboxWithTexture:(LPFilamentTexture *)cubemapTexture showSun:(BOOL)showSun;
- (nullable LPFilamentSkybox *)createFlatColorSkyboxR:(float)r g:(float)g b:(float)b a:(float)a;
- (void)destroySkybox:(LPFilamentSkybox *)skybox;

- (nullable LPFilamentIndirectLight *)createIndirectLightWithReflections:(nullable LPFilamentTexture *)reflectionsCubemap irradianceBands:(const float *)shFloat3x9 intensity:(float)intensity;
- (void)destroyIndirectLight:(LPFilamentIndirectLight *)indirectLight;

// MARK: LightManager (Sun 4-split CSM + Point & Spot Lights)

- (void)buildSunLightOnEntity:(LPFilamentEntity *)entity
                    direction:(simd_float3)direction
                        color:(simd_float3)color
                    intensity:(float)intensity
                  castShadows:(BOOL)castShadows
                shadowMapSize:(uint32_t)shadowMapSize
               shadowCascades:(uint8_t)shadowCascades
                 split0:(float)split0
                 split1:(float)split1
                 split2:(float)split2;

- (void)buildPunctualLightOnEntity:(LPFilamentEntity *)entity
                              type:(LPFilamentLightType)type
                          position:(simd_float3)position
                         direction:(simd_float3)direction
                             color:(simd_float3)color
                         intensity:(float)intensity
                           falloff:(float)falloff
                         innerCone:(float)innerCone
                         outerCone:(float)outerCone
                       castShadows:(BOOL)castShadows;

- (void)updateLightIntensity:(float)intensity direction:(simd_float3)direction color:(simd_float3)color onEntity:(LPFilamentEntity *)entity;
- (void)destroyLightComponentOnEntity:(LPFilamentEntity *)entity;

// MARK: Geometry, RenderableManager & Skinning

/// Interleaved rigid vertex format: float3 position, float4 tangent(quat), float2 uv0 (36 bytes/vertex).
- (nullable LPFilamentVertexBuffer *)createRigidVertexBufferWithData:(NSData *)vertexData vertexCount:(uint32_t)vertexCount;

/// Updates an existing rigid vertex buffer in place without destroying/recreating the GPU handle.
- (void)updateRigidVertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer withData:(NSData *)vertexData;

/// Interleaved skinned vertex format: float3 position, float4 tangent(quat), float2 uv0, uchar4 joints, float4 weights (56 bytes/vertex).
- (nullable LPFilamentVertexBuffer *)createSkinnedVertexBufferWithData:(NSData *)vertexData vertexCount:(uint32_t)vertexCount;

/// Dynamic interleaved particle vertex format: float3 position (12), unnormalized half4 linear HDR color (8), float2 uv0 (8) (28 bytes/vertex).
- (nullable LPFilamentVertexBuffer *)createParticleVertexBufferWithVertexCount:(uint32_t)vertexCount;

/// Updates an existing dynamic particle vertex buffer in place without recreating the GPU handle.
- (void)updateParticleVertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer withData:(NSData *)vertexData;

- (void)destroyVertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer;

- (nullable LPFilamentIndexBuffer *)createIndexBufferWithUInt16Data:(NSData *)indexData indexCount:(uint32_t)indexCount;
- (void)destroyIndexBuffer:(LPFilamentIndexBuffer *)indexBuffer;

- (nullable LPFilamentInstanceBuffer *)createInstanceBufferWithCapacity:(uint32_t)instanceCount
                                                        localTransforms:(const simd_float4x4 *)localTransforms;
- (void)updateInstanceBuffer:(LPFilamentInstanceBuffer *)instanceBuffer
             localTransforms:(const simd_float4x4 *)localTransforms
                       count:(uint32_t)instanceCount;
- (void)destroyInstanceBuffer:(LPFilamentInstanceBuffer *)instanceBuffer;

- (void)buildRenderableOnEntity:(LPFilamentEntity *)entity
                   vertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer
                    indexBuffer:(LPFilamentIndexBuffer *)indexBuffer
               materialInstance:(LPFilamentMaterialInstance *)materialInstance
                      boundsMin:(simd_float3)boundsMin
                      boundsMax:(simd_float3)boundsMax
                layerMaskSelect:(uint8_t)layerMaskSelect
                layerMaskValues:(uint8_t)layerMaskValues
                        culling:(BOOL)culling
                    castShadows:(BOOL)castShadows
                 receiveShadows:(BOOL)receiveShadows
                      boneCount:(NSUInteger)boneCount;

- (void)buildInstancedRenderableOnEntity:(LPFilamentEntity *)entity
                            vertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer
                             indexBuffer:(LPFilamentIndexBuffer *)indexBuffer
                        materialInstance:(LPFilamentMaterialInstance *)materialInstance
                          instanceBuffer:(LPFilamentInstanceBuffer *)instanceBuffer
                           instanceCount:(uint32_t)instanceCount
                               boundsMin:(simd_float3)boundsMin
                               boundsMax:(simd_float3)boundsMax
                         layerMaskSelect:(uint8_t)layerMaskSelect
                         layerMaskValues:(uint8_t)layerMaskValues
                                 culling:(BOOL)culling
                             castShadows:(BOOL)castShadows
                          receiveShadows:(BOOL)receiveShadows;

- (void)setReceiveShadows:(BOOL)receiveShadows onEntity:(LPFilamentEntity *)entity;

- (void)setMaterialInstance:(LPFilamentMaterialInstance *)materialInstance atPrimitiveIndex:(NSUInteger)primitiveIndex onEntity:(LPFilamentEntity *)entity;
- (void)setGeometryIndexCount:(uint32_t)indexCount
                     onEntity:(LPFilamentEntity *)entity
                 vertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer
                  indexBuffer:(LPFilamentIndexBuffer *)indexBuffer;
- (void)setBonesWithColumnMajorMatrices:(const float *)matrices16 count:(NSUInteger)boneCount onEntity:(LPFilamentEntity *)entity;
- (void)setTransformMatrix:(simd_float4x4)matrix onEntity:(LPFilamentEntity *)entity;
- (void)setAxisAlignedBoundingBoxMin:(simd_float3)boundsMin max:(simd_float3)boundsMax onEntity:(LPFilamentEntity *)entity;
- (void)destroyRenderableComponentOnEntity:(LPFilamentEntity *)entity;

@end

NS_ASSUME_NONNULL_END
#endif
