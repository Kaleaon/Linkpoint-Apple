// Linkpoint for iOS — Objective-C++20 implementation of `LPFilamentMetalBridge`.
//
// Implements the fine-grained 1:1 Filament v1.81.0 Metal C++ bridge used by
// `FilamentWorldRenderEngine` against `Linkpoint/Frameworks/Filament.xcframework`.

#import "FilamentMetalBridge.h"

#if ((defined(TARGET_OS_IOS) && TARGET_OS_IOS) || (defined(TARGET_OS_OSX) && TARGET_OS_OSX)) && (!defined(TARGET_OS_VISION) || !TARGET_OS_VISION)

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include <backend/DriverEnums.h>
#include <backend/PixelBufferDescriptor.h>
#include <filament/Box.h>
#include <filament/Camera.h>
#include <filament/Color.h>
#include <filament/ColorGrading.h>
#include <filament/Engine.h>
#include <filament/IndexBuffer.h>
#include <filament/IndirectLight.h>
#include <filament/InstanceBuffer.h>
#include <filament/LightManager.h>
#include <filament/Material.h>
#include <filament/MaterialInstance.h>
#include <filament/Options.h>
#include <filament/RenderTarget.h>
#include <filament/RenderableManager.h>
#include <filament/Renderer.h>
#include <filament/Scene.h>
#include <filament/Skybox.h>
#include <filament/SwapChain.h>
#include <filament/Texture.h>
#include <filament/TextureSampler.h>
#include <filament/ToneMapper.h>
#include <filament/TransformManager.h>
#include <filament/VertexBuffer.h>
#include <filament/View.h>
#include <filament/Viewport.h>
#include <math/mat4.h>
#include <math/vec2.h>
#include <math/vec3.h>
#include <math/vec4.h>
#include <utils/Entity.h>
#include <utils/EntityManager.h>

using namespace filament;
using namespace filament::math;

// =============================================================================
// MARK: - LPFilamentMetalBridge (FilamentWorldRenderEngine)
// =============================================================================

static NSErrorDomain const LPFilamentBridgeErrorDomain = @"app.linkpoint.filament.bridge";

static void lpFreeHeapBuffer(void *buffer, size_t size, void *user) {
    (void)size;
    (void)user;
    std::free(buffer);
}

static void lpFreeHeapBufferWithCompletion(void *buffer, size_t size, void *user) {
    (void)size;
    std::free(buffer);
    if (user) {
        void (^completion)(void) = (__bridge_transfer void (^)(void))user;
        completion();
    }
}

static void *lpCopyDataToHeap(NSData *data, size_t *outSize) {
    const size_t byteLength = static_cast<size_t>(data.length);
    if (outSize) {
        *outSize = byteLength;
    }
    if (byteLength == 0) {
        return nullptr;
    }
    void *copy = std::malloc(byteLength);
    if (!copy) {
        return nullptr;
    }
    std::memcpy(copy, data.bytes, byteLength);
    return copy;
}

static TextureSampler lpSamplerForMode(LPFilamentSamplerMode mode) {
    if (mode == LPFilamentSamplerModeClampNearest) {
        return TextureSampler(
            TextureSampler::MinFilter::NEAREST,
            TextureSampler::MagFilter::NEAREST,
            TextureSampler::WrapMode::CLAMP_TO_EDGE
        );
    }
    TextureSampler sampler(
        TextureSampler::MinFilter::LINEAR_MIPMAP_LINEAR,
        TextureSampler::MagFilter::LINEAR,
        mode == LPFilamentSamplerModeClampLinear
            ? TextureSampler::WrapMode::CLAMP_TO_EDGE
            : TextureSampler::WrapMode::REPEAT
    );
    return sampler;
}

// MARK: - Handle Wrapper Implementations

@interface LPFilamentSwapChain ()
@property (nonatomic, assign) SwapChain *native;
@property (nonatomic, assign, readwrite) BOOL headless;
@end
@implementation LPFilamentSwapChain
@end

@interface LPFilamentScene ()
@property (nonatomic, assign) Scene *native;
@end
@implementation LPFilamentScene
@end

@interface LPFilamentView ()
@property (nonatomic, assign) View *native;
@property (nonatomic, assign) ColorGrading *ownedColorGrading;
@end
@implementation LPFilamentView
@end

@interface LPFilamentCamera ()
@property (nonatomic, assign) Camera *native;
@end
@implementation LPFilamentCamera
@end

@interface LPFilamentMaterial ()
@property (nonatomic, assign) Material *native;
@property (nonatomic, copy, readwrite) NSString *name;
@end
@implementation LPFilamentMaterial
- (BOOL)hasParameter:(NSString *)parameterName {
    if (!self.native || parameterName.length == 0) {
        return NO;
    }
    return self.native->hasParameter(parameterName.UTF8String) ? YES : NO;
}
@end

@interface LPFilamentMaterialInstance ()
@property (nonatomic, assign) MaterialInstance *native;
@end
@implementation LPFilamentMaterialInstance
@end

@interface LPFilamentTexture ()
@property (nonatomic, assign) Texture *native;
@property (nonatomic, assign, readwrite) uint32_t width;
@property (nonatomic, assign, readwrite) uint32_t height;
@property (nonatomic, assign, readwrite) uint8_t levels;
@property (nonatomic, assign, readwrite) BOOL cubemap;
@property (nonatomic, assign) NSUInteger estimatedBytes;
@property (nonatomic, strong, nullable) id<MTLTexture> externalMetalTexture;
@end
@implementation LPFilamentTexture
@end

@interface LPFilamentRenderTarget ()
@property (nonatomic, assign) RenderTarget *native;
@property (nonatomic, strong, readwrite) LPFilamentTexture *colorTexture;
@property (nonatomic, strong, readwrite) LPFilamentTexture *depthTexture;
@property (nonatomic, assign, readwrite) uint32_t width;
@property (nonatomic, assign, readwrite) uint32_t height;
@end
@implementation LPFilamentRenderTarget
@end

@interface LPFilamentIndirectLight ()
@property (nonatomic, assign) IndirectLight *native;
@end
@implementation LPFilamentIndirectLight
@end

@interface LPFilamentSkybox ()
@property (nonatomic, assign) Skybox *native;
@end
@implementation LPFilamentSkybox
@end

@interface LPFilamentVertexBuffer ()
@property (nonatomic, assign) VertexBuffer *native;
@property (nonatomic, assign, readwrite) uint32_t vertexCount;
@property (nonatomic, assign) NSUInteger estimatedBytes;
@end
@implementation LPFilamentVertexBuffer
@end

@interface LPFilamentIndexBuffer ()
@property (nonatomic, assign) IndexBuffer *native;
@property (nonatomic, assign, readwrite) uint32_t indexCount;
@property (nonatomic, assign) NSUInteger estimatedBytes;
@end
@implementation LPFilamentIndexBuffer
@end

@interface LPFilamentInstanceBuffer ()
@property (nonatomic, assign) InstanceBuffer *native;
@property (nonatomic, assign, readwrite) uint32_t instanceCount;
@property (nonatomic, assign) NSUInteger estimatedBytes;
@end
@implementation LPFilamentInstanceBuffer
@end

@interface LPFilamentEntity ()
@property (nonatomic, assign) utils::Entity native;
@end
@implementation LPFilamentEntity
- (int32_t)rawId {
    return self.native.getId();
}
@end

// MARK: - LPFilamentMetalBridge Implementation

@interface LPFilamentMetalBridge ()
@property (nonatomic, assign) Engine *engine;
@property (nonatomic, assign) Renderer *renderer;
@property (nonatomic, assign, readwrite) BOOL destroyed;
@property (nonatomic, assign, readwrite) NSUInteger estimatedGpuBytes;
@end

@implementation LPFilamentMetalBridge {
    std::vector<mat4f> _boneScratchBuffer;
}

- (nullable instancetype)initWithError:(NSError * _Nullable * _Nullable)error {
    self = [super init];
    if (!self) {
        return nil;
    }

    Engine *createdEngine = Engine::create(Engine::Backend::METAL);
    if (!createdEngine) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentBridgeErrorDomain
                                         code:1001
                                     userInfo:@{NSLocalizedDescriptionKey: @"Filament Engine::create(Backend::METAL) returned null."}];
        }
        return nil;
    }

    Renderer *createdRenderer = createdEngine->createRenderer();
    if (!createdRenderer) {
        Engine::destroy(&createdEngine);
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentBridgeErrorDomain
                                         code:1002
                                     userInfo:@{NSLocalizedDescriptionKey: @"Filament Engine::createRenderer() returned null."}];
        }
        return nil;
    }

    _engine = createdEngine;
    _renderer = createdRenderer;
    _destroyed = NO;
    _estimatedGpuBytes = 0;
    return self;
}

- (nullable instancetype)init {
    return [self initWithError:nil];
}

- (void)dealloc {
    [self destroyEngine];
}

// MARK: Lifecycle & SwapChain

- (BOOL)flushAndWaitWithTimeoutNs:(uint64_t)timeoutNs {
    if (!_engine || _destroyed) {
        return YES;
    }
    return _engine->flushAndWait(timeoutNs) ? YES : NO;
}

- (nullable LPFilamentSwapChain *)createSwapChainWithMetalLayer:(CAMetalLayer *)metalLayer {
    if (!_engine || _destroyed || !metalLayer) {
        return nil;
    }
    SwapChain *native = _engine->createSwapChain((__bridge void *)metalLayer);
    if (!native) {
        return nil;
    }
    LPFilamentSwapChain *wrapper = [[LPFilamentSwapChain alloc] init];
    wrapper.native = native;
    wrapper.headless = NO;
    return wrapper;
}

