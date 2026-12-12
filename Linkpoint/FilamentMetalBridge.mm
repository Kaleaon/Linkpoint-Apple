// Linkpoint for iOS — Native Filament 1.81.0 Metal Host Bridge implementation.
//
// Verified against Filament 1.81.0 C++ headers:
// - O-FIL-1: Engine::create(Backend::METAL) (Engine.h:668), 3 non-const
//   Texture::setImage overloads (Texture.h:433, 443, 453), no FaceOffsets
//   overload — cubemaps upload per-face via 9-arg setImage(zoffset=face, depth=1),
//   2D textures upload level-0 + generateMipmaps.
// - O-FIL-2: Scene::remove(utils::Entity) (Scene.h:137).
// - O-FIL-3: Strict reverse creation order teardown: bounded flushAndWait,
//   destroy SwapChain(s) and release retained CAMetalLayer, then lights /
//   textures / materials / skybox / camera / view / scene / renderer, and
//   finally Engine::destroy(&engine).

#import "FilamentMetalBridge.h"

#include <filament/Camera.h>
#include <filament/Engine.h>
#include <filament/LightManager.h>
#include <filament/Material.h>
#include <filament/Renderer.h>
#include <filament/Scene.h>
#include <filament/Skybox.h>
#include <filament/SwapChain.h>
#include <filament/Texture.h>
#include <filament/View.h>
#include <filament/Viewport.h>
#include <math/vec3.h>
#include <utils/Entity.h>
#include <utils/EntityManager.h>

#include <cstdlib>
#include <cstring>
#include <string>
#include <unordered_map>

using namespace filament;
using namespace filament::math;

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

@implementation LPFilamentMetalBridge {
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
