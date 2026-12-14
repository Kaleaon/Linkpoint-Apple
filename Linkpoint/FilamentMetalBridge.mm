// Linkpoint for iOS — Objective-C++20 implementation of Filament 1.81.0 Metal bridges.
//
// Combines `FilamentMetalBridge` (used by `FilamentMetalRenderEngine`) and
// `LPFilamentMetalBridge` (used by `FilamentWorldRenderEngine`) against
// Filament v1.81.0 C++20 headers in `Linkpoint/Frameworks/Filament.xcframework`.

#import "FilamentMetalBridge.h"

#if defined(TARGET_OS_IOS) && TARGET_OS_IOS && (!defined(TARGET_OS_VISION) || !TARGET_OS_VISION)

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
#include <filament/Box.h>
#include <filament/Camera.h>
#include <filament/Color.h>
#include <filament/ColorGrading.h>
#include <filament/Engine.h>
#include <filament/IndexBuffer.h>
#include <filament/IndirectLight.h>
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
// MARK: - FilamentMetalBridge (FilamentMetalRenderEngine)
// =============================================================================

static NSErrorDomain const LinkpointFilamentErrorDomain = @"app.linkpoint.filament";

@interface FilamentSwapChainToken ()
@property (nonatomic, assign) SwapChain *swapChain;
@property (nonatomic, strong, nullable) CAMetalLayer *retainedLayer;
@property (nonatomic, assign, readwrite, getter=isHeadless) BOOL headless;
@end

@implementation FilamentSwapChainToken

- (instancetype)initWithSwapChain:(SwapChain *)swapChain
                            layer:(nullable CAMetalLayer *)layer
                         headless:(BOOL)headless {
    self = [super init];
    if (self) {
        _swapChain = swapChain;
        _retainedLayer = layer;
        _headless = headless;
    }
    return self;
}

- (uint64_t)nativeHandle {
    return static_cast<uint64_t>(reinterpret_cast<uintptr_t>(_swapChain));
}

@end

namespace {

struct SimpleVertex {
    float3 position;
    uint32_t color;
};

static uint64_t toHandle(const void *ptr) noexcept {
    return static_cast<uint64_t>(reinterpret_cast<uintptr_t>(ptr));
}

static void releaseMallocBuffer(void *buffer, size_t /*size*/, void * /*user*/) {
    std::free(buffer);
}

} // namespace

@implementation FilamentMetalBridge {
    Engine *_engine;
    Renderer *_renderer;
    Scene *_scene;
    View *_view;
    Camera *_camera;
    utils::Entity _cameraEntity;
    utils::Entity _sunEntity;
    ColorGrading *_linearGrading;
    Texture *_whiteTexture;

    std::unordered_map<std::string, Material *> _materials;
    std::unordered_map<uint64_t, MaterialInstance *> _materialInstances;
    std::unordered_map<uint64_t, Texture *> _textures;
    std::unordered_map<int64_t, utils::Entity> _localLights;

    std::vector<utils::Entity> _sceneRenderables;
    std::vector<VertexBuffer *> _vertexBuffers;
    std::vector<IndexBuffer *> _indexBuffers;

    uint32_t _viewportWidth;
    uint32_t _viewportHeight;
    size_t _estimatedVramBytes;
    BOOL _destroyed;
}

- (nullable instancetype)initWithError:(NSError * _Nullable * _Nullable)error {
    self = [super init];
    if (!self) {
        return nil;
    }

    _engine = Engine::create(Engine::Backend::METAL);
    if (!_engine) {
        if (error) {
            *error = [NSError errorWithDomain:LinkpointFilamentErrorDomain
                                         code:1001
                                     userInfo:@{
                NSLocalizedDescriptionKey: @"Filament Engine::create(Backend::METAL) returned null."
            }];
        }
        return nil;
    }

    _renderer = _engine->createRenderer();
    _scene = _engine->createScene();
    _view = _engine->createView();
    _cameraEntity = utils::EntityManager::get().create();
    _camera = _engine->createCamera(_cameraEntity);

    if (!_renderer || !_scene || !_view || !_camera) {
        [self destroy];
        if (error) {
            *error = [NSError errorWithDomain:LinkpointFilamentErrorDomain
                                         code:1002
                                     userInfo:@{
                NSLocalizedDescriptionKey: @"Failed to create core Filament Renderer, Scene, View, or Camera."
            }];
        }
        return nil;
    }

    // Clear sky-blue backdrop so unpopulated regions still present a clean horizon.
    Renderer::ClearOptions clearOptions{};
    clearOptions.clearColor = {0.16f, 0.28f, 0.44f, 1.0f};
    clearOptions.clear = true;
    clearOptions.discard = true;
    _renderer->setClearOptions(clearOptions);

    _view->setScene(_scene);
    _view->setCamera(_camera);
    _view->setViewport(Viewport(0, 0, 1, 1));

    // Linear tone mapping matches Linkpoint's Glow.swift / FilamentRenderPolicy contract.
    _linearGrading = ColorGrading::Builder()
        .toneMapping(ColorGrading::ToneMapping::LINEAR)
        .build(*_engine);
    if (_linearGrading) {
        _view->setColorGrading(_linearGrading);
    }

    // Create directional sun light entity with safe default 4-split CSM.
    _sunEntity = utils::EntityManager::get().create();
    LightManager::ShadowOptions sunShadowOpts{};
    sunShadowOpts.mapSize = 1024;
    sunShadowOpts.shadowCascades = 4;
    sunShadowOpts.cascadeSplitPositions[0] = 0.125f;
    sunShadowOpts.cascadeSplitPositions[1] = 0.25f;
    sunShadowOpts.cascadeSplitPositions[2] = 0.50f;
    LightManager::Builder(LightManager::Type::SUN)
        .color(Color::toLinear<ACCURATE>(sRGBColor(1.0f, 0.98f, 0.92f)))
        .intensity(90000.0f)
        .direction({-0.45f, -0.35f, -0.82f})
        .castShadows(true)
        .shadowOptions(sunShadowOpts)
        .build(*_engine, _sunEntity);
    _scene->addEntity(_sunEntity);

    // Create 1x1 opaque white fallback texture for FilamentRendererSafetyPolicy rebinds.
    _whiteTexture = Texture::Builder()
        .width(1)
        .height(1)
        .levels(1)
        .sampler(Texture::Sampler::SAMPLER_2D)
        .format(Texture::InternalFormat::RGBA8)
        .build(*_engine);
    if (_whiteTexture) {
        uint8_t *whitePixel = static_cast<uint8_t *>(std::malloc(4));
        if (whitePixel) {
            whitePixel[0] = 255;
            whitePixel[1] = 255;
            whitePixel[2] = 255;
            whitePixel[3] = 255;
            Texture::PixelBufferDescriptor pbd(
                whitePixel, 4,
                Texture::Format::RGBA,
                Texture::Type::UBYTE,
                releaseMallocBuffer
            );
            _whiteTexture->setImage(*_engine, 0, std::move(pbd));
        }
        _estimatedVramBytes += 4;
    }

    _viewportWidth = 1;
    _viewportHeight = 1;
    _destroyed = NO;
    return self;
}