- (nullable LPFilamentSwapChain *)createHeadlessSwapChainWithWidth:(uint32_t)width height:(uint32_t)height {
    if (!_engine || _destroyed) {
        return nil;
    }
    uint32_t safeW = width > 0 ? width : 1;
    uint32_t safeH = height > 0 ? height : 1;
    SwapChain *native = _engine->createSwapChain(safeW, safeH);
    if (!native) {
        return nil;
    }
    LPFilamentSwapChain *wrapper = [[LPFilamentSwapChain alloc] init];
    wrapper.native = native;
    wrapper.headless = YES;
    return wrapper;
}

- (void)destroySwapChain:(LPFilamentSwapChain *)swapChain {
    if (!_engine || _destroyed || !swapChain.native) {
        swapChain.native = nullptr;
        return;
    }
    _engine->destroy(swapChain.native);
    swapChain.native = nullptr;
}

- (void)destroyEngine {
    if (_destroyed || !_engine) {
        return;
    }
    _destroyed = YES;
    if (_renderer) {
        _engine->destroy(_renderer);
        _renderer = nullptr;
    }
    Engine *engineToDestroy = _engine;
    _engine = nullptr;
    Engine::destroy(&engineToDestroy);
    _estimatedGpuBytes = 0;
    _boneScratchBuffer.clear();
    _boneScratchBuffer.shrink_to_fit();
}

// MARK: Renderer Frame Loop

- (void)setClearColorR:(float)r g:(float)g b:(float)b a:(float)a clear:(BOOL)clear discard:(BOOL)discard {
    if (!_renderer || _destroyed) {
        return;
    }
    Renderer::ClearOptions opts;
    opts.clearColor = float4{r, g, b, a};
    opts.clear = (clear == YES);
    opts.discard = (discard == YES);
    _renderer->setClearOptions(opts);
}

- (BOOL)beginFrameWithSwapChain:(LPFilamentSwapChain *)swapChain {
    if (!_renderer || _destroyed || !swapChain.native) {
        return NO;
    }
    return _renderer->beginFrame(swapChain.native) ? YES : NO;
}

- (void)renderView:(LPFilamentView *)view {
    if (!_renderer || _destroyed || !view.native) {
        return;
    }
    _renderer->render(view.native);
}

- (void)renderStandaloneView:(LPFilamentView *)view {
    if (!_renderer || _destroyed || !view.native) {
        return;
    }
    _renderer->renderStandaloneView(view.native);
}

- (void)endFrame {
    if (!_renderer || _destroyed) {
        return;
    }
    _renderer->endFrame();
}

- (BOOL)readPixelsFromRenderTarget:(LPFilamentRenderTarget *)renderTarget
                             width:(uint32_t)width
                            height:(uint32_t)height
                        completion:(void (^)(NSData * _Nullable rgbaBytes))completion {
    if (!_renderer || _destroyed || !renderTarget.native || width == 0 || height == 0) {
        if (completion) {
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                completion(nil);
            });
        }
        return NO;
    }
    const size_t byteCount = static_cast<size_t>(width) * static_cast<size_t>(height) * 4;
    void *pixelBuffer = std::malloc(byteCount);
    if (!pixelBuffer) {
        if (completion) {
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                completion(nil);
            });
        }
        return NO;
    }

    void (^copiedCompletion)(NSData * _Nullable) = [completion copy];
    void *context = (__bridge_retained void *)copiedCompletion;

    backend::PixelBufferDescriptor descriptor(
        pixelBuffer,
        byteCount,
        backend::PixelDataFormat::RGBA,
        backend::PixelDataType::UBYTE,
        [](void *buffer, size_t size, void *user) {
            void (^handler)(NSData * _Nullable) = (__bridge_transfer void (^)(NSData * _Nullable))user;
            NSData *data = [NSData dataWithBytesNoCopy:buffer length:size freeWhenDone:YES];
            if (handler) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    handler(data);
                });
            }
        },
        context
    );
    _renderer->readPixels(renderTarget.native, 0, 0, width, height, std::move(descriptor));
    return YES;
}

// MARK: Scene & Entities

- (nullable LPFilamentScene *)createScene {
    if (!_engine || _destroyed) {
        return nil;
    }
    Scene *native = _engine->createScene();
    if (!native) {
        return nil;
    }
    LPFilamentScene *wrapper = [[LPFilamentScene alloc] init];
    wrapper.native = native;
    return wrapper;
}

- (void)destroyScene:(LPFilamentScene *)scene {
    if (!_engine || _destroyed || !scene.native) {
        scene.native = nullptr;
        return;
    }
    _engine->destroy(scene.native);
    scene.native = nullptr;
}

- (LPFilamentEntity *)createEntity {
    LPFilamentEntity *wrapper = [[LPFilamentEntity alloc] init];
    if (_engine && !_destroyed) {
        wrapper.native = _engine->getEntityManager().create();
    }
    return wrapper;
}

- (void)destroyEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    utils::Entity e = entity.native;
    _engine->destroy(e);
    _engine->getEntityManager().destroy(e);
    entity.native = utils::Entity();
}

- (void)addEntity:(LPFilamentEntity *)entity toScene:(LPFilamentScene *)scene {
    if (!_engine || _destroyed || !scene.native || entity.native.isNull()) {
        return;
    }
    scene.native->addEntity(entity.native);
}

- (void)removeEntity:(LPFilamentEntity *)entity fromScene:(LPFilamentScene *)scene {
    if (!_engine || _destroyed || !scene.native || entity.native.isNull()) {
        return;
    }
    // Filament v1.81.0 C++ Scene::remove (verified in Scene.h:137).
    scene.native->remove(entity.native);
}

- (void)setSkybox:(nullable LPFilamentSkybox *)skybox onScene:(LPFilamentScene *)scene {
    if (!_engine || _destroyed || !scene.native) {
        return;
    }
    scene.native->setSkybox(skybox ? skybox.native : nullptr);
}

- (void)setIndirectLight:(nullable LPFilamentIndirectLight *)indirectLight onScene:(LPFilamentScene *)scene {
    if (!_engine || _destroyed || !scene.native) {
        return;
    }
    scene.native->setIndirectLight(indirectLight ? indirectLight.native : nullptr);
}

// MARK: View & Post-Processing

- (nullable LPFilamentView *)createView {
    if (!_engine || _destroyed) {
        return nil;
    }
    View *native = _engine->createView();
    if (!native) {
        return nil;
    }
    LPFilamentView *wrapper = [[LPFilamentView alloc] init];
    wrapper.native = native;
    wrapper.ownedColorGrading = nullptr;
    return wrapper;
}

- (void)destroyView:(LPFilamentView *)view {
    if (!_engine || _destroyed) {
        view.native = nullptr;
        view.ownedColorGrading = nullptr;
        return;
    }
    if (view.native) {
        view.native->setColorGrading(nullptr);
    }
    if (view.ownedColorGrading) {
        _engine->destroy(view.ownedColorGrading);
        view.ownedColorGrading = nullptr;
    }
    if (view.native) {
        _engine->destroy(view.native);
        view.native = nullptr;
    }
}

- (void)setScene:(nullable LPFilamentScene *)scene onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    view.native->setScene(scene ? scene.native : nullptr);
}

- (void)setCamera:(nullable LPFilamentCamera *)camera onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    view.native->setCamera(camera ? camera.native : nullptr);
}

- (void)setViewportX:(int32_t)x y:(int32_t)y width:(uint32_t)width height:(uint32_t)height onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    view.native->setViewport(Viewport(x, y, width, height));
}

- (void)setRenderTarget:(nullable LPFilamentRenderTarget *)renderTarget onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    view.native->setRenderTarget(renderTarget ? renderTarget.native : nullptr);
}

- (void)setVisibleLayersSelect:(uint8_t)select values:(uint8_t)values onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    view.native->setVisibleLayers(select, values);
}

- (void)setBlendMode:(LPFilamentViewBlendMode)blendMode onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    view.native->setBlendMode(
        blendMode == LPFilamentViewBlendModeTranslucent
            ? View::BlendMode::TRANSLUCENT
            : View::BlendMode::OPAQUE
    );
}

- (void)setPostProcessingEnabled:(BOOL)enabled onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    view.native->setPostProcessingEnabled(enabled == YES);
}

- (void)setShadowingEnabled:(BOOL)enabled onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    view.native->setShadowingEnabled(enabled == YES);
}

- (void)configureLinearColorGradingOnView:(LPFilamentView *)view {
    [self configureColorGradingWithToneMapper:LPFilamentToneMapperLinear
                                   exposureEv:0.0f
                                     contrast:1.0f
                                   saturation:1.0f
                                  temperature:0.0f
                                         tint:0.0f
                               shadowsBalance:0.0f
                              midtonesBalance:0.0f
                            highlightsBalance:0.0f
                                   lutQuality:LPFilamentColorGradingQualityMedium
                                 gamutMapping:NO
                                       onView:view];
}

- (void)clearColorGradingOnView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    view.native->setColorGrading(nullptr);
}

