// Linkpoint for iOS — Objective-C++ bridges to Filament v1.81.0 (Metal backend).
//
// Pure Objective-C public interface (zero C++ headers leaked to Swift),
// imported into the `Linkpoint` app target via `Linkpoint-Bridging-Header.h`.
// Excluded from SwiftPM `LinkpointCore` so `swift test` stays pure Swift.
//
// Exposes:
// 1. `LPFilamentMetalHostBridge`: high-level Metal host bridge owning Engine,
//    Renderer, Scene, View, Camera, Lights, Materials, and Textures for
//    `FilamentMetalHostView`.
// 2. `LPFilamentMetalBridge`: fine-grained 1:1 Filament C++ bridge for
//    `FilamentWorldRenderEngine`.

#include <TargetConditionals.h>

#if defined(TARGET_OS_IOS) && TARGET_OS_IOS && (!defined(TARGET_OS_VISION) || !TARGET_OS_VISION)
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

// MARK: - High-Level Filament Metal Host Bridge (FilamentMetalHostView)

/// Error domain emitted by LPFilamentMetalHostBridge.
extern NSErrorDomain const LPFilamentMetalBridgeErrorDomain;

typedef NS_ERROR_ENUM(LPFilamentMetalBridgeErrorDomain, LPFilamentMetalBridgeErrorCode) {
    LPFilamentMetalBridgeErrorEngineCreationFailed = 1,
    LPFilamentMetalBridgeErrorSwapChainCreationFailed = 2,
    LPFilamentMetalBridgeErrorInvalidMaterialVersion = 3,
    LPFilamentMetalBridgeErrorMaterialBuildFailed = 4,
    LPFilamentMetalBridgeErrorTextureUploadFailed = 5,
    LPFilamentMetalBridgeErrorDestroyed = 6,
};

/// Opaque handle representing a retained filament::SwapChain bound to a
/// CAMetalLayer (or a 1x1 headless warmup swapchain).
@interface LPFilamentSwapChainHandle : NSObject
@property (nonatomic, readonly) BOOL isHeadless;
@end

/// Native Objective-C++ host bridge to Filament 1.81.0 on Metal.
/// All methods MUST be called on the main thread (the Filament engine thread).
@interface LPFilamentMetalHostBridge : NSObject

@property (nonatomic, readonly) BOOL isReducedQuality;
@property (nonatomic, readonly) BOOL isDestroyed;
@property (nonatomic, readonly) NSInteger loadedMaterialCount;
@property (nonatomic, readonly) NSInteger residentTextureCount;
@property (nonatomic, readonly) NSInteger activeLightCount;

/// Creates a Filament 1.81.0 Engine with Backend::METAL and initializes
/// Renderer, Scene, View, Camera, and default sky/sun lighting.
/// Pass reducedQuality=YES for the Reduced Metal fallback tier (lower
/// resolution scale, shadows and bloom disabled).
- (nullable instancetype)initWithReducedQuality:(BOOL)reducedQuality
                                          error:(NSError * _Nullable * _Nullable)error NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Creates a SwapChain bound to `metalLayer` and retains `metalLayer` until
/// the handle is destroyed via `destroySwapChain:`.
- (nullable LPFilamentSwapChainHandle *)createWindowSwapChainForLayer:(CAMetalLayer *)metalLayer
                                                                error:(NSError * _Nullable * _Nullable)error;

/// Creates a 1x1 headless SwapChain for foreground warmup.
- (nullable LPFilamentSwapChainHandle *)createHeadlessSwapChain;

/// Bounded engine flush-and-wait probe (nanoseconds). Returns YES when the
/// backend drained within `timeoutNs`, NO on timeout or if destroyed.
- (BOOL)flushAndWaitWithTimeoutNs:(int64_t)timeoutNs;

/// Destroys a SwapChain handle and releases its retained CAMetalLayer
/// reference AFTER filament::Engine::destroy(swapChain) completes.
- (void)destroySwapChain:(LPFilamentSwapChainHandle *)handle;

/// Updates the View viewport and camera projection for a drawable size in pixels.
- (void)resizeViewportWidth:(uint32_t)width
                     height:(uint32_t)height
                 fovDegrees:(double)fovDegrees
                  nearPlane:(double)nearPlane
                   farPlane:(double)farPlane;