- (void)dealloc {
    [self destroy];
}

- (BOOL)isAlive {
    return !_destroyed && _engine != nullptr;
}

- (NSInteger)drawnObjectCount {
    return static_cast<NSInteger>(_sceneRenderables.size());
}

- (NSInteger)estimatedVramMb {
    return static_cast<NSInteger>(_estimatedVramBytes / (1024 * 1024));
}

- (uint64_t)whiteTextureHandle {
    return toHandle(_whiteTexture);
}

// MARK: - SwapChain lifecycle (O-FIL-3)

- (nullable FilamentSwapChainToken *)createWindowSwapChainForLayer:(CAMetalLayer *)layer {
    if (!self.isAlive || !layer) {
        return nil;
    }
    SwapChain *chain = _engine->createSwapChain((__bridge void *)layer, 0);
    if (!chain) {
        return nil;
    }
    return [[FilamentSwapChainToken alloc] initWithSwapChain:chain layer:layer headless:NO];
}

- (nullable FilamentSwapChainToken *)createHeadlessSwapChainWithWidth:(uint32_t)width
                                                               height:(uint32_t)height {
    if (!self.isAlive) {
        return nil;
    }
    uint32_t w = std::max<uint32_t>(width, 1);
    uint32_t h = std::max<uint32_t>(height, 1);
    SwapChain *chain = _engine->createSwapChain(w, h, 0);
    if (!chain) {
        return nil;
    }
    return [[FilamentSwapChainToken alloc] initWithSwapChain:chain layer:nil headless:YES];
}

- (BOOL)flushAndWaitWithTimeoutNs:(uint64_t)timeoutNs {
    if (!self.isAlive) {
        return YES;
    }
    return _engine->flushAndWait(timeoutNs) ? YES : NO;
}

- (void)destroySwapChain:(FilamentSwapChainToken *)token {
    if (!token || !token.swapChain) {
        return;
    }
    SwapChain *chain = token.swapChain;
    token.swapChain = nullptr;
    if (_engine) {
        _engine->destroy(chain);
    }
    // Release retained CAMetalLayer only after Filament has destroyed the SwapChain.
    token.retainedLayer = nil;
}

// MARK: - Viewport & quality configuration

- (void)setViewportWidth:(uint32_t)width
                  height:(uint32_t)height
        resolutionScale:(float)resolutionScale {
    if (!self.isAlive || !_view) {
        return;
    }
    _viewportWidth = std::max<uint32_t>(width, 1);
    _viewportHeight = std::max<uint32_t>(height, 1);
    _view->setViewport(Viewport(0, 0, _viewportWidth, _viewportHeight));

    float clampedScale = std::clamp(resolutionScale, 0.5f, 1.0f);
    View::DynamicResolutionOptions dynRes{};
    dynRes.enabled = clampedScale < 0.999f;
    dynRes.minScale = {clampedScale, clampedScale};
    dynRes.maxScale = {clampedScale, clampedScale};
    dynRes.homogeneousScaling = true;
    _view->setDynamicResolutionOptions(dynRes);
}

- (void)configureViewPostProcessing:(BOOL)postProcessingEnabled
                        fxaaEnabled:(BOOL)fxaaEnabled
                       bloomEnabled:(BOOL)bloomEnabled
                      bloomStrength:(float)bloomStrength
                    bloomResolution:(uint32_t)bloomResolution
                        bloomLevels:(uint8_t)bloomLevels
                     bloomThreshold:(BOOL)bloomThreshold
                     bloomHighlight:(float)bloomHighlight
                      bloomAdditive:(BOOL)bloomAdditive
                   resolutionScale:(float)resolutionScale {
    if (!self.isAlive || !_view) {
        return;
    }
    _view->setPostProcessingEnabled(postProcessingEnabled ? true : false);
    _view->setAntiAliasing(fxaaEnabled ? View::AntiAliasing::FXAA : View::AntiAliasing::NONE);

    View::BloomOptions bloom{};
    bloom.enabled = postProcessingEnabled && bloomEnabled;
    bloom.strength = std::clamp(bloomStrength, 0.0f, 1.0f);
    bloom.resolution = std::clamp<uint32_t>(bloomResolution, 64, 512);
    bloom.levels = std::clamp<uint8_t>(bloomLevels, 1, 11);
    bloom.threshold = bloomThreshold ? true : false;
    bloom.highlight = std::max(bloomHighlight, 10.0f);
    bloom.blendMode = bloomAdditive
        ? View::BloomOptions::BlendMode::ADD
        : View::BloomOptions::BlendMode::INTERPOLATE;
    _view->setBloomOptions(bloom);

    [self setViewportWidth:_viewportWidth height:_viewportHeight resolutionScale:resolutionScale];
}

- (void)configureViewEffectsSsaoQuality:(uint8_t)ssaoQuality
                       antiAliasingMode:(uint8_t)antiAliasingMode
                             ssrEnabled:(BOOL)ssrEnabled {
    if (!self.isAlive || !_view) {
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
    _view->setAmbientOcclusionOptions(ao);

    // 0 = none, 1 = fxaa, 2 = taa, 3 = msaa_4x
    _view->setAntiAliasing(antiAliasingMode == 1 ? View::AntiAliasing::FXAA : View::AntiAliasing::NONE);

    View::TemporalAntiAliasingOptions taa{};
    taa.enabled = (antiAliasingMode == 2);
    _view->setTemporalAntiAliasingOptions(taa);

    View::MultiSampleAntiAliasingOptions msaa{};
    msaa.enabled = (antiAliasingMode == 3);
    msaa.sampleCount = (antiAliasingMode == 3) ? 4 : 1;
    _view->setMultiSampleAntiAliasingOptions(msaa);

    View::ScreenSpaceReflectionsOptions ssr{};
    ssr.enabled = ssrEnabled ? true : false;
    _view->setScreenSpaceReflectionsOptions(ssr);
}

// MARK: - Camera

- (void)setCameraProjectionFovYDegrees:(double)fovYDegrees
                                aspect:(double)aspect
                              nearClip:(double)nearClip
                               farClip:(double)farClip {
    if (!self.isAlive || !_camera) {
        return;
    }
    double safeAspect = (aspect > 0.01 && std::isfinite(aspect)) ? aspect : 1.0;
    double safeNear = std::max(nearClip, 0.05);
    double safeFar = std::max(farClip, safeNear + 1.0);
    _camera->setProjection(fovYDegrees, safeAspect, safeNear, safeFar, Camera::Fov::VERTICAL);
}

- (void)setCameraEyeX:(double)eyeX eyeY:(double)eyeY eyeZ:(double)eyeZ
              centerX:(double)centerX centerY:(double)centerY centerZ:(double)centerZ
                  upX:(double)upX upY:(double)upY upZ:(double)upZ {
    if (!self.isAlive || !_camera) {
        return;
    }
    _camera->lookAt({eyeX, eyeY, eyeZ}, {centerX, centerY, centerZ}, {upX, upY, upZ});
}

// MARK: - Materials & Textures (O-FIL-1, O-FIL-5)

- (BOOL)loadMaterialNamed:(NSString *)name
                  package:(NSData *)packageData
                    error:(NSError * _Nullable * _Nullable)error {
    if (!self.isAlive || name.length == 0 || packageData.length == 0) {
        if (error) {
            *error = [NSError errorWithDomain:LinkpointFilamentErrorDomain
                                         code:1003
                                     userInfo:@{
                NSLocalizedDescriptionKey: @"Invalid material name or empty package."
            }];
        }
        return NO;
    }

    std::string key(name.UTF8String);
    if (_materials.find(key) != _materials.end()) {
        return YES;
    }

    Material *mat = Material::Builder()
        .package(packageData.bytes, packageData.length)
        .build(*_engine);
    if (!mat) {
        if (error) {
            *error = [NSError errorWithDomain:LinkpointFilamentErrorDomain
                                         code:1004
                                     userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Filament rejected material package '%@'.", name]
            }];
        }
        return NO;
    }

    _materials[key] = mat;
    return YES;
}