- (void)destroyColorGradingOnView:(LPFilamentView *)view {
    if (!_engine || _destroyed) {
        view.ownedColorGrading = nullptr;
        return;
    }
    if (view.ownedColorGrading) {
        _engine->destroy(view.ownedColorGrading);
        view.ownedColorGrading = nullptr;
    }
}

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
                                     onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    ColorGrading *previousGrading = view.ownedColorGrading;
    LinearToneMapper linearMapper;
    PBRNeutralToneMapper neutralMapper;
    ACESToneMapper acesMapper;
    FilmicToneMapper filmicMapper;
    ToneMapper const *selectedMapper = &linearMapper;
    switch (toneMapper) {
        case LPFilamentToneMapperNeutral:
            selectedMapper = &neutralMapper;
            break;
        case LPFilamentToneMapperACES:
            selectedMapper = &acesMapper;
            break;
        case LPFilamentToneMapperFilmic:
            selectedMapper = &filmicMapper;
            break;
        case LPFilamentToneMapperLinear:
        default:
            selectedMapper = &linearMapper;
            break;
    }
    ColorGrading::QualityLevel qualityLevel = ColorGrading::QualityLevel::MEDIUM;
    switch (lutQuality) {
        case LPFilamentColorGradingQualityHigh:
            qualityLevel = ColorGrading::QualityLevel::HIGH;
            break;
        case LPFilamentColorGradingQualityUltra:
            qualityLevel = ColorGrading::QualityLevel::ULTRA;
            break;
        case LPFilamentColorGradingQualityMedium:
        default:
            qualityLevel = ColorGrading::QualityLevel::MEDIUM;
            break;
    }
    const float sh = 1.0f + fmaxf(-0.5f, fminf(shadowsBalance, 0.5f));
    const float md = 1.0f + fmaxf(-0.5f, fminf(midtonesBalance, 0.5f));
    const float hi = 1.0f + fmaxf(-0.5f, fminf(highlightsBalance, 0.5f));
    ColorGrading *cg = ColorGrading::Builder()
        .quality(qualityLevel)
        .toneMapper(selectedMapper)
        .exposure(exposureEv)
        .contrast(contrast)
        .saturation(saturation)
        .whiteBalance(temperature, tint)
        .shadowsMidtonesHighlights(
            float4{sh, sh, sh, 1.0f},
            float4{md, md, md, 1.0f},
            float4{hi, hi, hi, 1.0f},
            float4{0.0f, 0.333f, 0.55f, 1.0f}
        )
        .gamutMapping(gamutMapping == YES)
        .build(*_engine);
    view.ownedColorGrading = cg;
    view.native->setColorGrading(cg);
    if (previousGrading) {
        _engine->destroy(previousGrading);
    }
}

- (void)setBloomEnabled:(BOOL)enabled strength:(float)strength levels:(uint8_t)levels highlight:(float)highlight onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    BloomOptions opts;
    opts.enabled = (enabled == YES);
    opts.strength = strength;
    opts.levels = levels;
    opts.highlight = highlight;
    opts.blendMode = BloomOptions::BlendMode::ADD;
    opts.threshold = true;
    view.native->setBloomOptions(opts);
}

- (void)setDepthOfFieldEnabled:(BOOL)enabled cocScale:(float)cocScale focusDistance:(float)focusDistance onView:(LPFilamentView *)view camera:(LPFilamentCamera *)camera {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    if (camera && camera.native) {
        camera.native->setFocusDistance(fmaxf(focusDistance, 0.5f));
    }
    DepthOfFieldOptions opts;
    opts.enabled = (enabled == YES);
    opts.cocScale = fmaxf(0.18f, fminf(cocScale, 2.2f));
    opts.filter = DepthOfFieldOptions::Filter::MEDIAN;
    opts.nativeResolution = false;
    view.native->setDepthOfFieldOptions(opts);
}

- (void)setFogEnabled:(BOOL)enabled distance:(float)distance density:(float)density color:(simd_float3)color iblColor:(BOOL)iblColor onView:(LPFilamentView *)view {
    [self setFogEnabled:enabled
               distance:distance
         cutOffDistance:INFINITY
         maximumOpacity:enabled ? 0.45f : 0.0f
                density:density
                 height:0.0f
          heightFalloff:0.0f
      inScatteringStart:0.0f
       inScatteringSize:-1.0f
        fogColorFromIbl:iblColor
                  color:color
                 onView:view];
}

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
               onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    FogOptions opts;
    opts.enabled = (enabled == YES);
    opts.distance = distance;
    opts.cutOffDistance = cutOffDistance;
    opts.maximumOpacity = maximumOpacity;
    opts.height = height;
    opts.heightFalloff = heightFalloff;
    opts.density = density;
    opts.inScatteringStart = inScatteringStart;
    opts.inScatteringSize = inScatteringSize;
    opts.color = LinearColor{color.x, color.y, color.z};
    opts.fogColorFromIbl = (fogColorFromIbl == YES);
    view.native->setFogOptions(opts);
}

- (void)setDynamicResolutionEnabled:(BOOL)enabled minScale:(float)minScale maxScale:(float)maxScale onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    DynamicResolutionOptions opts;
    opts.enabled = (enabled == YES);
    opts.minScale = float2{minScale, minScale};
    opts.maxScale = float2{maxScale, maxScale};
    view.native->setDynamicResolutionOptions(opts);
}

- (void)configureViewEffectsSsaoQuality:(uint8_t)ssaoQuality
                       antiAliasingMode:(uint8_t)antiAliasingMode
                             ssrEnabled:(BOOL)ssrEnabled
                                 onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }

    View::AmbientOcclusionOptions ao{};
    ao.enabled = ssaoQuality > 0;
    if (ssaoQuality == 1) {
        ao.quality = View::QualityLevel::LOW;
        ao.lowPassFilter = View::QualityLevel::LOW;
        ao.upsampling = View::QualityLevel::LOW;
        ao.resolution = 0.5f;
    } else if (ssaoQuality == 2) {
        ao.quality = View::QualityLevel::MEDIUM;
        ao.lowPassFilter = View::QualityLevel::MEDIUM;
        ao.upsampling = View::QualityLevel::LOW;
        ao.resolution = 0.5f;
    } else if (ssaoQuality >= 3) {
        ao.quality = View::QualityLevel::HIGH;
        ao.lowPassFilter = View::QualityLevel::HIGH;
        ao.upsampling = View::QualityLevel::HIGH;
        ao.resolution = 1.0f;
    }
    view.native->setAmbientOcclusionOptions(ao);

    // 0 = none, 1 = fxaa, 2 = taa, 3 = msaa_4x
    view.native->setAntiAliasing(antiAliasingMode == 1 ? View::AntiAliasing::FXAA : View::AntiAliasing::NONE);

    View::TemporalAntiAliasingOptions taa{};
    taa.enabled = (antiAliasingMode == 2);
    view.native->setTemporalAntiAliasingOptions(taa);

    View::MultiSampleAntiAliasingOptions msaa{};
    msaa.enabled = (antiAliasingMode == 3);
    msaa.sampleCount = (antiAliasingMode == 3) ? 4 : 1;
    view.native->setMultiSampleAntiAliasingOptions(msaa);

    View::ScreenSpaceReflectionsOptions ssr{};
    ssr.enabled = (ssrEnabled == YES);
    view.native->setScreenSpaceReflectionsOptions(ssr);
}

- (void)setAmbientOcclusionQuality:(LPFilamentSsaoQuality)quality onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    AmbientOcclusionOptions opts;
    switch (quality) {
        case LPFilamentSsaoQualityOff:
            opts.enabled = false;
            break;
        case LPFilamentSsaoQualityLow:
            opts.enabled = true;
            opts.quality = QualityLevel::LOW;
            opts.lowPassFilter = QualityLevel::LOW;
            opts.upsampling = QualityLevel::LOW;
            opts.resolution = 0.5f;
            break;
        case LPFilamentSsaoQualityMedium:
            opts.enabled = true;
            opts.quality = QualityLevel::MEDIUM;
            opts.lowPassFilter = QualityLevel::MEDIUM;
            opts.upsampling = QualityLevel::LOW;
            opts.resolution = 0.5f;
            break;
        case LPFilamentSsaoQualityHigh:
            opts.enabled = true;
            opts.quality = QualityLevel::HIGH;
            opts.lowPassFilter = QualityLevel::HIGH;
            opts.upsampling = QualityLevel::HIGH;
            opts.resolution = 1.0f;
            break;
    }
    view.native->setAmbientOcclusionOptions(opts);
}

- (void)setScreenSpaceReflectionsEnabled:(BOOL)enabled onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    ScreenSpaceReflectionsOptions opts;
    opts.enabled = (enabled == YES);
    view.native->setScreenSpaceReflectionsOptions(opts);
}

- (void)setAntiAliasingMode:(LPFilamentAntiAliasingMode)mode onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    TemporalAntiAliasingOptions taa;
    MultiSampleAntiAliasingOptions msaa;
    switch (mode) {
        case LPFilamentAntiAliasingModeNone:
            view.native->setAntiAliasing(AntiAliasing::NONE);
            taa.enabled = false;
            msaa.enabled = false;
            msaa.sampleCount = 1;
            break;
        case LPFilamentAntiAliasingModeFXAA:
            view.native->setAntiAliasing(AntiAliasing::FXAA);
            taa.enabled = false;
            msaa.enabled = false;
            msaa.sampleCount = 1;
            break;
        case LPFilamentAntiAliasingModeTAA:
            view.native->setAntiAliasing(AntiAliasing::NONE);
            taa.enabled = true;
            msaa.enabled = false;
            msaa.sampleCount = 1;
            break;
        case LPFilamentAntiAliasingModeMSAA4x:
            view.native->setAntiAliasing(AntiAliasing::NONE);
            taa.enabled = false;
            msaa.enabled = true;
            msaa.sampleCount = 4;
            break;
    }
    view.native->setTemporalAntiAliasingOptions(taa);
    view.native->setMultiSampleAntiAliasingOptions(msaa);
}

// MARK: Camera

- (nullable LPFilamentCamera *)createCameraForEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return nil;
    }
    Camera *native = _engine->createCamera(entity.native);
    if (!native) {
        return nil;
    }
    LPFilamentCamera *wrapper = [[LPFilamentCamera alloc] init];
    wrapper.native = native;
    return wrapper;
}

- (void)destroyCameraForEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    _engine->destroyCameraComponent(entity.native);
}

- (void)setProjectionFovDegrees:(double)fovDegrees aspect:(double)aspect near:(double)nearPlane far:(double)farPlane onCamera:(LPFilamentCamera *)camera {
    if (!_engine || _destroyed || !camera.native) {
        return;
    }
    camera.native->setProjection(fovDegrees, aspect, nearPlane, farPlane, Camera::Fov::VERTICAL);
}

- (void)setOrthographicProjectionLeft:(double)left
                                right:(double)right
                               bottom:(double)bottom
                                  top:(double)top
                                 near:(double)nearPlane
                                  far:(double)farPlane
                             onCamera:(LPFilamentCamera *)camera {
    if (!_engine || _destroyed || !camera.native) {
        return;
    }
    camera.native->setProjection(
        Camera::Projection::ORTHO,
        left,
        right,
        bottom,
        top,
        nearPlane,
        farPlane
    );
}

