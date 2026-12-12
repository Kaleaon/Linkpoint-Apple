// Linkpoint for iOS — Objective-C++20 implementation of Filament 1.81.0 on Metal.
//
// Verified against Filament 1.81.0 iOS C++ headers (`filament-v1.81.0-ios.tgz`):
// - O-FIL-1: `filament::Engine::create(filament::Engine::Backend::METAL)`,
//   `filament::Texture::setImage` level-0 + `generateMipmaps`, per-face
//   cubemap uploads via `zoffset = face, depth = 1` (no FaceOffsets overload).
// - O-FIL-2: `filament::Scene::remove(utils::Entity)` (not `removeEntity`).
// - O-FIL-3: `Engine::createSwapChain(void* nativeWindow)`,
//   `Engine::flushAndWait(uint64_t timeout)`, `Engine::destroy(const SwapChain*)`.
// - O-FIL-4: Compiled with `CLANG_CXX_LANGUAGE_STANDARD = "gnu++20"` against
//   `IPHONEOS_DEPLOYMENT_TARGET = 17.0`.

#import "FilamentMetalBridge.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include <filament/Box.h>
#include <filament/Camera.h>
#include <filament/ColorGrading.h>
#include <filament/Engine.h>
#include <filament/IndexBuffer.h>
#include <filament/LightManager.h>
#include <filament/Material.h>
#include <filament/MaterialInstance.h>
#include <filament/Options.h>
#include <filament/RenderableManager.h>
#include <filament/Renderer.h>
#include <filament/Scene.h>
#include <filament/SwapChain.h>
#include <filament/Texture.h>
#include <filament/TextureSampler.h>
#include <filament/TransformManager.h>
#include <filament/VertexBuffer.h>
#include <filament/View.h>
#include <filament/Viewport.h>
#include <math/mat4.h>
#include <math/vec3.h>
#include <utils/Entity.h>
#include <utils/EntityManager.h>

using namespace filament;
using namespace filament::math;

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
