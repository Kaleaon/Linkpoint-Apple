// Linkpoint for iOS — Canonical 83-slider Body Shape catalog.
//
// Pure-Swift catalog in LinkpointCore satisfying
// `BodyShapeEditorPolicy.tableIsValid(_:)` across all 9 categories
// (Body, Torso, Legs, Head, Eyes, Ears, Nose, Mouth, Chin) and
// preserving pinned visual parameter indices (`idxHeight = 25 / id 33`,
// `idxEggHead = 102 / id 646`) while excluding non-shape parameters
// such as `IDX_HOVER = 248 / id 11001`.

import Foundation

enum ShapeSliderCatalog {
    /// Canonical 83 editable `wearable="shape"` visual parameter specs
    /// spanning all 9 `BodyShapeEditorPolicy.shapeCategories`.
    static let canonicalSliders: [ShapeSliderSpec] = [
        // MARK: Body (4)

        ShapeSliderSpec(id: 33, paramIndex: 25, label: "Height", category: "Body", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 34, paramIndex: 26, label: "Body Thickness", category: "Body", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 637, paramIndex: 99, label: "Body Fat", category: "Body", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 80, paramIndex: 55, label: "Gender", category: "Body", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),

        // MARK: Torso (15)

        ShapeSliderSpec(id: 649, paramIndex: 105, label: "Torso Muscles", category: "Torso", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 683, paramIndex: 114, label: "Neck Thickness", category: "Torso", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 756, paramIndex: 135, label: "Neck Length", category: "Torso", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 36, paramIndex: 28, label: "Shoulders", category: "Torso", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 507, paramIndex: 79, label: "Breast Size", category: "Torso", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 508, paramIndex: 80, label: "Breast Buoyancy", category: "Torso", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 684, paramIndex: 115, label: "Breast Cleavage", category: "Torso", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 693, paramIndex: 120, label: "Arm Length", category: "Torso", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 675, paramIndex: 111, label: "Hand Size", category: "Torso", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 38, paramIndex: 30, label: "Torso Length", category: "Torso", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 676, paramIndex: 112, label: "Love Handles", category: "Torso", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 157, paramIndex: 68, label: "Belly Size", category: "Torso", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 105, paramIndex: 58, label: "Chest Male", category: "Torso", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 678, paramIndex: 113, label: "Torso Belly", category: "Torso", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 650, paramIndex: 106, label: "Pectorals", category: "Torso", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),

        // MARK: Legs (10)

        ShapeSliderSpec(id: 652, paramIndex: 107, label: "Leg Muscles", category: "Legs", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 692, paramIndex: 119, label: "Leg Length", category: "Legs", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 37, paramIndex: 29, label: "Hip Width", category: "Legs", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 842, paramIndex: 151, label: "Hip Length", category: "Legs", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 795, paramIndex: 141, label: "Butt Size", category: "Legs", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 753, paramIndex: 132, label: "Saddle Bags", category: "Legs", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 841, paramIndex: 150, label: "Knee Angle", category: "Legs", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 515, paramIndex: 83, label: "Foot Size", category: "Legs", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 754, paramIndex: 133, label: "Bow Legged", category: "Legs", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 653, paramIndex: 108, label: "Thigh Width", category: "Legs", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),

        // MARK: Head (10)

        ShapeSliderSpec(id: 682, paramIndex: 116, label: "Head Size", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 647, paramIndex: 103, label: "Head Stretch", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 193, paramIndex: 73, label: "Head Shape", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 646, paramIndex: 102, label: "Egg Head", category: "Head", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 773, paramIndex: 138, label: "Head Length", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 662, paramIndex: 109, label: "Face Shear", category: "Head", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 629, paramIndex: 95, label: "Forehead Angle", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 1, paramIndex: 0, label: "Brow Size", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 17, paramIndex: 14, label: "Upper Cheeks", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 16, paramIndex: 13, label: "Lower Cheeks", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),

        // MARK: Eyes (11)

        ShapeSliderSpec(id: 690, paramIndex: 118, label: "Eye Size", category: "Eyes", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 23, paramIndex: 19, label: "Eye Opening", category: "Eyes", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 196, paramIndex: 75, label: "Eye Spacing", category: "Eyes", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 24, paramIndex: 20, label: "Outer Eye Corner", category: "Eyes", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 880, paramIndex: 155, label: "Inner Eye Corner", category: "Eyes", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 769, paramIndex: 137, label: "Eye Depth", category: "Eyes", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 21, paramIndex: 17, label: "Upper Eyelid Fold", category: "Eyes", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 22, paramIndex: 18, label: "Eye Bags", category: "Eyes", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 765, paramIndex: 136, label: "Puffy Eyelids", category: "Eyes", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 518, paramIndex: 84, label: "Eyelash Length", category: "Eyes", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 664, paramIndex: 110, label: "Eye Pop", category: "Eyes", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),

        // MARK: Ears (5)

        ShapeSliderSpec(id: 35, paramIndex: 27, label: "Ear Size", category: "Ears", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 15, paramIndex: 12, label: "Ear Angle", category: "Ears", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 796, paramIndex: 142, label: "Attached Earlobes", category: "Ears", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 799, paramIndex: 143, label: "Ear Tips", category: "Ears", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 14, paramIndex: 11, label: "Ear Flare", category: "Ears", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),

        // MARK: Nose (11)

        ShapeSliderSpec(id: 2, paramIndex: 1, label: "Nose Size", category: "Nose", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 517, paramIndex: 85, label: "Nose Width", category: "Nose", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 4, paramIndex: 3, label: "Nostril Width", category: "Nose", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 759, paramIndex: 134, label: "Nostril Division", category: "Nose", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 758, paramIndex: 131, label: "Nose Thickness", category: "Nose", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 760, paramIndex: 139, label: "Upper Bridge", category: "Nose", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 761, paramIndex: 140, label: "Lower Bridge", category: "Nose", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 762, paramIndex: 144, label: "Bridge Width", category: "Nose", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 20, paramIndex: 16, label: "Nose Tip Angle", category: "Nose", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 19, paramIndex: 15, label: "Nose Tip Shape", category: "Nose", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 656, paramIndex: 104, label: "Crooked Nose", category: "Nose", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),

        // MARK: Mouth (9)

        ShapeSliderSpec(id: 155, paramIndex: 67, label: "Lip Width", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 505, paramIndex: 77, label: "Lip Fullness", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 506, paramIndex: 78, label: "Lip Thickness", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 764, paramIndex: 145, label: "Lip Ratio", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 659, paramIndex: 101, label: "Mouth Size", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 663, paramIndex: 117, label: "Mouth Position", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 658, paramIndex: 97, label: "Mouth Corner", category: "Mouth", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 156, paramIndex: 69, label: "Lip Cleft", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 665, paramIndex: 121, label: "Shift Mouth", category: "Mouth", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),

        // MARK: Chin (8)

        ShapeSliderSpec(id: 7, paramIndex: 6, label: "Chin Angle", category: "Chin", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 661, paramIndex: 100, label: "Jaw Shape", category: "Chin", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 185, paramIndex: 71, label: "Chin Depth", category: "Chin", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 660, paramIndex: 98, label: "Jaw Angle", category: "Chin", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 666, paramIndex: 122, label: "Jaw Jut", category: "Chin", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 12, paramIndex: 9, label: "Jowls", category: "Chin", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 18, paramIndex: 10, label: "Chin Cleft", category: "Chin", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 11, paramIndex: 8, label: "Upper Chin Cleft", category: "Chin", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
    ]

    /// Builds a neutral 249-byte `VisualParams` array initialized from
    /// each slider's `defaultNormalized` value.
    static func neutralVisualParams(
        sliders: [ShapeSliderSpec] = canonicalSliders
    ) -> [UInt8] {
        var bytes = [UInt8](repeating: 128, count: BodyShapeEditorPolicy.standardParamCount)
        for spec in sliders where bytes.indices.contains(spec.paramIndex) {
            bytes[spec.paramIndex] = normalizedToByte(spec.defaultNormalized)
        }
        return bytes
    }

    /// Applies parsed `LLWearable` float parameters onto a 249-byte
    /// `VisualParams` buffer using `BodyShapeEditorPolicy.wearableFloatToNormalized`.
    static func visualParams(
        from asset: SsaParsedWearableAsset,
        sliders: [ShapeSliderSpec] = canonicalSliders
    ) -> [UInt8] {
        var bytes = neutralVisualParams(sliders: sliders)
        for spec in sliders where bytes.indices.contains(spec.paramIndex) {
            if let raw = asset.parameters[spec.resolvedWearableParamId] {
                let normalized = BodyShapeEditorPolicy.wearableFloatToNormalized(
                    spec: spec,
                    value: Double(raw)
                )
                bytes[spec.paramIndex] = normalizedToByte(normalized)
            }
        }
        return bytes
    }

    /// Converts all editable sliders in a 249-byte `VisualParams` buffer
    /// into `[wearableParamId: Float]` for `SsaWearableAssetCodec.serializeShape`.
    static func wearableParameters(
        from visualParams: [UInt8],
        sliders: [ShapeSliderSpec] = canonicalSliders
    ) -> [Int: Float] {
        var result: [Int: Float] = [:]
        result.reserveCapacity(sliders.count)
        for spec in sliders {
            let normalized = BodyShapeEditorPolicy.readSlider(
                visualParams: visualParams,
                spec: spec
            )
            let floatValue = BodyShapeEditorPolicy.normalizedToWearableFloat(
                spec: spec,
                normalized: normalized
            )
            result[spec.resolvedWearableParamId] = Float(floatValue)
        }
        return result
    }

    static func normalizedToByte(_ normalized: Double) -> UInt8 {
        let clamped = min(max(normalized, 0.0), 1.0)
        return UInt8((clamped * 255.0).rounded())
    }
}