- (void)lookAtEye:(simd_double3)eye center:(simd_double3)center up:(simd_double3)up onCamera:(LPFilamentCamera *)camera {
    if (!_engine || _destroyed || !camera.native) {
        return;
    }
    camera.native->lookAt(
        double3{eye.x, eye.y, eye.z},
        double3{center.x, center.y, center.z},
        double3{up.x, up.y, up.z}
    );
}

- (void)setExposure:(float)exposure onCamera:(LPFilamentCamera *)camera {
    if (!_engine || _destroyed || !camera.native) {
        return;
    }
    camera.native->setExposure(exposure);
}

- (void)setFocusDistance:(float)focusDistance onCamera:(LPFilamentCamera *)camera {
    if (!_engine || _destroyed || !camera || !camera.native) {
        return;
    }
    const float clamped = fmaxf(0.5f, fminf(focusDistance, 120.0f));
    camera.native->setFocusDistance(clamped);
}

// MARK: Materials & MaterialInstances

- (nullable LPFilamentMaterial *)createMaterialWithPackageData:(NSData *)packageData error:(NSError * _Nullable * _Nullable)error {
    if (!_engine || _destroyed || packageData.length == 0) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentBridgeErrorDomain
                                         code:2001
                                     userInfo:@{NSLocalizedDescriptionKey: @"Empty .filamat package or destroyed engine."}];
        }
        return nil;
    }
    Material *native = Material::Builder()
        .package(packageData.bytes, static_cast<size_t>(packageData.length))
        .build(*_engine);
    if (!native) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentBridgeErrorDomain
                                         code:2002
                                     userInfo:@{NSLocalizedDescriptionKey: @"Filament Material::Builder::build failed for .filamat package."}];
        }
        return nil;
    }
    LPFilamentMaterial *wrapper = [[LPFilamentMaterial alloc] init];
    wrapper.native = native;
    const char *matName = native->getName();
    wrapper.name = matName ? [NSString stringWithUTF8String:matName] : @"";
    return wrapper;
}

- (void)compileMaterial:(LPFilamentMaterial *)material variantMask:(uint32_t)variantMask highPriority:(BOOL)highPriority {
    if (!_engine || _destroyed || !material.native) {
        return;
    }
    const backend::CompilerPriorityQueue priority = highPriority
        ? backend::CompilerPriorityQueue::HIGH
        : backend::CompilerPriorityQueue::LOW;
    material.native->compile(priority, static_cast<UserVariantFilterMask>(variantMask));
}

- (void)destroyMaterial:(LPFilamentMaterial *)material {
    if (!_engine || _destroyed || !material.native) {
        material.native = nullptr;
        return;
    }
    _engine->destroy(material.native);
    material.native = nullptr;
}

- (nullable LPFilamentMaterialInstance *)createMaterialInstanceFromMaterial:(LPFilamentMaterial *)material name:(nullable NSString *)name {
    if (!_engine || _destroyed || !material.native) {
        return nil;
    }
    MaterialInstance *native = material.native->createInstance(name ? name.UTF8String : nullptr);
    if (!native) {
        return nil;
    }
    LPFilamentMaterialInstance *wrapper = [[LPFilamentMaterialInstance alloc] init];
    wrapper.native = native;
    return wrapper;
}

- (void)destroyMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native) {
        instance.native = nullptr;
        return;
    }
    _engine->destroy(instance.native);
    instance.native = nullptr;
}

- (void)setFloat:(float)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native || name.length == 0) {
        return;
    }
    if (instance.native->getMaterial()->hasParameter(name.UTF8String)) {
        instance.native->setParameter(name.UTF8String, value);
    }
}

- (void)setFloat2:(simd_float2)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native || name.length == 0) {
        return;
    }
    if (instance.native->getMaterial()->hasParameter(name.UTF8String)) {
        instance.native->setParameter(name.UTF8String, float2{value.x, value.y});
    }
}

- (void)setFloat3:(simd_float3)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native || name.length == 0) {
        return;
    }
    if (instance.native->getMaterial()->hasParameter(name.UTF8String)) {
        instance.native->setParameter(name.UTF8String, float3{value.x, value.y, value.z});
    }
}

- (void)setFloat4:(simd_float4)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native || name.length == 0) {
        return;
    }
    if (instance.native->getMaterial()->hasParameter(name.UTF8String)) {
        instance.native->setParameter(name.UTF8String, float4{value.x, value.y, value.z, value.w});
    }
}

- (void)setMat4:(simd_float4x4)value forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native || name.length == 0) {
        return;
    }
    if (instance.native->getMaterial()->hasParameter(name.UTF8String)) {
        mat4f m(
            float4{value.columns[0].x, value.columns[0].y, value.columns[0].z, value.columns[0].w},
            float4{value.columns[1].x, value.columns[1].y, value.columns[1].z, value.columns[1].w},
            float4{value.columns[2].x, value.columns[2].y, value.columns[2].z, value.columns[2].w},
            float4{value.columns[3].x, value.columns[3].y, value.columns[3].z, value.columns[3].w}
        );
        instance.native->setParameter(name.UTF8String, m);
    }
}

- (void)setTexture:(LPFilamentTexture *)texture samplerMode:(LPFilamentSamplerMode)samplerMode forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native || !texture.native || name.length == 0) {
        return;
    }
    if (instance.native->getMaterial()->hasParameter(name.UTF8String)) {
        instance.native->setParameter(name.UTF8String, texture.native, lpSamplerForMode(samplerMode));
    }
}

- (void)setMaskThreshold:(float)threshold onMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native) {
        return;
    }
    instance.native->setMaskThreshold(threshold);
}

- (void)setDoubleSided:(BOOL)doubleSided onMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native) {
        return;
    }
    instance.native->setDoubleSided(doubleSided == YES);
}

// MARK: Textures & RenderTargets

- (BOOL)isR11G11B10FCubemapSupported {
    if (!_engine || _destroyed) {
        return NO;
    }
    return Texture::isTextureFormatSupported(*_engine, Texture::InternalFormat::R11F_G11F_B10F) ? YES : NO;
}

- (BOOL)isTextureFormatSupported:(NSString *)internalFormatName {
    if (!_engine || _destroyed || internalFormatName.length == 0) {
        return NO;
    }
    if ([internalFormatName isEqualToString:@"RGBA8"]) {
        return Texture::isTextureFormatSupported(*_engine, Texture::InternalFormat::RGBA8) ? YES : NO;
    }
    if ([internalFormatName isEqualToString:@"RGBA_ASTC_4x4"]) {
        return Texture::isTextureFormatSupported(*_engine, Texture::InternalFormat::RGBA_ASTC_4x4) ? YES : NO;
    }
    if ([internalFormatName isEqualToString:@"ETC2_EAC_RGBA8"]) {
        return Texture::isTextureFormatSupported(*_engine, Texture::InternalFormat::ETC2_EAC_RGBA8) ? YES : NO;
    }
    if ([internalFormatName isEqualToString:@"ETC2_RGB8"]) {
        return Texture::isTextureFormatSupported(*_engine, Texture::InternalFormat::ETC2_RGB8) ? YES : NO;
    }
    return NO;
}

- (nullable LPFilamentTexture *)create2DRGBA8TextureWithWidth:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps {
    return [self create2DRGBA8TextureWithWidth:width height:height pixels:rgbaBytes generateMipmaps:generateMipmaps onUploadComplete:nil];
}

- (nullable LPFilamentTexture *)create2DRGBA8TextureWithWidth:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps onUploadComplete:(void (^ _Nullable)(void))onUploadComplete {
    if (!_engine || _destroyed || width == 0 || height == 0 || rgbaBytes.length == 0) {
        return nil;
    }
    uint8_t levels = 1;
    if (generateMipmaps) {
        uint32_t maxDim = width > height ? width : height;
        while (maxDim > 1) {
            maxDim >>= 1;
            levels++;
        }
    }
    Texture *native = Texture::Builder()
        .width(width)
        .height(height)
        .levels(levels)
        .sampler(Texture::Sampler::SAMPLER_2D)
        .format(Texture::InternalFormat::RGBA8)
        .usage(Texture::Usage::DEFAULT)
        .build(*_engine);
    if (!native) {
        return nil;
    }

    size_t byteSize = 0;
    void *copy = lpCopyDataToHeap(rgbaBytes, &byteSize);
    if (!copy) {
        _engine->destroy(native);
        return nil;
    }
    if (onUploadComplete) {
        void *retainedBlock = (__bridge_retained void *)[onUploadComplete copy];
        Texture::PixelBufferDescriptor desc(
            copy,
            byteSize,
            Texture::Format::RGBA,
            Texture::Type::UBYTE,
            lpFreeHeapBufferWithCompletion,
            retainedBlock
        );
        native->setImage(*_engine, 0, std::move(desc));
    } else {
        Texture::PixelBufferDescriptor desc(
            copy,
            byteSize,
            Texture::Format::RGBA,
            Texture::Type::UBYTE,
            lpFreeHeapBuffer
        );
        native->setImage(*_engine, 0, std::move(desc));
    }
    if (generateMipmaps && levels > 1) {
        native->generateMipmaps(*_engine);
    }

    LPFilamentTexture *wrapper = [[LPFilamentTexture alloc] init];
    wrapper.native = native;
    wrapper.width = width;
    wrapper.height = height;
    wrapper.levels = levels;
    wrapper.cubemap = NO;
    wrapper.estimatedBytes = static_cast<NSUInteger>(width) * static_cast<NSUInteger>(height) * 4;
    self.estimatedGpuBytes += wrapper.estimatedBytes;
    return wrapper;
}

