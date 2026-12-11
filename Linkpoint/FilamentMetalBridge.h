// Linkpoint for iOS — Objective-C++ bridge for Filament 1.81.0 on Metal.
//
// Exposes Filament's C++20 API (`filament::Engine`, `SwapChain`, `Renderer`,
// `Scene`, `View`, `Camera`, `LightManager`, `Material`, `MaterialInstance`,
// `Texture`, `RenderableManager`) to Swift (`FilamentMetalRenderEngine`)
// without leaking C++ headers into Swift modules.

#import <Foundation/Foundation.h>
#import <QuartzCore/CAMetalLayer.h>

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

NS_ASSUME_NONNULL_END