- (uint64_t)createMaterialInstanceForMaterialNamed:(NSString *)name {
    if (!self.isAlive || name.length == 0) {
        return 0;
    }
    auto it = _materials.find(std::string(name.UTF8String));
    if (it == _materials.end() || !it->second) {
        return 0;
    }
    MaterialInstance *instance = it->second->createInstance();
    if (!instance) {
        return 0;
    }
    uint64_t handle = toHandle(instance);
    _materialInstances[handle] = instance;
    return handle;
}

- (void)destroyMaterialInstanceHandle:(uint64_t)handle {
    if (!self.isAlive || handle == 0) {
        return;
    }
    auto it = _materialInstances.find(handle);
    if (it == _materialInstances.end()) {
        return;
    }
    MaterialInstance *instance = it->second;
    _materialInstances.erase(it);
    if (instance) {
        _engine->destroy(instance);
    }
}

- (NSArray<NSNumber *> *)collectActiveMaterialInstanceHandles {
    if (!self.isAlive) {
        return @[];
    }
    auto &rm = _engine->getRenderableManager();
    NSMutableArray<NSNumber *> *handles = [NSMutableArray arrayWithCapacity:_sceneRenderables.size() * 2];
    for (utils::Entity entity : _sceneRenderables) {
        auto ri = rm.getInstance(entity);
        if (!ri) {
            continue;
        }
        size_t primCount = rm.getPrimitiveCount(ri);
        for (size_t i = 0; i < primCount; ++i) {
            MaterialInstance *mi = rm.getMaterialInstanceAt(ri, i);
            uint64_t h = toHandle(mi);
            if (h != 0) {
                [handles addObject:@(h)];
            }
        }
    }
    return handles;
}

- (BOOL)rebindTextureOnMaterialInstance:(uint64_t)instanceHandle
                          parameterName:(NSString *)parameterName
                          textureHandle:(uint64_t)textureHandle
                       useFlagParameter:(nullable NSString *)useFlagParameter
                           useFlagValue:(float)useFlagValue {
    if (!self.isAlive || instanceHandle == 0 || parameterName.length == 0) {
        return NO;
    }
    auto it = _materialInstances.find(instanceHandle);
    if (it == _materialInstances.end() || !it->second) {
        return NO;
    }
    Texture *target = _whiteTexture;
    if (textureHandle != 0) {
        auto texIt = _textures.find(textureHandle);
        if (texIt != _textures.end() && texIt->second) {
            target = texIt->second;
        }
    }
    if (!target) {
        return NO;
    }
    TextureSampler sampler(TextureSampler::MinFilter::LINEAR_MIPMAP_LINEAR,
                           TextureSampler::MagFilter::LINEAR,
                           TextureSampler::WrapMode::REPEAT);
    it->second->setParameter(parameterName.UTF8String, target, sampler);
    if (useFlagParameter.length > 0) {
        it->second->setParameter(useFlagParameter.UTF8String, useFlagValue);
    }
    return YES;
}

- (uint64_t)createTexture2DRGBA8Width:(uint32_t)width
                               height:(uint32_t)height
                               pixels:(NSData *)rgbaPixels
                      generateMipmaps:(BOOL)generateMipmaps {
    if (!self.isAlive || width == 0 || height == 0 || rgbaPixels.length < static_cast<NSUInteger>(width) * height * 4) {
        return 0;
    }
    uint8_t levels = 1;
    if (generateMipmaps) {
        uint32_t maxDim = std::max(width, height);
        levels = static_cast<uint8_t>(std::floor(std::log2(static_cast<double>(maxDim)))) + 1;
    }
    Texture *tex = Texture::Builder()
        .width(width)
        .height(height)
        .levels(levels)
        .sampler(Texture::Sampler::SAMPLER_2D)
        .format(Texture::InternalFormat::RGBA8)
        .build(*_engine);
    if (!tex) {
        return 0;
    }
    size_t byteCount = static_cast<size_t>(width) * static_cast<size_t>(height) * 4;
    void *copy = std::malloc(byteCount);
    if (!copy) {
        _engine->destroy(tex);
        return 0;
    }
    std::memcpy(copy, rgbaPixels.bytes, byteCount);
    Texture::PixelBufferDescriptor pbd(
        copy, byteCount,
        Texture::Format::RGBA,
        Texture::Type::UBYTE,
        releaseMallocBuffer
    );
    tex->setImage(*_engine, 0, std::move(pbd));
    if (generateMipmaps && levels > 1) {
        tex->generateMipmaps(*_engine);
    }
    uint64_t handle = toHandle(tex);
    _textures[handle] = tex;
    _estimatedVramBytes += byteCount + (generateMipmaps ? byteCount / 3 : 0);
    return handle;
}

- (BOOL)uploadCubemapFace:(uint32_t)faceIndex
            textureHandle:(uint64_t)textureHandle
                    width:(uint32_t)width
                   height:(uint32_t)height
                   pixels:(NSData *)rgbaPixels {
    if (!self.isAlive || faceIndex >= 6 || textureHandle == 0 || width == 0 || height == 0) {
        return NO;
    }
    auto it = _textures.find(textureHandle);
    if (it == _textures.end() || !it->second) {
        return NO;
    }
    size_t byteCount = static_cast<size_t>(width) * static_cast<size_t>(height) * 4;
    if (rgbaPixels.length < byteCount) {
        return NO;
    }
    void *copy = std::malloc(byteCount);
    if (!copy) {
        return NO;
    }
    std::memcpy(copy, rgbaPixels.bytes, byteCount);
    Texture::PixelBufferDescriptor pbd(
        copy, byteCount,
        Texture::Format::RGBA,
        Texture::Type::UBYTE,
        releaseMallocBuffer
    );
    // O-FIL-1: per-face cubemap upload (`zoffset = faceIndex, depth = 1`), no FaceOffsets overload.
    it->second->setImage(*_engine, 0, 0, 0, faceIndex, width, height, 1, std::move(pbd));
    return YES;
}