- (nullable LPFilamentTexture *)create2DCompressedTextureWithWidth:(uint32_t)width height:(uint32_t)height internalFormatName:(NSString *)internalFormatName mipLevels:(NSArray<NSData *> *)mipLevels onUploadComplete:(void (^ _Nullable)(void))onUploadComplete {
    if (!_engine || _destroyed || width == 0 || height == 0 || mipLevels.count == 0 || mipLevels.count > 16) {
        return nil;
    }
    Texture::InternalFormat internalFormat;
    Texture::CompressedType compressedType;
    if ([internalFormatName isEqualToString:@"RGBA_ASTC_4x4"]) {
        internalFormat = Texture::InternalFormat::RGBA_ASTC_4x4;
        compressedType = Texture::CompressedType::RGBA_ASTC_4x4;
    } else if ([internalFormatName isEqualToString:@"ETC2_EAC_RGBA8"]) {
        internalFormat = Texture::InternalFormat::ETC2_EAC_RGBA8;
        compressedType = Texture::CompressedType::ETC2_EAC_RGBA8;
    } else if ([internalFormatName isEqualToString:@"ETC2_RGB8"]) {
        internalFormat = Texture::InternalFormat::ETC2_RGB8;
        compressedType = Texture::CompressedType::ETC2_RGB8;
    } else {
        return nil;
    }
    if (!Texture::isTextureFormatSupported(*_engine, internalFormat)) {
        return nil;
    }

    const uint8_t levels = static_cast<uint8_t>(mipLevels.count);
    Texture *native = Texture::Builder()
        .width(width)
        .height(height)
        .levels(levels)
        .sampler(Texture::Sampler::SAMPLER_2D)
        .format(internalFormat)
        .usage(Texture::Usage::DEFAULT)
        .build(*_engine);
    if (!native) {
        return nil;
    }

    NSUInteger totalBytes = 0;
    for (uint8_t level = 0; level < levels; ++level) {
        NSData *levelData = mipLevels[level];
        size_t byteSize = 0;
        void *copy = lpCopyDataToHeap(levelData, &byteSize);
        if (!copy) {
            _engine->destroy(native);
            return nil;
        }
        totalBytes += static_cast<NSUInteger>(byteSize);
        const BOOL isLastLevel = (level + 1 == levels);
        if (isLastLevel && onUploadComplete) {
            void *retainedBlock = (__bridge_retained void *)[onUploadComplete copy];
            Texture::PixelBufferDescriptor desc(
                copy,
                byteSize,
                compressedType,
                static_cast<uint32_t>(byteSize),
                lpFreeHeapBufferWithCompletion,
                retainedBlock
            );
            native->setImage(*_engine, level, std::move(desc));
        } else {
            Texture::PixelBufferDescriptor desc(
                copy,
                byteSize,
                compressedType,
                static_cast<uint32_t>(byteSize),
                lpFreeHeapBuffer
            );
            native->setImage(*_engine, level, std::move(desc));
        }
    }

    LPFilamentTexture *wrapper = [[LPFilamentTexture alloc] init];
    wrapper.native = native;
    wrapper.width = width;
    wrapper.height = height;
    wrapper.levels = levels;
    wrapper.cubemap = NO;
    wrapper.estimatedBytes = totalBytes;
    self.estimatedGpuBytes += totalBytes;
    return wrapper;
}

- (void)update2DRGBA8Texture:(LPFilamentTexture *)texture width:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps {
    if (!_engine || _destroyed || !texture.native || width == 0 || height == 0 || rgbaBytes.length == 0) {
        return;
    }
    size_t byteSize = 0;
    void *copy = lpCopyDataToHeap(rgbaBytes, &byteSize);
    if (!copy) {
        return;
    }
    Texture::PixelBufferDescriptor desc(
        copy,
        byteSize,
        Texture::Format::RGBA,
        Texture::Type::UBYTE,
        lpFreeHeapBuffer
    );
    texture.native->setImage(*_engine, 0, std::move(desc));
    if (generateMipmaps && texture.levels > 1) {
        texture.native->generateMipmaps(*_engine);
    }
}

- (nullable LPFilamentTexture *)create2DArrayRGBA8TextureWithWidth:(uint32_t)width height:(uint32_t)height layers:(uint32_t)layers generateMipmaps:(BOOL)generateMipmaps {
    if (!_engine || _destroyed || width == 0 || height == 0 || layers == 0) {
        return nil;
    }
    uint8_t levels = 1;
    if (generateMipmaps) {
        uint32_t maxDim = width > height ? width : height;
        while (maxDim > 1) {
            maxDim >>= 1;
            levels++;
        }
    }
    Texture *native = Texture::Builder()
        .width(width)
        .height(height)
        .depth(layers)
        .levels(levels)
        .sampler(Texture::Sampler::SAMPLER_2D_ARRAY)
        .format(Texture::InternalFormat::RGBA8)
        .usage(Texture::Usage::DEFAULT)
        .build(*_engine);
    if (!native) {
        return nil;
    }

    LPFilamentTexture *wrapper = [[LPFilamentTexture alloc] init];
    wrapper.native = native;
    wrapper.width = width;
    wrapper.height = height;
    wrapper.levels = levels;
    wrapper.cubemap = NO;
    wrapper.estimatedBytes = static_cast<NSUInteger>(width) * static_cast<NSUInteger>(height) * static_cast<NSUInteger>(layers) * 4;
    self.estimatedGpuBytes += wrapper.estimatedBytes;
    return wrapper;
}

- (void)upload2DArrayLayer:(uint32_t)layer width:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps toTexture:(LPFilamentTexture *)texture {
    if (!_engine || _destroyed || !texture.native || width == 0 || height == 0 || rgbaBytes.length == 0) {
        return;
    }
    size_t byteSize = 0;
    void *copy = lpCopyDataToHeap(rgbaBytes, &byteSize);
    if (!copy) {
        return;
    }
    Texture::PixelBufferDescriptor desc(
        copy,
        byteSize,
        Texture::Format::RGBA,
        Texture::Type::UBYTE,
        lpFreeHeapBuffer
    );
    texture.native->setImage(*_engine, 0, 0, 0, layer, width, height, 1, std::move(desc));
    if (generateMipmaps && texture.levels > 1) {
        texture.native->generateMipmaps(*_engine);
    }
}

- (nullable LPFilamentTexture *)createCubemapR11G11B10FWithSize:(uint32_t)size levels:(uint8_t)levels {
    if (!_engine || _destroyed || size == 0 || levels == 0) {
        return nil;
    }
    Texture *native = Texture::Builder()
        .width(size)
        .height(size)
        .levels(levels)
        .sampler(Texture::Sampler::SAMPLER_CUBEMAP)
        .format(Texture::InternalFormat::R11F_G11F_B10F)
        .usage(Texture::Usage::DEFAULT)
        .build(*_engine);
    if (!native) {
        return nil;
    }
    LPFilamentTexture *wrapper = [[LPFilamentTexture alloc] init];
    wrapper.native = native;
    wrapper.width = size;
    wrapper.height = size;
    wrapper.levels = levels;
    wrapper.cubemap = YES;
    wrapper.estimatedBytes = static_cast<NSUInteger>(size) * static_cast<NSUInteger>(size) * 4 * 6;
    self.estimatedGpuBytes += wrapper.estimatedBytes;
    return wrapper;
}

- (void)uploadCubemapFace:(uint32_t)face level:(uint32_t)level width:(uint32_t)width height:(uint32_t)height packedWords:(NSData *)packedWords toTexture:(LPFilamentTexture *)texture {
    if (!_engine || _destroyed || !texture.native || face >= 6 || packedWords.length == 0) {
        return;
    }
    size_t byteSize = 0;
    void *copy = lpCopyDataToHeap(packedWords, &byteSize);
    if (!copy) {
        return;
    }
    Texture::PixelBufferDescriptor desc(
        copy,
        byteSize,
        Texture::Format::RGB,
        Texture::Type::UINT_10F_11F_11F_REV,
        lpFreeHeapBuffer
    );
    // Filament v1.81.0 per-face cubemap upload: 9-arg setImage with zoffset = face, depth = 1.
    texture.native->setImage(*_engine, level, 0, 0, face, width, height, 1, std::move(desc));
}

- (nullable LPFilamentTexture *)createSolidWhiteCubemap {
    if (!_engine || _destroyed) {
        return nil;
    }
    Texture *native = Texture::Builder()
        .width(1)
        .height(1)
        .levels(1)
        .sampler(Texture::Sampler::SAMPLER_CUBEMAP)
        .format(Texture::InternalFormat::RGBA8)
        .usage(Texture::Usage::DEFAULT)
        .build(*_engine);
    if (!native) {
        return nil;
    }
    const uint8_t white[4] = {255, 255, 255, 255};
    for (uint32_t face = 0; face < 6; ++face) {
        void *copy = std::malloc(4);
        if (!copy) {
            continue;
        }
        std::memcpy(copy, white, 4);
        Texture::PixelBufferDescriptor desc(
            copy,
            4,
            Texture::Format::RGBA,
            Texture::Type::UBYTE,
            lpFreeHeapBuffer
        );
        native->setImage(*_engine, 0, 0, 0, face, 1, 1, 1, std::move(desc));
    }
    LPFilamentTexture *wrapper = [[LPFilamentTexture alloc] init];
    wrapper.native = native;
    wrapper.width = 1;
    wrapper.height = 1;
    wrapper.levels = 1;
    wrapper.cubemap = YES;
    wrapper.estimatedBytes = 24;
    self.estimatedGpuBytes += wrapper.estimatedBytes;
    return wrapper;
}

- (void)destroyTexture:(LPFilamentTexture *)texture {
    if (!_engine || _destroyed || !texture.native) {
        texture.native = nullptr;
        return;
    }
    if (self.estimatedGpuBytes >= texture.estimatedBytes) {
        self.estimatedGpuBytes -= texture.estimatedBytes;
    }
    _engine->destroy(texture.native);
    texture.native = nullptr;
    texture.externalMetalTexture = nil;
}

