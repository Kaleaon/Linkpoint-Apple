// Linkpoint for iOS — Objective-C++ bridge for Filament 1.81.0 on Metal.
//
// Pure Objective-C public interface (zero C++ headers leaked to Swift),
// imported into the `Linkpoint` app target via `Linkpoint-Bridging-Header.h`.
// Excluded from SwiftPM `LinkpointCore` so `swift test` stays pure Swift.

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <QuartzCore/CAMetalLayer.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

/// Opaque wrapper around a native `filament::SwapChain*`, retaining the
/// underlying `CAMetalLayer` until the swapchain is destroyed via
/// `SwapChainLifecyclePolicy`.
@interface FilamentSwapChainToken : NSObject
@property (nonatomic, readonly) uint64_t nativeHandle;
@property (nonatomic, readonly, getter=isHeadless) BOOL headless;
@end

/// Objective-C++20 bridge owning one Filament 1.81.0 Metal `Engine` instance
/// along with its `Renderer`, `Scene`, `View`, `Camera`, sun light, loaded
/// materials, and tracked native `MaterialInstance*` / `Texture*` handles.
@interface FilamentMetalBridge : NSObject

/// Returns YES if the underlying `filament::Engine` is alive and not destroyed.
@property (nonatomic, readonly) BOOL isAlive;

/// Number of renderable entities currently added to the Filament `Scene`.
@property (nonatomic, readonly) NSInteger drawnObjectCount;

/// Estimated GPU memory (textures + geometry buffers) in megabytes.
@property (nonatomic, readonly) NSInteger estimatedVramMb;

/// Native `uint64_t` handle of the built-in 1x1 white fallback texture.
@property (nonatomic, readonly) uint64_t whiteTextureHandle;

/// Create a new Filament 1.81.0 Metal engine. Returns nil and populates
/// `error` if Metal or `filament::Engine::create(Backend::METAL)` fails.
- (nullable instancetype)initWithError:(NSError * _Nullable * _Nullable)error NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

// MARK: - SwapChain lifecycle (O-FIL-3, wired to SwapChainLifecyclePolicy)

/// Create a window `SwapChain` backed by `CAMetalLayer`.
- (nullable FilamentSwapChainToken *)createWindowSwapChainForLayer:(CAMetalLayer *)layer;

/// Create a 1x1 headless `SwapChain` for foreground warmup.
- (nullable FilamentSwapChainToken *)createHeadlessSwapChainWithWidth:(uint32_t)width
                                                               height:(uint32_t)height;

/// Bounded GPU flush (`Engine::flushAndWait(timeoutNs)`). Returns YES if
/// the driver drained within `timeoutNs`, NO if timed out.
- (BOOL)flushAndWaitWithTimeoutNs:(uint64_t)timeoutNs;

/// Destroy a `SwapChain` token via `Engine::destroy(const SwapChain*)`.
- (void)destroySwapChain:(FilamentSwapChainToken *)token;

// MARK: - Viewport & quality configuration

/// Resize the `View` viewport and update the `Camera` projection aspect ratio.
- (void)setViewportWidth:(uint32_t)width
                  height:(uint32_t)height
        resolutionScale:(float)resolutionScale;

/// Configure post-processing, FXAA, and bloom/glow options on the active `View`.
- (void)configureViewPostProcessing:(BOOL)postProcessingEnabled
                        fxaaEnabled:(BOOL)fxaaEnabled
                       bloomEnabled:(BOOL)bloomEnabled
                      bloomStrength:(float)bloomStrength
                    bloomResolution:(uint32_t)bloomResolution
                        bloomLevels:(uint8_t)bloomLevels
                     bloomThreshold:(BOOL)bloomThreshold
                     bloomHighlight:(float)bloomHighlight
                      bloomAdditive:(BOOL)bloomAdditive
                   resolutionScale:(float)resolutionScale;

// MARK: - Camera

/// Set perspective projection and look-at pose on the active `Camera`.
- (void)setCameraProjectionFovYDegrees:(double)fovYDegrees
                                aspect:(double)aspect
                              nearClip:(double)nearClip
                               farClip:(double)farClip;

- (void)setCameraEyeX:(double)eyeX eyeY:(double)eyeY eyeZ:(double)eyeZ
              centerX:(double)centerX centerY:(double)centerY centerZ:(double)centerZ
                  upX:(double)upX upY:(double)upY upZ:(double)upZ;

// MARK: - Materials & Textures (O-FIL-1, O-FIL-5, FilamentRendererSafetyPolicy)