- (void)destroyTextureHandle:(uint64_t)handle {
    if (!self.isAlive || handle == 0) {
        return;
    }
    auto it = _textures.find(handle);
    if (it == _textures.end()) {
        return;
    }
    Texture *tex = it->second;
    _textures.erase(it);
    if (tex) {
        _engine->destroy(tex);
    }
}

// MARK: - Lighting & Shadows (LightManager)

- (void)updateSunLightDirectionX:(float)dx y:(float)dy z:(float)dz
                          colorR:(float)r g:(float)g b:(float)b
                       intensity:(float)intensity
                   shadowsEnabled:(BOOL)shadowsEnabled
                         mapSize:(uint32_t)mapSize
                        cascades:(uint8_t)cascades
                          split0:(float)split0
                          split1:(float)split1
                          split2:(float)split2 {
    if (!self.isAlive) {
        return;
    }
    auto &lm = _engine->getLightManager();
    auto li = lm.getInstance(_sunEntity);
    if (!li) {
        return;
    }
    lm.setDirection(li, normalize(float3(dx, dy, dz)));
    lm.setColor(li, LinearColor(r, g, b));
    lm.setIntensity(li, std::max(intensity, 0.0f));
    lm.setShadowCaster(li, shadowsEnabled ? true : false);

    uint8_t clampedCascades = std::clamp<uint8_t>(cascades, 1, 4);
    LightManager::ShadowOptions opts = lm.getShadowOptions(li);
    opts.mapSize = std::max<uint32_t>(mapSize, 256);
    opts.shadowCascades = clampedCascades;
    if (clampedCascades > 1) {
        opts.cascadeSplitPositions[0] = split0;
        opts.cascadeSplitPositions[1] = split1;
        opts.cascadeSplitPositions[2] = split2;
    }
    lm.setShadowOptions(li, opts);
}

- (void)upsertLocalLight:(int64_t)localId
                  isSpot:(BOOL)isSpot
               positionX:(float)px y:(float)py z:(float)pz
              directionX:(float)dx y:(float)dy z:(float)dz
                  colorR:(float)r g:(float)g b:(float)b
        intensityCandela:(float)intensityCandela
                 falloff:(float)falloff
          spotInnerAngle:(float)innerAngle
          spotOuterAngle:(float)outerAngle
             castsShadow:(BOOL)castsShadow {
    if (!self.isAlive) {
        return;
    }
    [self removeLocalLight:localId];

    utils::Entity entity = utils::EntityManager::get().create();
    auto type = isSpot ? LightManager::Type::FOCUSED_SPOT : LightManager::Type::POINT;
    auto builder = LightManager::Builder(type)
        .position({px, py, pz})
        .color(LinearColor(r, g, b))
        .intensityCandela(std::max(intensityCandela, 0.0f))
        .falloff(std::max(falloff, 0.1f))
        .castShadows(castsShadow ? true : false);
    if (isSpot) {
        builder.direction(normalize(float3(dx, dy, dz)))
               .spotLightCone(innerAngle, outerAngle);
    }
    builder.build(*_engine, entity);
    _scene->addEntity(entity);
    _localLights[localId] = entity;
}

- (void)updateLocalLight:(int64_t)localId
               positionX:(float)px y:(float)py z:(float)pz
              directionX:(float)dx y:(float)dy z:(float)dz
                  colorR:(float)r g:(float)g b:(float)b
        intensityCandela:(float)intensityCandela
                 falloff:(float)falloff
          spotInnerAngle:(float)innerAngle
          spotOuterAngle:(float)outerAngle {
    if (!self.isAlive) {
        return;
    }
    auto it = _localLights.find(localId);
    if (it == _localLights.end()) {
        return;
    }
    auto &lm = _engine->getLightManager();
    auto li = lm.getInstance(it->second);
    if (!li) {
        return;
    }
    lm.setPosition(li, {px, py, pz});
    lm.setColor(li, LinearColor(r, g, b));
    lm.setIntensityCandela(li, std::max(intensityCandela, 0.0f));
    lm.setFalloff(li, std::max(falloff, 0.1f));
    if (lm.isSpotLight(li)) {
        lm.setDirection(li, normalize(float3(dx, dy, dz)));
        lm.setSpotLightCone(li, innerAngle, outerAngle);
    }
}

- (void)removeLocalLight:(int64_t)localId {
    if (!self.isAlive) {
        return;
    }
    auto it = _localLights.find(localId);
    if (it == _localLights.end()) {
        return;
    }
    utils::Entity entity = it->second;
    _localLights.erase(it);
    // O-FIL-2: C++ Scene uses `remove(utils::Entity)`.
    _scene->remove(entity);
    _engine->destroy(entity);
    utils::EntityManager::get().destroy(entity);
}

// MARK: - Initial region ground plane

- (void)buildInitialRegionScene {
    if (!self.isAlive || !_sceneRenderables.empty()) {
        return;
    }
    // Use `flat` material if loaded; skip safely if no material is ready yet.
    auto matIt = _materials.find("flat");
    if (matIt == _materials.end() || !matIt->second) {
        return;
    }

    static const SimpleVertex kGroundVerts[4] = {
        {{0.0f,   0.0f,   20.0f}, 0xFF3E6B48u},
        {{256.0f, 0.0f,   20.0f}, 0xFF3E6B48u},
        {{256.0f, 256.0f, 20.0f}, 0xFF3E6B48u},
        {{0.0f,   256.0f, 20.0f}, 0xFF3E6B48u},
    };
    static const uint16_t kGroundIndices[6] = {0, 1, 2, 0, 2, 3};

    VertexBuffer *vb = VertexBuffer::Builder()
        .vertexCount(4)
        .bufferCount(1)
        .attribute(VertexAttribute::POSITION, 0, VertexBuffer::AttributeType::FLOAT3,
                   offsetof(SimpleVertex, position), sizeof(SimpleVertex))
        .attribute(VertexAttribute::COLOR, 0, VertexBuffer::AttributeType::UBYTE4,
                   offsetof(SimpleVertex, color), sizeof(SimpleVertex))
        .normalized(VertexAttribute::COLOR)
        .build(*_engine);
    IndexBuffer *ib = IndexBuffer::Builder()
        .indexCount(6)
        .bufferType(IndexBuffer::IndexType::USHORT)
        .build(*_engine);

    if (!vb || !ib) {
        if (vb) { _engine->destroy(vb); }
        if (ib) { _engine->destroy(ib); }
        return;
    }

    vb->setBufferAt(*_engine, 0,
                    VertexBuffer::BufferDescriptor(kGroundVerts, sizeof(kGroundVerts), nullptr));
    ib->setBuffer(*_engine,
                  IndexBuffer::BufferDescriptor(kGroundIndices, sizeof(kGroundIndices), nullptr));

    MaterialInstance *mi = matIt->second->createInstance();
    if (mi) {
        _materialInstances[toHandle(mi)] = mi;
    }

    utils::Entity ground = utils::EntityManager::get().create();
    RenderableManager::Builder(1)
        .boundingBox({{128.0f, 128.0f, 20.0f}, {128.0f, 128.0f, 1.0f}})
        .material(0, mi ? mi : matIt->second->getDefaultInstance())
        .geometry(0, RenderableManager::PrimitiveType::TRIANGLES, vb, ib, 0, 6)
        .culling(true)
        .receiveShadows(true)
        .castShadows(false)
        .build(*_engine, ground);

    _scene->addEntity(ground);
    _vertexBuffers.push_back(vb);
    _indexBuffers.push_back(ib);
    _sceneRenderables.push_back(ground);
    _estimatedVramBytes += sizeof(kGroundVerts) + sizeof(kGroundIndices);
}