- (nullable LPFilamentRenderTarget *)createOffscreenRenderTargetWithWidth:(uint32_t)width height:(uint32_t)height {
    if (!_engine || _destroyed || width == 0 || height == 0) {
        return nil;
    }
    Texture *colorNative = Texture::Builder()
        .width(width)
        .height(height)
        .levels(1)
        .sampler(Texture::Sampler::SAMPLER_2D)
        .format(Texture::InternalFormat::RGBA8)
        .usage(Texture::Usage::COLOR_ATTACHMENT | Texture::Usage::SAMPLEABLE | Texture::Usage::BLIT_SRC)
        .build(*_engine);
    if (!colorNative) {
        return nil;
    }

    Texture *depthNative = Texture::Builder()
        .width(width)
        .height(height)
        .levels(1)
        .sampler(Texture::Sampler::SAMPLER_2D)
        .format(Texture::InternalFormat::DEPTH24)
        .usage(Texture::Usage::DEPTH_ATTACHMENT | Texture::Usage::SAMPLEABLE)
        .build(*_engine);
    if (!depthNative) {
        _engine->destroy(colorNative);
        return nil;
    }

    RenderTarget *rtNative = RenderTarget::Builder()
        .texture(RenderTarget::AttachmentPoint::COLOR, colorNative)
        .texture(RenderTarget::AttachmentPoint::DEPTH, depthNative)
        .build(*_engine);
    if (!rtNative) {
        _engine->destroy(colorNative);
        _engine->destroy(depthNative);
        return nil;
    }

    LPFilamentTexture *colorTex = [[LPFilamentTexture alloc] init];
    colorTex.native = colorNative;
    colorTex.width = width;
    colorTex.height = height;
    colorTex.levels = 1;
    colorTex.cubemap = NO;
    colorTex.estimatedBytes = static_cast<NSUInteger>(width) * static_cast<NSUInteger>(height) * 4;

    LPFilamentTexture *depthTex = [[LPFilamentTexture alloc] init];
    depthTex.native = depthNative;
    depthTex.width = width;
    depthTex.height = height;
    depthTex.levels = 1;
    depthTex.cubemap = NO;
    depthTex.estimatedBytes = static_cast<NSUInteger>(width) * static_cast<NSUInteger>(height) * 4;

    self.estimatedGpuBytes += colorTex.estimatedBytes + depthTex.estimatedBytes;

    LPFilamentRenderTarget *wrapper = [[LPFilamentRenderTarget alloc] init];
    wrapper.native = rtNative;
    wrapper.colorTexture = colorTex;
    wrapper.depthTexture = depthTex;
    wrapper.width = width;
    wrapper.height = height;
    return wrapper;
}

- (nullable LPFilamentRenderTarget *)createRenderTargetWithExternalMetalTexture:(id<MTLTexture>)metalTexture
                                                                          width:(uint32_t)width
                                                                         height:(uint32_t)height {
    if (!_engine || _destroyed || !metalTexture || width == 0 || height == 0) {
        return nil;
    }

    Texture *colorNative = Texture::Builder()
        .width(width)
        .height(height)
        .levels(1)
        .sampler(Texture::Sampler::SAMPLER_2D)
        .format(Texture::InternalFormat::RGBA8)
        .usage(Texture::Usage::COLOR_ATTACHMENT | Texture::Usage::SAMPLEABLE)
        .import(reinterpret_cast<intptr_t>((__bridge void *)metalTexture))
        .build(*_engine);
    if (!colorNative) {
        return nil;
    }

    Texture *depthNative = Texture::Builder()
        .width(width)
        .height(height)
        .levels(1)
        .sampler(Texture::Sampler::SAMPLER_2D)
        .format(Texture::InternalFormat::DEPTH24)
        .usage(Texture::Usage::DEPTH_ATTACHMENT)
        .build(*_engine);
    if (!depthNative) {
        _engine->destroy(colorNative);
        return nil;
    }

    RenderTarget *rtNative = RenderTarget::Builder()
        .texture(RenderTarget::AttachmentPoint::COLOR, colorNative)
        .texture(RenderTarget::AttachmentPoint::DEPTH, depthNative)
        .build(*_engine);
    if (!rtNative) {
        _engine->destroy(colorNative);
        _engine->destroy(depthNative);
        return nil;
    }

    LPFilamentTexture *colorTex = [[LPFilamentTexture alloc] init];
    colorTex.native = colorNative;
    colorTex.width = width;
    colorTex.height = height;
    colorTex.levels = 1;
    colorTex.cubemap = NO;
    colorTex.estimatedBytes = static_cast<NSUInteger>(width) * static_cast<NSUInteger>(height) * 4;
    colorTex.externalMetalTexture = metalTexture;

    LPFilamentTexture *depthTex = [[LPFilamentTexture alloc] init];
    depthTex.native = depthNative;
    depthTex.width = width;
    depthTex.height = height;
    depthTex.levels = 1;
    depthTex.cubemap = NO;
    depthTex.estimatedBytes = static_cast<NSUInteger>(width) * static_cast<NSUInteger>(height) * 4;

    self.estimatedGpuBytes += colorTex.estimatedBytes + depthTex.estimatedBytes;

    LPFilamentRenderTarget *wrapper = [[LPFilamentRenderTarget alloc] init];
    wrapper.native = rtNative;
    wrapper.colorTexture = colorTex;
    wrapper.depthTexture = depthTex;
    wrapper.width = width;
    wrapper.height = height;
    return wrapper;
}

- (void)destroyRenderTarget:(LPFilamentRenderTarget *)renderTarget {
    if (!_engine || _destroyed) {
        renderTarget.native = nullptr;
        return;
    }
    if (renderTarget.native) {
        _engine->destroy(renderTarget.native);
        renderTarget.native = nullptr;
    }
    if (renderTarget.colorTexture) {
        [self destroyTexture:renderTarget.colorTexture];
    }
    if (renderTarget.depthTexture) {
        [self destroyTexture:renderTarget.depthTexture];
    }
}

// MARK: Skybox & IndirectLight

- (nullable LPFilamentSkybox *)createCubemapSkyboxWithTexture:(LPFilamentTexture *)cubemapTexture showSun:(BOOL)showSun {
    if (!_engine || _destroyed || !cubemapTexture.native) {
        return nil;
    }
    Skybox *native = Skybox::Builder()
        .environment(cubemapTexture.native)
        .showSun(showSun == YES)
        .build(*_engine);
    if (!native) {
        return nil;
    }
    LPFilamentSkybox *wrapper = [[LPFilamentSkybox alloc] init];
    wrapper.native = native;
    return wrapper;
}

- (nullable LPFilamentSkybox *)createFlatColorSkyboxR:(float)r g:(float)g b:(float)b a:(float)a {
    if (!_engine || _destroyed) {
        return nil;
    }
    Skybox *native = Skybox::Builder()
        .color(float4{r, g, b, a})
        .build(*_engine);
    if (!native) {
        return nil;
    }
    LPFilamentSkybox *wrapper = [[LPFilamentSkybox alloc] init];
    wrapper.native = native;
    return wrapper;
}

- (void)destroySkybox:(LPFilamentSkybox *)skybox {
    if (!_engine || _destroyed || !skybox.native) {
        skybox.native = nullptr;
        return;
    }
    _engine->destroy(skybox.native);
    skybox.native = nullptr;
}

- (nullable LPFilamentIndirectLight *)createIndirectLightWithReflections:(nullable LPFilamentTexture *)reflectionsCubemap irradianceBands:(const float *)shFloat3x9 intensity:(float)intensity {
    if (!_engine || _destroyed) {
        return nil;
    }
    float3 bands[9];
    for (int i = 0; i < 9; ++i) {
        bands[i] = float3{shFloat3x9[i * 3 + 0], shFloat3x9[i * 3 + 1], shFloat3x9[i * 3 + 2]};
    }
    IndirectLight::Builder builder;
    if (reflectionsCubemap && reflectionsCubemap.native) {
        builder.reflections(reflectionsCubemap.native);
    }
    builder.irradiance(3, bands);
    builder.intensity(intensity);
    IndirectLight *native = builder.build(*_engine);
    if (!native) {
        return nil;
    }
    LPFilamentIndirectLight *wrapper = [[LPFilamentIndirectLight alloc] init];
    wrapper.native = native;
    return wrapper;
}

- (void)destroyIndirectLight:(LPFilamentIndirectLight *)indirectLight {
    if (!_engine || _destroyed || !indirectLight.native) {
        indirectLight.native = nullptr;
        return;
    }
    _engine->destroy(indirectLight.native);
    indirectLight.native = nullptr;
}

// MARK: LightManager

- (void)buildSunLightOnEntity:(LPFilamentEntity *)entity
                    direction:(simd_float3)direction
                        color:(simd_float3)color
                    intensity:(float)intensity
                  castShadows:(BOOL)castShadows
                shadowMapSize:(uint32_t)shadowMapSize
               shadowCascades:(uint8_t)shadowCascades
                 split0:(float)split0
                 split1:(float)split1
                 split2:(float)split2 {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    LightManager::ShadowOptions shadowOpts;
    shadowOpts.mapSize = shadowMapSize;
    shadowOpts.shadowCascades = shadowCascades;
    shadowOpts.cascadeSplitPositions[0] = split0;
    shadowOpts.cascadeSplitPositions[1] = split1;
    shadowOpts.cascadeSplitPositions[2] = split2;

    LightManager::Builder(LightManager::Type::DIRECTIONAL)
        .color(LinearColor{color.x, color.y, color.z})
        .intensity(intensity)
        .direction(float3{direction.x, direction.y, direction.z})
        .castShadows(castShadows == YES)
        .shadowOptions(shadowOpts)
        .build(*_engine, entity.native);
}

