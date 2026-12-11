// Linkpoint for iOS — Native Filament 1.81.0 Metal Host Bridge (Objective-C++).
//
// Thin Objective-C++ bridge that owns a filament::Engine created with
// filament::Engine::Backend::METAL, binds a filament::SwapChain to a
// CAMetalLayer, manages Renderer / View / Scene / Camera / Lights /
// Materials / Textures, and tears down all GPU resources in strict
// reverse creation order.

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

NS_ASSUME_NONNULL_BEGIN

/// Error domain emitted by LPFilamentMetalBridge.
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

/// Native Objective-C++ bridge to Filament 1.81.0 on Metal.
/// All methods MUST be called on the main thread (the Filament engine thread).
@interface LPFilamentMetalBridge : NSObject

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

NS_ASSUME_NONNULL_END