// MARK: - Frame rendering

- (BOOL)renderFrameWithSwapChain:(FilamentSwapChainToken *)swapChain
                     timestampNs:(uint64_t)timestampNs {
    if (!self.isAlive || !swapChain || !swapChain.swapChain || !_renderer || !_view) {
        return NO;
    }
    if (!_renderer->beginFrame(swapChain.swapChain, timestampNs)) {
        return NO;
    }
    _renderer->render(_view);
    _renderer->endFrame();
    return YES;
}

// MARK: - Teardown

- (void)destroy {
    if (_destroyed) {
        return;
    }
    _destroyed = YES;
    if (!_engine) {
        return;
    }

    _engine->flushAndWait();

    auto &em = utils::EntityManager::get();
    for (auto &pair : _localLights) {
        if (_scene) { _scene->remove(pair.second); }
        _engine->destroy(pair.second);
        em.destroy(pair.second);
    }
    _localLights.clear();

    for (utils::Entity entity : _sceneRenderables) {
        if (_scene) { _scene->remove(entity); }
        _engine->destroy(entity);
        em.destroy(entity);
    }
    _sceneRenderables.clear();

    for (VertexBuffer *vb : _vertexBuffers) {
        _engine->destroy(vb);
    }
    _vertexBuffers.clear();

    for (IndexBuffer *ib : _indexBuffers) {
        _engine->destroy(ib);
    }
    _indexBuffers.clear();

    for (auto &pair : _materialInstances) {
        if (pair.second) { _engine->destroy(pair.second); }
    }
    _materialInstances.clear();

    for (auto &pair : _materials) {
        if (pair.second) { _engine->destroy(pair.second); }
    }
    _materials.clear();

    for (auto &pair : _textures) {
        if (pair.second) { _engine->destroy(pair.second); }
    }
    _textures.clear();

    if (_whiteTexture) {
        _engine->destroy(_whiteTexture);
        _whiteTexture = nullptr;
    }
    if (_linearGrading) {
        _engine->destroy(_linearGrading);
        _linearGrading = nullptr;
    }
    if (_sunEntity) {
        if (_scene) { _scene->remove(_sunEntity); }
        _engine->destroy(_sunEntity);
        em.destroy(_sunEntity);
        _sunEntity = {};
    }
    if (_cameraEntity) {
        _engine->destroyCameraComponent(_cameraEntity);
        em.destroy(_cameraEntity);
        _cameraEntity = {};
        _camera = nullptr;
    }
    if (_view) {
        _engine->destroy(_view);
        _view = nullptr;
    }
    if (_scene) {
        _engine->destroy(_scene);
        _scene = nullptr;
    }
    if (_renderer) {
        _engine->destroy(_renderer);
        _renderer = nullptr;
    }

    Engine::destroy(&_engine);
    _engine = nullptr;
}

@end

// =============================================================================
// MARK: - LPFilamentMetalBridge (FilamentWorldRenderEngine)
// =============================================================================

static NSErrorDomain const LPFilamentBridgeErrorDomain = @"app.linkpoint.filament.bridge";