- (void)buildPunctualLightOnEntity:(LPFilamentEntity *)entity
                              type:(LPFilamentLightType)type
                          position:(simd_float3)position
                         direction:(simd_float3)direction
                             color:(simd_float3)color
                         intensity:(float)intensity
                           falloff:(float)falloff
                         innerCone:(float)innerCone
                         outerCone:(float)outerCone
                       castShadows:(BOOL)castShadows {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    LightManager::Type lmType = LightManager::Type::POINT;
    switch (type) {
        case LPFilamentLightTypeSun: lmType = LightManager::Type::SUN; break;
        case LPFilamentLightTypeDirectional: lmType = LightManager::Type::DIRECTIONAL; break;
        case LPFilamentLightTypePoint: lmType = LightManager::Type::POINT; break;
        case LPFilamentLightTypeFocusedSpot: lmType = LightManager::Type::FOCUSED_SPOT; break;
        case LPFilamentLightTypeSpot: lmType = LightManager::Type::SPOT; break;
    }

    LightManager::Builder builder(lmType);
    builder.color(LinearColor{color.x, color.y, color.z})
           .intensity(intensity)
           .position(float3{position.x, position.y, position.z})
           .direction(float3{direction.x, direction.y, direction.z})
           .falloff(falloff)
           .castShadows(castShadows == YES);

    if (lmType == LightManager::Type::SPOT || lmType == LightManager::Type::FOCUSED_SPOT) {
        builder.spotLightCone(innerCone, outerCone);
    }
    builder.build(*_engine, entity.native);
}

- (void)updateLightIntensity:(float)intensity direction:(simd_float3)direction color:(simd_float3)color onEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    auto &lm = _engine->getLightManager();
    auto inst = lm.getInstance(entity.native);
    if (!inst) {
        return;
    }
    lm.setIntensity(inst, intensity);
    lm.setDirection(inst, float3{direction.x, direction.y, direction.z});
    lm.setColor(inst, LinearColor{color.x, color.y, color.z});
}

- (void)destroyLightComponentOnEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    _engine->getLightManager().destroy(entity.native);
}

// MARK: Geometry, RenderableManager & Skinning

- (nullable LPFilamentVertexBuffer *)createRigidVertexBufferWithData:(NSData *)vertexData vertexCount:(uint32_t)vertexCount {
    if (!_engine || _destroyed || vertexCount == 0 || vertexData.length == 0) {
        return nil;
    }
    constexpr uint8_t kStride = 36; // float3 pos (12) + float4 tangent (16) + float2 uv0 (8)
    VertexBuffer *native = VertexBuffer::Builder()
        .vertexCount(vertexCount)
        .bufferCount(1)
        .attribute(VertexAttribute::POSITION, 0, VertexBuffer::AttributeType::FLOAT3, 0, kStride)
        .attribute(VertexAttribute::TANGENTS, 0, VertexBuffer::AttributeType::FLOAT4, 12, kStride)
        .attribute(VertexAttribute::UV0, 0, VertexBuffer::AttributeType::FLOAT2, 28, kStride)
        .build(*_engine);
    if (!native) {
        return nil;
    }

    size_t byteSize = 0;
    void *copy = lpCopyDataToHeap(vertexData, &byteSize);
    if (!copy) {
        _engine->destroy(native);
        return nil;
    }
    native->setBufferAt(*_engine, 0, VertexBuffer::BufferDescriptor(copy, byteSize, lpFreeHeapBuffer));

    LPFilamentVertexBuffer *wrapper = [[LPFilamentVertexBuffer alloc] init];
    wrapper.native = native;
    wrapper.vertexCount = vertexCount;
    wrapper.estimatedBytes = static_cast<NSUInteger>(byteSize);
    self.estimatedGpuBytes += wrapper.estimatedBytes;
    return wrapper;
}

- (void)updateRigidVertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer withData:(NSData *)vertexData {
    if (!_engine || _destroyed || !vertexBuffer.native || vertexData.length == 0) {
        return;
    }
    size_t byteSize = 0;
    void *copy = lpCopyDataToHeap(vertexData, &byteSize);
    if (!copy) {
        return;
    }
    vertexBuffer.native->setBufferAt(*_engine, 0, VertexBuffer::BufferDescriptor(copy, byteSize, lpFreeHeapBuffer));
}

- (nullable LPFilamentVertexBuffer *)createSkinnedVertexBufferWithData:(NSData *)vertexData vertexCount:(uint32_t)vertexCount {
    if (!_engine || _destroyed || vertexCount == 0 || vertexData.length == 0) {
        return nil;
    }
    // float3 pos (12) + float4 tangent (16) + float2 uv0 (8) + ubyte4 joints (4) + float4 weights (16) = 56 bytes
    constexpr uint8_t kStride = 56;
    VertexBuffer *native = VertexBuffer::Builder()
        .vertexCount(vertexCount)
        .bufferCount(1)
        .attribute(VertexAttribute::POSITION, 0, VertexBuffer::AttributeType::FLOAT3, 0, kStride)
        .attribute(VertexAttribute::TANGENTS, 0, VertexBuffer::AttributeType::FLOAT4, 12, kStride)
        .attribute(VertexAttribute::UV0, 0, VertexBuffer::AttributeType::FLOAT2, 28, kStride)
        .attribute(VertexAttribute::BONE_INDICES, 0, VertexBuffer::AttributeType::UBYTE4, 36, kStride)
        .attribute(VertexAttribute::BONE_WEIGHTS, 0, VertexBuffer::AttributeType::FLOAT4, 40, kStride)
        .build(*_engine);
    if (!native) {
        return nil;
    }

    size_t byteSize = 0;
    void *copy = lpCopyDataToHeap(vertexData, &byteSize);
    if (!copy) {
        _engine->destroy(native);
        return nil;
    }
    native->setBufferAt(*_engine, 0, VertexBuffer::BufferDescriptor(copy, byteSize, lpFreeHeapBuffer));

    LPFilamentVertexBuffer *wrapper = [[LPFilamentVertexBuffer alloc] init];
    wrapper.native = native;
    wrapper.vertexCount = vertexCount;
    wrapper.estimatedBytes = static_cast<NSUInteger>(byteSize);
    self.estimatedGpuBytes += wrapper.estimatedBytes;
    return wrapper;
}

- (nullable LPFilamentVertexBuffer *)createParticleVertexBufferWithVertexCount:(uint32_t)vertexCount {
    if (!_engine || _destroyed || vertexCount == 0) {
        return nil;
    }
    // float3 pos (12) + unnormalized half4 linear HDR color (8) + float2 uv0 (8) = 28 bytes
    constexpr uint8_t kStride = 28;
    VertexBuffer *native = VertexBuffer::Builder()
        .vertexCount(vertexCount)
        .bufferCount(1)
        .attribute(VertexAttribute::POSITION, 0, VertexBuffer::AttributeType::FLOAT3, 0, kStride)
        .attribute(VertexAttribute::COLOR, 0, VertexBuffer::AttributeType::HALF4, 12, kStride)
        .attribute(VertexAttribute::UV0, 0, VertexBuffer::AttributeType::FLOAT2, 20, kStride)
        .build(*_engine);
    if (!native) {
        return nil;
    }

    LPFilamentVertexBuffer *wrapper = [[LPFilamentVertexBuffer alloc] init];
    wrapper.native = native;
    wrapper.vertexCount = vertexCount;
    wrapper.estimatedBytes = static_cast<NSUInteger>(vertexCount) * kStride;
    self.estimatedGpuBytes += wrapper.estimatedBytes;
    return wrapper;
}

- (void)updateParticleVertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer withData:(NSData *)vertexData {
    if (!_engine || _destroyed || !vertexBuffer.native || vertexData.length == 0) {
        return;
    }
    size_t byteSize = 0;
    void *copy = lpCopyDataToHeap(vertexData, &byteSize);
    if (!copy) {
        return;
    }
    vertexBuffer.native->setBufferAt(*_engine, 0, VertexBuffer::BufferDescriptor(copy, byteSize, lpFreeHeapBuffer));
}

- (void)destroyVertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer {
    if (!_engine || _destroyed || !vertexBuffer.native) {
        vertexBuffer.native = nullptr;
        return;
    }
    if (self.estimatedGpuBytes >= vertexBuffer.estimatedBytes) {
        self.estimatedGpuBytes -= vertexBuffer.estimatedBytes;
    }
    _engine->destroy(vertexBuffer.native);
    vertexBuffer.native = nullptr;
}

- (nullable LPFilamentIndexBuffer *)createIndexBufferWithUInt16Data:(NSData *)indexData indexCount:(uint32_t)indexCount {
    if (!_engine || _destroyed || indexCount == 0 || indexData.length == 0) {
        return nil;
    }
    IndexBuffer *native = IndexBuffer::Builder()
        .indexCount(indexCount)
        .bufferType(IndexBuffer::IndexType::USHORT)
        .build(*_engine);
    if (!native) {
        return nil;
    }

    size_t byteSize = 0;
    void *copy = lpCopyDataToHeap(indexData, &byteSize);
    if (!copy) {
        _engine->destroy(native);
        return nil;
    }
    native->setBuffer(*_engine, IndexBuffer::BufferDescriptor(copy, byteSize, lpFreeHeapBuffer));

    LPFilamentIndexBuffer *wrapper = [[LPFilamentIndexBuffer alloc] init];
    wrapper.native = native;
    wrapper.indexCount = indexCount;
    wrapper.estimatedBytes = static_cast<NSUInteger>(byteSize);
    self.estimatedGpuBytes += wrapper.estimatedBytes;
    return wrapper;
}

- (void)destroyIndexBuffer:(LPFilamentIndexBuffer *)indexBuffer {
    if (!_engine || _destroyed || !indexBuffer.native) {
        indexBuffer.native = nullptr;
        return;
    }
    if (self.estimatedGpuBytes >= indexBuffer.estimatedBytes) {
        self.estimatedGpuBytes -= indexBuffer.estimatedBytes;
    }
    _engine->destroy(indexBuffer.native);
    indexBuffer.native = nullptr;
}