/// Updates the main camera pose in world space (Z-up converted to Filament Y-up).
- (void)setCameraEyeX:(double)eyeX eyeY:(double)eyeY eyeZ:(double)eyeZ
              centerX:(double)centerX centerY:(double)centerY centerZ:(double)centerZ
                  upX:(double)upX upY:(double)upY upZ:(double)upZ;

/// Loads a compiled v81 Metal .filamat material package by name.
/// Rejects any package whose version does not equal 81.
- (BOOL)loadMaterialNamed:(NSString *)name
                     data:(NSData *)filamatData
          materialVersion:(NSInteger)materialVersion
                    error:(NSError * _Nullable * _Nullable)error;

/// Uploads a 2D RGBA8 texture at level 0 and generates hardware mipmaps
/// (`Texture::setImage` level-0 + `Texture::generateMipmaps`, never JNI-style
/// per-level math).
- (BOOL)uploadTexture2DForKey:(NSString *)textureKey
                        width:(uint32_t)width
                       height:(uint32_t)height
                     hasAlpha:(BOOL)hasAlpha
                     rgbaData:(NSData *)rgbaData
                        error:(NSError * _Nullable * _Nullable)error;

/// Uploads a single cubemap face using Filament 1.81's 9-arg per-face
/// `Texture::setImage(engine, 0, 0, 0, face, w, h, 1, ...)` overload.
- (BOOL)uploadCubemapFaceForKey:(NSString *)textureKey
                           face:(uint32_t)face
                           size:(uint32_t)size
                       rgbaData:(NSData *)rgbaData
                          error:(NSError * _Nullable * _Nullable)error;

/// Destroys a previously uploaded texture by key.
- (void)destroyTextureForKey:(NSString *)textureKey;

/// Creates or updates a punctual point or spot light entity in the Filament Scene.
- (void)upsertPunctualLightWithLocalId:(int64_t)localId
                                isSpot:(BOOL)isSpot
                           castsShadow:(BOOL)castsShadow
                             positionX:(float)posX positionY:(float)posY positionZ:(float)posZ
                            directionX:(float)dirX directionY:(float)dirY directionZ:(float)dirZ
                                colorR:(float)colorR colorG:(float)colorG colorB:(float)colorB
                      intensityCandela:(float)intensityCandela
                               falloff:(float)falloff
                        spotInnerAngle:(float)spotInnerAngle
                        spotOuterAngle:(float)spotOuterAngle;

/// Updates only the intensity (candela) of an existing punctual light entity.
- (void)updatePunctualLightIntensityWithLocalId:(int64_t)localId
                               intensityCandela:(float)intensityCandela;

/// Removes and destroys a punctual light entity via `Scene::remove` + `EntityManager::destroy`.
- (void)destroyPunctualLightWithLocalId:(int64_t)localId;

/// Updates the directional sun light direction, linear color, intensity, and shadow casting.
- (void)updateSunLightDirectionX:(float)dirX directionY:(float)dirY directionZ:(float)dirZ
                          colorR:(float)colorR colorG:(float)colorG colorB:(float)colorB
                       intensity:(float)intensity
                     castsShadow:(BOOL)castsShadow;

/// Configures bloom/glow and shadowing options on the View.
- (void)setPostProcessingEnabled:(BOOL)postProcessing
                    bloomEnabled:(BOOL)bloomEnabled
                   bloomStrength:(float)bloomStrength
                shadowingEnabled:(BOOL)shadowingEnabled;

/// Begins a frame on `swapChain`, renders the main View, and ends the frame.
/// Returns YES if a frame was rendered, NO if Filament skipped the frame
/// (backend busy) or the swapchain/engine is unavailable.
- (BOOL)renderFrameWithSwapChain:(LPFilamentSwapChainHandle *)swapChain
                     vsyncTimeNs:(uint64_t)vsyncTimeNs;

/// Tears down all Filament resources and destroys the Engine in strict reverse
/// creation order. Safe to call multiple times (idempotent).
- (void)destroy;