static void lpFreeHeapBuffer(void *buffer, size_t size, void *user) {
    (void)size;
    (void)user;
    std::free(buffer);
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

@implementation LPFilamentMetalBridge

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

- (void)endFrame {
    if (!_renderer || _destroyed) {
        return;
    }
    _renderer->endFrame();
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
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    if (view.ownedColorGrading) {
        _engine->destroy(view.ownedColorGrading);
        view.ownedColorGrading = nullptr;
    }
    LinearToneMapper linearMapper;
    ColorGrading *cg = ColorGrading::Builder()
        .toneMapper(&linearMapper)
        .build(*_engine);
    view.ownedColorGrading = cg;
    view.native->setColorGrading(cg);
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

- (void)setFogEnabled:(BOOL)enabled distance:(float)distance density:(float)density color:(simd_float3)color iblColor:(BOOL)iblColor onView:(LPFilamentView *)view {
    if (!_engine || _destroyed || !view.native) {
        return;
    }
    FogOptions opts;
    opts.enabled = (enabled == YES);
    opts.distance = distance;
    opts.density = density;
    opts.color = LinearColor{color.x, color.y, color.z};
    opts.fogColorFromIbl = (iblColor == YES);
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

- (void)setTexture:(LPFilamentTexture *)texture samplerMode:(LPFilamentSamplerMode)samplerMode forParameter:(NSString *)name onMaterialInstance:(LPFilamentMaterialInstance *)instance {
    if (!_engine || _destroyed || !instance.native || !texture.native || name.length == 0) {
        return;
    }
    if (instance.native->getMaterial()->hasParameter(name.UTF8String)) {
        instance.native->setParameter(name.UTF8String, texture.native, lpSamplerForMode(samplerMode));
    }
}

// MARK: Textures & RenderTargets

- (BOOL)isR11G11B10FCubemapSupported {
    if (!_engine || _destroyed) {
        return NO;
    }
    return Texture::isTextureFormatSupported(*_engine, Texture::InternalFormat::R11F_G11F_B10F) ? YES : NO;
}

- (nullable LPFilamentTexture *)create2DRGBA8TextureWithWidth:(uint32_t)width height:(uint32_t)height pixels:(NSData *)rgbaBytes generateMipmaps:(BOOL)generateMipmaps {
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
    Texture::PixelBufferDescriptor desc(
        copy,
        byteSize,
        Texture::Format::RGBA,
        Texture::Type::UBYTE,
        lpFreeHeapBuffer
    );
    native->setImage(*_engine, 0, std::move(desc));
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
        .usage(Texture::Usage::COLOR_ATTACHMENT | Texture::Usage::SAMPLEABLE)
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

- (void)setBonesWithColumnMajorMatrices:(const float *)matrices16 count:(NSUInteger)boneCount onEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull() || !matrices16 || boneCount == 0) {
        return;
    }
    auto &rm = _engine->getRenderableManager();
    auto inst = rm.getInstance(entity.native);
    if (!inst) {
        return;
    }
    std::vector<mat4f> mats(static_cast<size_t>(boneCount));
    for (size_t i = 0; i < static_cast<size_t>(boneCount); ++i) {
        const float *m = matrices16 + i * 16;
        mats[i] = mat4f(
            float4{m[0], m[1], m[2], m[3]},
            float4{m[4], m[5], m[6], m[7]},
            float4{m[8], m[9], m[10], m[11]},
            float4{m[12], m[13], m[14], m[15]}
        );
    }
    rm.setBones(inst, mats.data(), mats.size());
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

- (void)destroyRenderableComponentOnEntity:(LPFilamentEntity *)entity {
    if (!_engine || _destroyed || entity.native.isNull()) {
        return;
    }
    _engine->getRenderableManager().destroy(entity.native);
}

@end

// MARK: - High-Level Filament Metal Host Bridge (LPFilamentMetalHostBridge)

NSErrorDomain const LPFilamentMetalBridgeErrorDomain = @"app.linkpoint.viewer.filament.metal";

static constexpr NSInteger kPinnedFilamentMaterialVersion = 81;

@interface LPFilamentSwapChainHandle ()
@property (nonatomic, assign) SwapChain *swapChain;
@property (nonatomic, strong, nullable) CAMetalLayer *retainedLayer;
@property (nonatomic, assign, readwrite) BOOL isHeadless;
@end

@implementation LPFilamentSwapChainHandle

- (instancetype)initWithSwapChain:(SwapChain *)swapChain
                    retainedLayer:(nullable CAMetalLayer *)layer
                       isHeadless:(BOOL)isHeadless {
    self = [super init];
    if (self) {
        _swapChain = swapChain;
        _retainedLayer = layer;
        _isHeadless = isHeadless;
    }
    return self;
}

@end

static void LPFreePixelBuffer(void *buffer, size_t /*size*/, void * /*user*/) {
    std::free(buffer);
}

@implementation LPFilamentMetalHostBridge {
    Engine *_engine;
    Renderer *_renderer;
    Scene *_scene;
    View *_view;
    Camera *_camera;
    Skybox *_skybox;
    utils::Entity _cameraEntity;
    utils::Entity _sunEntity;

    std::unordered_map<std::string, Material *> _materials;
    std::unordered_map<std::string, Texture *> _textures;
    std::unordered_map<int64_t, utils::Entity> _punctualLights;

    BOOL _reducedQuality;
    BOOL _destroyed;
}

- (nullable instancetype)initWithReducedQuality:(BOOL)reducedQuality
                                          error:(NSError * _Nullable * _Nullable)error {
    self = [super init];
    if (!self) {
        return nil;
    }

    _reducedQuality = reducedQuality;
    _destroyed = NO;

    _engine = Engine::create(Engine::Backend::METAL);
    if (!_engine) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorEngineCreationFailed
                                     userInfo:@{
                                         NSLocalizedDescriptionKey: @"Filament 1.81 Metal Engine::create(Backend::METAL) returned null."
                                     }];
        }
        _destroyed = YES;
        return nil;
    }

    _renderer = _engine->createRenderer();
    _scene = _engine->createScene();
    _view = _engine->createView();

    utils::EntityManager &em = utils::EntityManager::get();
    _cameraEntity = em.create();
    _camera = _engine->createCamera(_cameraEntity);

    _skybox = Skybox::Builder()
        .color({0.20f, 0.34f, 0.56f, 1.0f})
        .build(*_engine);
    _scene->setSkybox(_skybox);

    _sunEntity = em.create();
    LightManager::Builder(LightManager::Type::SUN)
        .color({1.0f, 0.98f, 0.94f})
        .intensity(110000.0f)
        .direction({0.25f, -0.85f, -0.45f})
        .castShadows(!reducedQuality)
        .build(*_engine, _sunEntity);
    _scene->addEntity(_sunEntity);

    _view->setScene(_scene);
    _view->setCamera(_camera);
    _view->setShadowingEnabled(!reducedQuality);
    _view->setPostProcessingEnabled(!reducedQuality);

    View::BloomOptions bloom;
    bloom.enabled = !reducedQuality;
    bloom.strength = reducedQuality ? 0.0f : 0.12f;
    _view->setBloomOptions(bloom);

    View::DynamicResolutionOptions drs;
    drs.enabled = reducedQuality;
    drs.minScale = reducedQuality ? float2(0.65f) : float2(1.0f);
    drs.maxScale = reducedQuality ? float2(0.75f) : float2(1.0f);
    _view->setDynamicResolutionOptions(drs);

    Renderer::ClearOptions clearOptions;
    clearOptions.clearColor = {0.14f, 0.22f, 0.36f, 1.0f};
    clearOptions.clear = true;
    clearOptions.discard = true;
    _renderer->setClearOptions(clearOptions);

    return self;
}

- (void)dealloc {
    [self destroy];
}

- (BOOL)isReducedQuality {
    return _reducedQuality;
}

- (BOOL)isDestroyed {
    return _destroyed;
}

- (NSInteger)loadedMaterialCount {
    return static_cast<NSInteger>(_materials.size());
}

- (NSInteger)residentTextureCount {
    return static_cast<NSInteger>(_textures.size());
}

- (NSInteger)activeLightCount {
    return static_cast<NSInteger>(_punctualLights.size());
}

- (nullable LPFilamentSwapChainHandle *)createWindowSwapChainForLayer:(CAMetalLayer *)metalLayer
                                                                error:(NSError * _Nullable * _Nullable)error {
    if (_destroyed || !_engine) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorDestroyed
                                     userInfo:@{NSLocalizedDescriptionKey: @"Filament engine is destroyed."}];
        }
        return nil;
    }

    SwapChain *chain = _engine->createSwapChain((__bridge void *)metalLayer);
    if (!chain) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorSwapChainCreationFailed
                                     userInfo:@{NSLocalizedDescriptionKey: @"Failed to create Filament Metal SwapChain for CAMetalLayer."}];
        }
        return nil;
    }

    return [[LPFilamentSwapChainHandle alloc] initWithSwapChain:chain
                                                  retainedLayer:metalLayer
                                                     isHeadless:NO];
}

- (nullable LPFilamentSwapChainHandle *)createHeadlessSwapChain {
    if (_destroyed || !_engine) {
        return nil;
    }
    SwapChain *chain = _engine->createSwapChain(1u, 1u);
    if (!chain) {
        return nil;
    }
    return [[LPFilamentSwapChainHandle alloc] initWithSwapChain:chain
                                                  retainedLayer:nil
                                                     isHeadless:YES];
}

- (BOOL)flushAndWaitWithTimeoutNs:(int64_t)timeoutNs {
    if (_destroyed || !_engine) {
        return NO;
    }
    if (timeoutNs <= 0) {
        _engine->flushAndWait();
        return YES;
    }
    return _engine->flushAndWait(static_cast<uint64_t>(timeoutNs)) ? YES : NO;
}

- (void)destroySwapChain:(LPFilamentSwapChainHandle *)handle {
    if (!handle || !handle.swapChain) {
        return;
    }
    if (_engine && !_destroyed) {
        _engine->destroy(handle.swapChain);
    }
    handle.swapChain = nullptr;
    // Release the retained CAMetalLayer strictly AFTER Engine::destroy(swapChain).
    handle.retainedLayer = nil;
}