- (nullable LPFilamentInstanceBuffer *)createInstanceBufferWithCapacity:(uint32_t)instanceCount
                                                        localTransforms:(const simd_float4x4 *)localTransforms {
    if (!_engine || _destroyed || instanceCount == 0 || !localTransforms) {
        return nil;
    }
    std::vector<mat4f> mats(static_cast<size_t>(instanceCount));
    for (uint32_t i = 0; i < instanceCount; ++i) {
        const simd_float4x4 &m = localTransforms[i];
        mats[i] = mat4f(
            float4{m.columns[0].x, m.columns[0].y, m.columns[0].z, m.columns[0].w},
            float4{m.columns[1].x, m.columns[1].y, m.columns[1].z, m.columns[1].w},
            float4{m.columns[2].x, m.columns[2].y, m.columns[2].z, m.columns[2].w},
            float4{m.columns[3].x, m.columns[3].y, m.columns[3].z, m.columns[3].w}
        );
    }
    InstanceBuffer *native = InstanceBuffer::Builder(static_cast<size_t>(instanceCount))
        .localTransforms(mats.data())
        .build(*_engine);
    if (!native) {
        return nil;
    }
    LPFilamentInstanceBuffer *wrapper = [[LPFilamentInstanceBuffer alloc] init];
    wrapper.native = native;
    wrapper.instanceCount = instanceCount;
    wrapper.estimatedBytes = static_cast<NSUInteger>(instanceCount) * sizeof(mat4f);
    self.estimatedGpuBytes += wrapper.estimatedBytes;
    return wrapper;
}

- (void)updateInstanceBuffer:(LPFilamentInstanceBuffer *)instanceBuffer
             localTransforms:(const simd_float4x4 *)localTransforms
                       count:(uint32_t)instanceCount {
    if (!_engine || _destroyed || !instanceBuffer.native || !localTransforms || instanceCount == 0) {
        return;
    }
    const uint32_t clamped = std::min(instanceCount, instanceBuffer.instanceCount);
    std::vector<mat4f> mats(static_cast<size_t>(clamped));
    for (uint32_t i = 0; i < clamped; ++i) {
        const simd_float4x4 &m = localTransforms[i];
        mats[i] = mat4f(
            float4{m.columns[0].x, m.columns[0].y, m.columns[0].z, m.columns[0].w},
            float4{m.columns[1].x, m.columns[1].y, m.columns[1].z, m.columns[1].w},
            float4{m.columns[2].x, m.columns[2].y, m.columns[2].z, m.columns[2].w},
            float4{m.columns[3].x, m.columns[3].y, m.columns[3].z, m.columns[3].w}
        );
    }
    instanceBuffer.native->setLocalTransforms(mats.data(), static_cast<size_t>(clamped), 0);
}

- (void)destroyInstanceBuffer:(LPFilamentInstanceBuffer *)instanceBuffer {
    if (!_engine || _destroyed || !instanceBuffer.native) {
        instanceBuffer.native = nullptr;
        return;
    }
    if (self.estimatedGpuBytes >= instanceBuffer.estimatedBytes) {
        self.estimatedGpuBytes -= instanceBuffer.estimatedBytes;
    }
    _engine->destroy(instanceBuffer.native);
    instanceBuffer.native = nullptr;
}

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
                          receiveShadows:(BOOL)receiveShadows {
    if (!_engine || _destroyed || entity.native.isNull() || !vertexBuffer.native || !indexBuffer.native || !materialInstance.native || !instanceBuffer.native || instanceCount == 0) {
        return;
    }
    float3 center = float3{
        (boundsMin.x + boundsMax.x) * 0.5f,
        (boundsMin.y + boundsMax.y) * 0.5f,
        (boundsMin.z + boundsMax.z) * 0.5f
    };
    float3 halfExtent = float3{
        (boundsMax.x - boundsMin.x) * 0.5f,
        (boundsMax.y - boundsMin.y) * 0.5f,
        (boundsMax.z - boundsMin.z) * 0.5f
    };

    RenderableManager::Builder builder(1);
    builder.boundingBox(Box{center, halfExtent})
           .material(0, materialInstance.native)
           .geometry(0, RenderableManager::PrimitiveType::TRIANGLES, vertexBuffer.native, indexBuffer.native, 0, indexBuffer.indexCount)
           .instances(static_cast<size_t>(instanceCount), instanceBuffer.native)
           .layerMask(layerMaskSelect, layerMaskValues)
           .culling(culling == YES)
           .castShadows(castShadows == YES)
           .receiveShadows(receiveShadows == YES);

    builder.build(*_engine, entity.native);
}

- (void)setReceiveShadows:(BOOL)receiveShadows onEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    auto &rm = _engine->getRenderableManager();
    auto inst = rm.getInstance(entity.native);
    if (inst) {
        rm.setReceiveShadows(inst, receiveShadows == YES);
    }
}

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
                      boneCount:(NSUInteger)boneCount {
    if (!_engine || _destroyed || entity.native.isNull() || !vertexBuffer.native || !indexBuffer.native || !materialInstance.native) {
        return;
    }
    float3 center = float3{
        (boundsMin.x + boundsMax.x) * 0.5f,
        (boundsMin.y + boundsMax.y) * 0.5f,
        (boundsMin.z + boundsMax.z) * 0.5f
    };
    float3 halfExtent = float3{
        (boundsMax.x - boundsMin.x) * 0.5f,
        (boundsMax.y - boundsMin.y) * 0.5f,
        (boundsMax.z - boundsMin.z) * 0.5f
    };

    RenderableManager::Builder builder(1);
    builder.boundingBox(Box{center, halfExtent})
           .material(0, materialInstance.native)
           .geometry(0, RenderableManager::PrimitiveType::TRIANGLES, vertexBuffer.native, indexBuffer.native, 0, indexBuffer.indexCount)
           .layerMask(layerMaskSelect, layerMaskValues)
           .culling(culling == YES)
           .castShadows(castShadows == YES)
           .receiveShadows(receiveShadows == YES);

    if (boneCount > 0) {
        builder.skinning(static_cast<size_t>(boneCount));
    }

    builder.build(*_engine, entity.native);
}

- (void)setMaterialInstance:(LPFilamentMaterialInstance *)materialInstance atPrimitiveIndex:(NSUInteger)primitiveIndex onEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull() || !materialInstance.native) {
        return;
    }
    auto &rm = _engine->getRenderableManager();
    auto inst = rm.getInstance(entity.native);
    if (inst) {
        rm.setMaterialInstanceAt(inst, static_cast<size_t>(primitiveIndex), materialInstance.native);
    }
}

- (void)setGeometryIndexCount:(uint32_t)indexCount
                     onEntity:(LPFilamentEntity *)entity
                 vertexBuffer:(LPFilamentVertexBuffer *)vertexBuffer
                  indexBuffer:(LPFilamentIndexBuffer *)indexBuffer {
    if (!_engine || _destroyed || entity.native.isNull() || !vertexBuffer.native || !indexBuffer.native) {
        return;
    }
    auto &rm = _engine->getRenderableManager();
    auto inst = rm.getInstance(entity.native);
    if (inst) {
        rm.setGeometryAt(
            inst,
            0,
            RenderableManager::PrimitiveType::TRIANGLES,
            vertexBuffer.native,
            indexBuffer.native,
            0,
            static_cast<size_t>(indexCount)
        );
    }
}

- (void)setBonesWithColumnMajorMatrices:(const float *)matrices16 count:(NSUInteger)boneCount onEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull() || !matrices16 || boneCount == 0) {
        return;
    }
    auto &rm = _engine->getRenderableManager();
    auto inst = rm.getInstance(entity.native);
    if (!inst) {
        return;
    }
    const size_t count = static_cast<size_t>(boneCount);
    constexpr size_t kStackBoneCapacity = 64;
    mat4f stackMats[kStackBoneCapacity];
    mat4f *dst = stackMats;
    if (count > kStackBoneCapacity) {
        _boneScratchBuffer.resize(count);
        dst = _boneScratchBuffer.data();
    }
    for (size_t i = 0; i < count; ++i) {
        const float *m = matrices16 + i * 16;
        dst[i] = mat4f(
            float4{m[0], m[1], m[2], m[3]},
            float4{m[4], m[5], m[6], m[7]},
            float4{m[8], m[9], m[10], m[11]},
            float4{m[12], m[13], m[14], m[15]}
        );
    }
    rm.setBones(inst, dst, count);
}

- (void)setTransformMatrix:(simd_float4x4)matrix onEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    auto &tm = _engine->getTransformManager();
    auto inst = tm.getInstance(entity.native);
    if (!inst) {
        tm.create(entity.native);
        inst = tm.getInstance(entity.native);
    }
    mat4f m(
        float4{matrix.columns[0].x, matrix.columns[0].y, matrix.columns[0].z, matrix.columns[0].w},
        float4{matrix.columns[1].x, matrix.columns[1].y, matrix.columns[1].z, matrix.columns[1].w},
        float4{matrix.columns[2].x, matrix.columns[2].y, matrix.columns[2].z, matrix.columns[2].w},
        float4{matrix.columns[3].x, matrix.columns[3].y, matrix.columns[3].z, matrix.columns[3].w}
    );
    tm.setTransform(inst, m);
}

- (void)setAxisAlignedBoundingBoxMin:(simd_float3)boundsMin max:(simd_float3)boundsMax onEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    auto &rm = _engine->getRenderableManager();
    auto inst = rm.getInstance(entity.native);
    if (inst) {
        Box aabb = Box().set(
            float3{boundsMin.x, boundsMin.y, boundsMin.z},
            float3{boundsMax.x, boundsMax.y, boundsMax.z}
        );
        rm.setAxisAlignedBoundingBox(inst, aabb);
    }
}

- (void)destroyRenderableComponentOnEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    _engine->getRenderableManager().destroy(entity.native);
}

@end

#endif