@end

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
- (void)endFrame;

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
- (void)setPostProcessingEnabled:(BOOL)enabled onView:(LPFilamentView *)view;
- (void)setShadowingEnabled:(BOOL)enabled onView:(LPFilamentView *)view;
- (void)configureLinearColorGradingOnView:(LPFilamentView *)view;
- (void)setBloomEnabled:(BOOL)enabled strength:(float)strength levels:(uint8_t)levels highlight:(float)highlight onView:(LPFilamentView *)view;
- (void)setFogEnabled:(BOOL)enabled distance:(float)distance density:(float)density color:(simd_float3)color iblColor:(BOOL)iblColor onView:(LPFilamentView *)view;
- (void)setDynamicResolutionEnabled:(BOOL)enabled minScale:(float)minScale maxScale:(float)maxScale onView:(LPFilamentView *)view;

// MARK: Camera

- (nullable LPFilamentCamera *)createCameraForEntity:(LPFilamentEntity *)entity;
- (void)destroyCameraForEntity:(LPFilamentEntity *)entity;
- (void)setProjectionFovDegrees:(double)fovDegrees aspect:(double)aspect near:(double)nearPlane far:(double)farPlane onCamera:(LPFilamentCamera *)camera;
- (void)lookAtEye:(simd_double3)eye center:(simd_double3)center up:(simd_double3)up onCamera:(LPFilamentCamera *)camera;
- (void)setExposure:(float)exposure onCamera:(LPFilamentCamera *)camera;

// MARK: Materials & MaterialInstances (pre-compiled v81 .filamat bundles only)

- (nullable LPFilamentMaterial *)createMaterialWithPackageData:(NSData *)packageData error:(NSError * _Nullable * _Nullable)error;
- (void)destroyMaterial:(LPFilamentMaterial *)material;
- (nullable LPFilamentMaterialInstance *)createMaterialInstanceFromMaterial:(LPFilamentMaterial *)material name:(nullable NSString *)name;
- (void)destroyMaterialInstance:(LPFilamentMaterialInstance *)instance;

- (void)setFloat:(float)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setFloat2:(simd_float2)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setFloat3:(simd_float3)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setFloat4:(simd_float4)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;
- (void)setTexture:(LPFilamentTexture *)texture samplerMode:(LPFilamentSamplerMode)samplerMode forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance;

// MARK: Textures & RenderTargets (per-face cubemap uploads per Filament 1.81)

- (BOOL)isR11G11B10FCubemapSupported;
- (nullable LPFilamentTexture *)create2DRGBA8TextureWithWidth:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps;
- (nullable LPFilamentTexture *)createCubemapR11G11B10FWithSize:(uint32_t)size levels:(uint8_t)levels;
- (void)uploadCubemapFace:(uint32_t)face level:(uint32_t)level width:(uint32_t)width height:(uint32_t)height packedWords:(NSData *)packedWords toTexture:(LPFilamentTexture *)texture;
- (nullable LPFilamentTexture *)createSolidWhiteCubemap;
- (void)destroyTexture:(LPFilamentTexture *)texture;

- (nullable LPFilamentRenderTarget *)createOffscreenRenderTargetWithWidth:(uint32_t)width height:(uint32_t)height;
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

/// Interleaved skinned vertex format: float3 position, float4 tangent(quat), float2 uv0, uchar4 joints, float4 weights (56 bytes/vertex).
- (nullable LPFilamentVertexBuffer *)createSkinnedVertexBufferWithData:(NSData *)vertexData vertexCount:(uint32_t)vertexCount;

- (void)destroyVertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer;

- (nullable LPFilamentIndexBuffer *)createIndexBufferWithUInt16Data:(NSData *)indexData indexCount:(uint32_t)indexCount;
- (void)destroyIndexBuffer:(LPFilamentIndexBuffer *)indexBuffer;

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

- (void)setMaterialInstance:(LPFilamentMaterialInstance *)materialInstance atPrimitiveIndex:(NSUInteger)primitiveIndex onEntity:(LPFilamentEntity *)entity;
- (void)setBonesWithColumnMajorMatrices:(const float *)matrices16 count:(NSUInteger)boneCount onEntity:(LPFilamentEntity *)entity;
- (void)setTransformMatrix:(simd_float4x4)matrix onEntity:(LPFilamentEntity *)entity;
- (void)destroyRenderableComponentOnEntity:(LPFilamentEntity *)entity;

@end

NS_ASSUME_NONNULL_END
#endif