- (void)resizeViewportWidth:(uint32_t)width
                     height:(uint32_t)height
                 fovDegrees:(double)fovDegrees
                  nearPlane:(double)nearPlane
                   farPlane:(double)farPlane {
    if (_destroyed || !_view || !_camera || width == 0 || height == 0) {
        return;
    }
    _view->setViewport(Viewport(0, 0, width, height));
    const double aspect = static_cast<double>(width) / static_cast<double>(height);
    const double safeNear = nearPlane > 0.01 ? nearPlane : 0.1;
    const double safeFar = farPlane > safeNear ? farPlane : 512.0;
    const double safeFov = (fovDegrees >= 10.0 && fovDegrees <= 140.0) ? fovDegrees : 60.0;
    _camera->setProjection(safeFov, aspect, safeNear, safeFar, Camera::Fov::VERTICAL);
}

- (void)setCameraEyeX:(double)eyeX eyeY:(double)eyeY eyeZ:(double)eyeZ
              centerX:(double)centerX centerY:(double)centerY centerZ:(double)centerZ
                  upX:(double)upX upY:(double)upY upZ:(double)upZ {
    if (_destroyed || !_camera) {
        return;
    }
    // Convert Second Life Z-up coordinates to Filament Y-up: (x, z, -y).
    const double3 eye(eyeX, eyeZ, -eyeY);
    const double3 center(centerX, centerZ, -centerY);
    const double3 up(upX, upZ, -upY);
    _camera->lookAt(eye, center, up);
}

- (BOOL)loadMaterialNamed:(NSString *)name
                     data:(NSData *)filamatData
          materialVersion:(NSInteger)materialVersion
                    error:(NSError * _Nullable * _Nullable)error {
    if (_destroyed || !_engine) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorDestroyed
                                     userInfo:@{NSLocalizedDescriptionKey: @"Filament engine is destroyed."}];
        }
        return NO;
    }
    if (materialVersion != kPinnedFilamentMaterialVersion) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorInvalidMaterialVersion
                                     userInfo:@{
                                         NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Material '%@' has version %ld; Filament 1.81.0 requires version 81.", name, (long)materialVersion]
                                     }];
        }
        return NO;
    }
    if (filamatData.length == 0) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorMaterialBuildFailed
                                     userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Material '%@' data is empty.", name]}];
        }
        return NO;
    }

    Material *material = Material::Builder()
        .package(filamatData.bytes, filamatData.length)
        .build(*_engine);
    if (!material) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorMaterialBuildFailed
                                     userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"Filament failed to build material '%@'.", name]}];
        }
        return NO;
    }

    const std::string key([name UTF8String]);
    auto existing = _materials.find(key);
    if (existing != _materials.end()) {
        _engine->destroy(existing->second);
    }
    _materials[key] = material;
    return YES;
}

- (BOOL)uploadTexture2DForKey:(NSString *)textureKey
                        width:(uint32_t)width
                       height:(uint32_t)height
                     hasAlpha:(BOOL)hasAlpha
                     rgbaData:(NSData *)rgbaData
                        error:(NSError * _Nullable * _Nullable)error {
    if (_destroyed || !_engine) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorDestroyed
                                     userInfo:@{NSLocalizedDescriptionKey: @"Filament engine is destroyed."}];
        }
        return NO;
    }
    const size_t expectedBytes = static_cast<size_t>(width) * static_cast<size_t>(height) * 4u;
    if (width == 0 || height == 0 || rgbaData.length < expectedBytes) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorTextureUploadFailed
                                     userInfo:@{NSLocalizedDescriptionKey: @"Invalid 2D texture dimensions or buffer length."}];
        }
        return NO;
    }

    Texture *texture = Texture::Builder()
        .width(width)
        .height(height)
        .levels(0xff)
        .sampler(Texture::Sampler::SAMPLER_2D)
        .format(hasAlpha ? Texture::InternalFormat::SRGB8_A8 : Texture::InternalFormat::RGBA8)
        .build(*_engine);
    if (!texture) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorTextureUploadFailed
                                     userInfo:@{NSLocalizedDescriptionKey: @"Texture::Builder::build failed."}];
        }
        return NO;
    }

    void *copied = std::malloc(expectedBytes);
    if (!copied) {
        _engine->destroy(texture);
        return NO;
    }
    std::memcpy(copied, rgbaData.bytes, expectedBytes);

    // Level-0 upload + hardware mipmap generation (Filament 1.81 pattern).
    Texture::PixelBufferDescriptor pbd(
        copied,
        expectedBytes,
        Texture::Format::RGBA,
        Texture::Type::UBYTE,
        &LPFreePixelBuffer
    );
    texture->setImage(*_engine, 0, std::move(pbd));
    texture->generateMipmaps(*_engine);

    const std::string key([textureKey UTF8String]);
    auto existing = _textures.find(key);
    if (existing != _textures.end()) {
        _engine->destroy(existing->second);
    }
    _textures[key] = texture;
    return YES;
}

- (BOOL)uploadCubemapFaceForKey:(NSString *)textureKey
                           face:(uint32_t)face
                           size:(uint32_t)size
                       rgbaData:(NSData *)rgbaData
                          error:(NSError * _Nullable * _Nullable)error {
    if (_destroyed || !_engine) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorDestroyed
                                     userInfo:@{NSLocalizedDescriptionKey: @"Filament engine is destroyed."}];
        }
        return NO;
    }
    const size_t expectedBytes = static_cast<size_t>(size) * static_cast<size_t>(size) * 4u;
    if (face >= 6 || size == 0 || rgbaData.length < expectedBytes) {
        if (error) {
            *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                         code:LPFilamentMetalBridgeErrorTextureUploadFailed
                                     userInfo:@{NSLocalizedDescriptionKey: @"Invalid cubemap face index, size, or buffer length."}];
        }
        return NO;
    }

    const std::string key([textureKey UTF8String]);
    Texture *texture = nullptr;
    auto existing = _textures.find(key);
    if (existing != _textures.end()) {
        texture = existing->second;
    } else {
        texture = Texture::Builder()
            .width(size)
            .height(size)
            .levels(0xff)
            .sampler(Texture::Sampler::SAMPLER_CUBEMAP)
            .format(Texture::InternalFormat::RGBA8)
            .build(*_engine);
        if (!texture) {
            if (error) {
                *error = [NSError errorWithDomain:LPFilamentMetalBridgeErrorDomain
                                             code:LPFilamentMetalBridgeErrorTextureUploadFailed
                                         userInfo:@{NSLocalizedDescriptionKey: @"Cubemap Texture::Builder::build failed."}];
            }
            return NO;
        }
        _textures[key] = texture;
    }

    void *copied = std::malloc(expectedBytes);
    if (!copied) {
        return NO;
    }
    std::memcpy(copied, rgbaData.bytes, expectedBytes);

    // Per-face upload using Filament 1.81's 9-arg setImage(zoffset=face, depth=1).
    Texture::PixelBufferDescriptor pbd(
        copied,
        expectedBytes,
        Texture::Format::RGBA,
        Texture::Type::UBYTE,
        &LPFreePixelBuffer
    );
    texture->setImage(*_engine, 0, 0, 0, face, size, size, 1, std::move(pbd));
    if (face == 5) {
        texture->generateMipmaps(*_engine);
    }
    return YES;
}

