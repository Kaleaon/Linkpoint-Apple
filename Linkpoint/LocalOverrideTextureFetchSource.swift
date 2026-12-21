// Linkpoint for iOS — Local-override TextureFetchSource decorator.
//
// Wraps any `TextureFetchSource` (such as `ViewerAssetTextureFetchSource`) and
// resolves synthetic local texture UUIDs directly from `LocalTextureRegistry`
// without ever issuing network requests or leaking synthetic UUIDs to HTTP
// `ViewerAsset` capabilities. Because Filament, Metal, and RealityKit all
// consume `TextureFetchSource`, wrapping at this boundary provides zero-cost
// local prim texture previews across every Apple render backend automatically.

import Foundation

/// Decorator conforming to `TextureFetchSource` that serves in-memory local
/// prim textures from `LocalTextureRegistry` before delegating non-local UUIDs
/// to the wrapped network fetch source.
final class LocalOverrideTextureFetchSource: TextureFetchSource {
    let wrapped: TextureFetchSource
    let registry: LocalTextureRegistry

    init(wrapped: TextureFetchSource, registry: LocalTextureRegistry) {
        self.wrapped = wrapped
        self.registry = registry
    }

    var maxDimension: Int {
        max(wrapped.maxDimension, registry.maxDimension)
    }

    func peek(id: UUID) -> PooledTextureData? {
        if LocalTextureRegistry.isLocalTextureId(id) {
            return registry.resolveTextureData(id: id)
        }
        return wrapped.peek(id: id)
    }

    func peekMip(id: UUID) -> PooledTextureData? {
        if LocalTextureRegistry.isLocalTextureId(id) {
            return registry.resolveTextureData(id: id)
        }
        return wrapped.peekMip(id: id)
    }

    func hasAny(id: UUID) -> Bool {
        if LocalTextureRegistry.isLocalTextureId(id) {
            return registry.resolveTextureData(id: id) != nil
        }
        return wrapped.hasAny(id: id)
    }

    func release(id: UUID) {
        // Local textures are owned by `LocalTextureRegistry` for the session
        // and evicted explicitly on revert, region change, or disconnect.
        if LocalTextureRegistry.isLocalTextureId(id) {
            return
        }
        wrapped.release(id: id)
    }

    func releaseMip(id: UUID) {
        if LocalTextureRegistry.isLocalTextureId(id) {
            return
        }
        wrapped.releaseMip(id: id)
    }

    @discardableResult
    func observeFullAsync(
        id: UUID,
        targetMaxDimension: Int,
        highPriority: Bool,
        onReady: @escaping (PooledTextureData) -> Void,
        onFailed: @escaping () -> Void
    ) -> Bool {
        if LocalTextureRegistry.isLocalTextureId(id) {
            if let localData = registry.resolveTextureData(id: id) {
                onReady(localData)
                return true
            }
            onFailed()
            return false
        }
        return wrapped.observeFullAsync(
            id: id,
            targetMaxDimension: targetMaxDimension,
            highPriority: highPriority,
            onReady: onReady,
            onFailed: onFailed
        )
    }

    @discardableResult
    func observeMipAsync(
        id: UUID,
        targetMaxDimension: Int,
        onReady: @escaping (PooledTextureData) -> Void,
        onFailed: @escaping () -> Void
    ) -> Bool {
        if LocalTextureRegistry.isLocalTextureId(id) {
            if let localData = registry.resolveTextureData(id: id) {
                onReady(localData)
                return true
            }
            onFailed()
            return false
        }
        return wrapped.observeMipAsync(
            id: id,
            targetMaxDimension: targetMaxDimension,
            onReady: onReady,
            onFailed: onFailed
        )
    }
}