/// Load a pre-validated v81 Metal `.filamat` binary package by logical name.
/// Returns YES on success.
- (BOOL)loadMaterialNamed:(NSString *)name
                  package:(NSData *)packageData
                    error:(NSError * _Nullable * _Nullable)error;

/// Create a `MaterialInstance` from a previously loaded material and return
/// its native pointer as a `uint64_t` handle (0 on failure).
- (uint64_t)createMaterialInstanceForMaterialNamed:(NSString *)name;

/// Destroy a `MaterialInstance` by native `uint64_t` handle if still live.
- (void)destroyMaterialInstanceHandle:(uint64_t)handle;

/// Collect all native `MaterialInstance*` handles (`uint64_t`) currently
/// bound to every primitive slot of every active renderable in the scene.
- (NSArray<NSNumber *> *)collectActiveMaterialInstanceHandles;

/// Rebind a texture parameter on a live `MaterialInstance*` handle to a
/// replacement texture handle (or the 1x1 white texture when `textureHandle == 0`).
- (BOOL)rebindTextureOnMaterialInstance:(uint64_t)instanceHandle
                          parameterName:(NSString *)parameterName
                          textureHandle:(uint64_t)textureHandle
                       useFlagParameter:(nullable NSString *)useFlagParameter
                           useFlagValue:(float)useFlagValue;

/// Upload a level-0 RGBA8 2D texture and generate mipmaps (per-level JNI
/// upload path is never used; O-FIL-1). Returns native `Texture*` handle or 0.
- (uint64_t)createTexture2DRGBA8Width:(uint32_t)width
                               height:(uint32_t)height
                               pixels:(NSData *)rgbaPixels
                      generateMipmaps:(BOOL)generateMipmaps;

/// Upload a single cubemap face (`zoffset = face`, `depth = 1`) onto a
/// cubemap texture (O-FIL-1: no FaceOffsets overload).
- (BOOL)uploadCubemapFace:(uint32_t)faceIndex
            textureHandle:(uint64_t)textureHandle
                    width:(uint32_t)width
                   height:(uint32_t)height
                   pixels:(NSData *)rgbaPixels;

/// Destroy a `Texture` by native `uint64_t` handle.
- (void)destroyTextureHandle:(uint64_t)handle;

// MARK: - Lighting & Shadows (FilamentLights, SunShadow, SpotShadow)

/// Update the directional sun light direction, color, intensity, and 4-split CSM options.
- (void)updateSunLightDirectionX:(float)dx y:(float)dy z:(float)dz
                          colorR:(float)r g:(float)g b:(float)b
                       intensity:(float)intensity
                   shadowsEnabled:(BOOL)shadowsEnabled
                         mapSize:(uint32_t)mapSize
                        cascades:(uint8_t)cascades
                          split0:(float)split0
                          split1:(float)split1
                          split2:(float)split2;

/// Create or recreate a punctual light entity (point or spot) for `localId`.
- (void)upsertLocalLight:(int64_t)localId
                  isSpot:(BOOL)isSpot
               positionX:(float)px y:(float)py z:(float)pz
              directionX:(float)dx y:(float)dy z:(float)dz
                  colorR:(float)r g:(float)g b:(float)b
        intensityCandela:(float)intensityCandela
                 falloff:(float)falloff
          spotInnerAngle:(float)innerAngle
          spotOuterAngle:(float)outerAngle
             castsShadow:(BOOL)castsShadow;

/// Update intensity/color/pose of an already-created punctual light entity.
- (void)updateLocalLight:(int64_t)localId
               positionX:(float)px y:(float)py z:(float)pz
              directionX:(float)dx y:(float)dy z:(float)dz
                  colorR:(float)r g:(float)g b:(float)b
        intensityCandela:(float)intensityCandela
                 falloff:(float)falloff
          spotInnerAngle:(float)innerAngle
          spotOuterAngle:(float)outerAngle;

/// Remove and destroy a punctual light entity from the Filament `Scene`
/// using `Scene::remove(utils::Entity)` (O-FIL-2).
- (void)removeLocalLight:(int64_t)localId;

// MARK: - Scene geometry & frame rendering

/// Build default region ground plane + reference beacon geometry once
/// materials are loaded so the live 3D viewport renders immediately on connect.
- (void)buildInitialRegionScene;

/// Execute `Renderer::beginFrame` -> `Renderer::render` -> `Renderer::endFrame`.
/// Returns YES if a frame was rendered, NO if `beginFrame` skipped.
- (BOOL)renderFrameWithSwapChain:(FilamentSwapChainToken *)swapChain
                     timestampNs:(uint64_t)timestampNs;

/// Synchronously flush and destroy all Filament objects owned by this bridge.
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