- (void)destroyTextureForKey:(NSString *)textureKey {
    if (_destroyed || !_engine) {
        return;
    }
    const std::string key([textureKey UTF8String]);
    auto it = _textures.find(key);
    if (it != _textures.end()) {
        _engine->destroy(it->second);
        _textures.erase(it);
    }
}

- (void)upsertPunctualLightWithLocalId:(int64_t)localId
                                isSpot:(BOOL)isSpot
                           castsShadow:(BOOL)castsShadow
                             positionX:(float)posX positionY:(float)posY positionZ:(float)posZ
                            directionX:(float)dirX directionY:(float)dirY directionZ:(float)dirZ
                                colorR:(float)colorR colorG:(float)colorG colorB:(float)colorB
                      intensityCandela:(float)intensityCandela
                               falloff:(float)falloff
                        spotInnerAngle:(float)spotInnerAngle
                        spotOuterAngle:(float)spotOuterAngle {
    if (_destroyed || !_engine || !_scene) {
        return;
    }
    LightManager &lm = _engine->getLightManager();
    const float3 position(posX, posZ, -posY);
    const float3 direction(dirX, dirZ, -dirY);
    const LinearColor color(colorR, colorG, colorB);
    const bool allowShadow = castsShadow && !_reducedQuality;

    auto it = _punctualLights.find(localId);
    if (it != _punctualLights.end()) {
        LightManager::Instance inst = lm.getInstance(it->second);
        if (inst.isValid()) {
            lm.setPosition(inst, position);
            lm.setColor(inst, color);
            lm.setIntensityCandela(inst, intensityCandela);
            lm.setFalloff(inst, falloff);
            if (isSpot) {
                lm.setDirection(inst, direction);
                lm.setSpotLightCone(inst, spotInnerAngle, spotOuterAngle);
            }
            return;
        }
    }

    utils::Entity entity = utils::EntityManager::get().create();
    LightManager::Builder builder(isSpot ? LightManager::Type::SPOT : LightManager::Type::POINT);
    builder.position(position)
           .color(color)
           .intensityCandela(intensityCandela)
           .falloff(falloff)
           .castShadows(allowShadow);
    if (isSpot) {
        builder.direction(direction)
               .spotLightCone(spotInnerAngle, spotOuterAngle);
    }
    builder.build(*_engine, entity);
    _scene->addEntity(entity);
    _punctualLights[localId] = entity;
}

- (void)updatePunctualLightIntensityWithLocalId:(int64_t)localId
                               intensityCandela:(float)intensityCandela {
    if (_destroyed || !_engine) {
        return;
    }
    auto it = _punctualLights.find(localId);
    if (it == _punctualLights.end()) {
        return;
    }
    LightManager &lm = _engine->getLightManager();
    LightManager::Instance inst = lm.getInstance(it->second);
    if (inst.isValid()) {
        lm.setIntensityCandela(inst, intensityCandela);
    }
}

- (void)destroyPunctualLightWithLocalId:(int64_t)localId {
    if (_destroyed || !_engine || !_scene) {
        return;
    }
    auto it = _punctualLights.find(localId);
    if (it == _punctualLights.end()) {
        return;
    }
    utils::Entity entity = it->second;
    _scene->remove(entity);
    _engine->destroy(entity);
    utils::EntityManager::get().destroy(entity);
    _punctualLights.erase(it);
}

- (void)updateSunLightDirectionX:(float)dirX directionY:(float)dirY directionZ:(float)dirZ
                          colorR:(float)colorR colorG:(float)colorG colorB:(float)colorB
                       intensity:(float)intensity
                     castsShadow:(BOOL)castsShadow {
    if (_destroyed || !_engine) {
        return;
    }
    LightManager &lm = _engine->getLightManager();
    LightManager::Instance inst = lm.getInstance(_sunEntity);
    if (!inst.isValid()) {
        return;
    }
    lm.setDirection(inst, float3(dirX, dirZ, -dirY));
    lm.setColor(inst, LinearColor(colorR, colorG, colorB));
    lm.setIntensity(inst, intensity);
    lm.setShadowCaster(inst, castsShadow && !_reducedQuality);
}

- (void)setPostProcessingEnabled:(BOOL)postProcessing
                    bloomEnabled:(BOOL)bloomEnabled
                   bloomStrength:(float)bloomStrength
                shadowingEnabled:(BOOL)shadowingEnabled {
    if (_destroyed || !_view) {
        return;
    }
    const bool allowFx = !_reducedQuality;
    _view->setPostProcessingEnabled(postProcessing && allowFx);
    _view->setShadowingEnabled(shadowingEnabled && allowFx);
    View::BloomOptions bloom;
    bloom.enabled = bloomEnabled && allowFx;
    bloom.strength = bloom.enabled ? bloomStrength : 0.0f;
    _view->setBloomOptions(bloom);
}

- (BOOL)renderFrameWithSwapChain:(LPFilamentSwapChainHandle *)swapChain
                     vsyncTimeNs:(uint64_t)vsyncTimeNs {
    if (_destroyed || !_engine || !_renderer || !_view || !swapChain || !swapChain.swapChain) {
        return NO;
    }
    if (!_renderer->beginFrame(swapChain.swapChain, vsyncTimeNs)) {
        return NO;
    }
    _renderer->render(_view);
    _renderer->endFrame();
    return YES;
}

- (void)destroy {
    if (_destroyed) {
        return;
    }
    _destroyed = YES;

    if (!_engine) {
        return;
    }

    // Flush pending GPU commands before tearing down resources in strict reverse creation order.
    _engine->flushAndWait();

    utils::EntityManager &em = utils::EntityManager::get();

    for (auto &kv : _punctualLights) {
        if (_scene) {
            _scene->remove(kv.second);
        }
        _engine->destroy(kv.second);
        em.destroy(kv.second);
    }
    _punctualLights.clear();

    for (auto &kv : _textures) {
        _engine->destroy(kv.second);
    }
    _textures.clear();

    for (auto &kv : _materials) {
        _engine->destroy(kv.second);
    }
    _materials.clear();

    if (_scene && !_sunEntity.isNull()) {
        _scene->remove(_sunEntity);
        _engine->destroy(_sunEntity);
        em.destroy(_sunEntity);
        _sunEntity = utils::Entity();
    }

    if (_skybox) {
        if (_scene) {
            _scene->setSkybox(nullptr);
        }
        _engine->destroy(_skybox);
        _skybox = nullptr;
    }

    if (_camera) {
        _engine->destroyCameraComponent(_cameraEntity);
        em.destroy(_cameraEntity);
        _cameraEntity = utils::Entity();
        _camera = nullptr;
    }

    if (_view) {
        _engine->destroy(_view);
        _view = nullptr;
    }

    if (_scene) {
        _engine->destroy(_scene);
        _scene = nullptr;
    }

    if (_renderer) {
        _engine->destroy(_renderer);
        _renderer = nullptr;
    }

    Engine::destroy(&_engine);
}

@end

#endif
