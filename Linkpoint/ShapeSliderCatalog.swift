// Linkpoint for iOS — Canonical 83-slider Body Shape catalog.
//
// Pure-Swift catalog in LinkpointCore satisfying
// `BodyShapeEditorPolicy.tableIsValid(_:)` across all 9 categories
// (Body, Torso, Legs, Head, Eyes, Ears, Nose, Mouth, Chin).
//
// Session 1813 catalog-vs-wire audit: paramIndex is the
// avatar_lad.xml group="0" WIRE index (ID-sorted, 0...248),
// regenerated verbatim from Android shape_params.json
// @9564936b (tools/generate_shape_params.py over official
// avatar_lad.xml): all 83 wearable="shape" sliders incl.
// Gender id 80 / wire 31, Package id 879 / wire 209 and
// Hover id 11001 / wire 248, with true labels, ranges and
// defaults. The previous hand table had 65/83 indices off
// the wire (Gender at 55), 10 non-wire slider ids, and 6
// paramIndex collisions with the (wire-correct) non-shape
// catalog, so slider edits wrote the wrong appearance
// bytes. Non-shape sliders below were already wire-exact
// (70/70) and are unchanged.

import Foundation

enum ShapeSliderCatalog {
    /// Canonical 83 editable `wearable="shape"` visual parameter specs
    /// spanning all 9 `BodyShapeEditorPolicy.shapeCategories`.
    static let canonicalSliders: [ShapeSliderSpec] = [
        // MARK: Body (5)

        ShapeSliderSpec(id: 33, paramIndex: 25, label: "Height", category: "Body", defaultNormalized: 0.534884, valueMin: -2.3, valueMax: 2.0),
        ShapeSliderSpec(id: 34, paramIndex: 26, label: "Body Thickness", category: "Body", defaultNormalized: 0.318182, valueMin: -0.7, valueMax: 1.5),
        ShapeSliderSpec(id: 80, paramIndex: 31, label: "Gender (Male)", category: "Body", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 637, paramIndex: 100, label: "Body Fat", category: "Body", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 11001, paramIndex: 248, label: "Hover", category: "Body", defaultNormalized: 0.5, valueMin: -2.0, valueMax: 2.0),

        // MARK: Torso (14)

        ShapeSliderSpec(id: 36, paramIndex: 28, label: "Shoulders", category: "Torso", defaultNormalized: 0.40625, valueMin: -1.8, valueMax: 1.4),
        ShapeSliderSpec(id: 38, paramIndex: 30, label: "Torso Length", category: "Torso", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 105, paramIndex: 35, label: "Breast Size", category: "Torso", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 157, paramIndex: 60, label: "Belly Size", category: "Torso", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 507, paramIndex: 80, label: "Breast Buoyancy", category: "Torso", defaultNormalized: 0.428571, valueMin: -1.5, valueMax: 2.0),
        ShapeSliderSpec(id: 649, paramIndex: 104, label: "Torso Muscles (Female)", category: "Torso", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 675, paramIndex: 116, label: "Hand Size", category: "Torso", defaultNormalized: 0.5, valueMin: -0.3, valueMax: 0.3),
        ShapeSliderSpec(id: 676, paramIndex: 117, label: "Love Handles", category: "Torso", defaultNormalized: 0.333333, valueMin: -1.0, valueMax: 2.0),
        ShapeSliderSpec(id: 678, paramIndex: 118, label: "Torso Muscles (Male)", category: "Torso", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 683, paramIndex: 120, label: "Neck Thickness", category: "Torso", defaultNormalized: 0.416667, valueMin: -0.4, valueMax: 0.2),
        ShapeSliderSpec(id: 684, paramIndex: 121, label: "Breast Cleavage", category: "Torso", defaultNormalized: 0.1875, valueMin: -0.3, valueMax: 1.3),
        ShapeSliderSpec(id: 685, paramIndex: 122, label: "Pectorals", category: "Torso", defaultNormalized: 0.3125, valueMin: -0.5, valueMax: 1.1),
        ShapeSliderSpec(id: 693, paramIndex: 125, label: "Arm Length", category: "Torso", defaultNormalized: 0.8, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 756, paramIndex: 147, label: "Neck Length", category: "Torso", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),

        // MARK: Legs (9)

        ShapeSliderSpec(id: 37, paramIndex: 29, label: "Hip Width", category: "Legs", defaultNormalized: 0.533333, valueMin: -3.2, valueMax: 2.8),
        ShapeSliderSpec(id: 515, paramIndex: 84, label: "Foot Size", category: "Legs", defaultNormalized: 0.25, valueMin: -1.0, valueMax: 3.0),
        ShapeSliderSpec(id: 652, paramIndex: 106, label: "Leg Muscles", category: "Legs", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 692, paramIndex: 124, label: "Leg Length", category: "Legs", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 753, paramIndex: 144, label: "Saddle Bags", category: "Legs", defaultNormalized: 0.142857, valueMin: -0.5, valueMax: 3.0),
        ShapeSliderSpec(id: 795, paramIndex: 164, label: "Butt Size", category: "Legs", defaultNormalized: 0.25, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 841, paramIndex: 199, label: "Knee Angle", category: "Legs", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 842, paramIndex: 200, label: "Hip Length", category: "Legs", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 879, paramIndex: 209, label: "Package", category: "Legs", defaultNormalized: 0.2, valueMin: -0.5, valueMax: 2.0),

        // MARK: Head (11)

        ShapeSliderSpec(id: 1, paramIndex: 0, label: "Brow Size", category: "Head", defaultNormalized: 0.130435, valueMin: -0.3, valueMax: 2.0),
        ShapeSliderSpec(id: 10, paramIndex: 7, label: "Lower Cheeks", category: "Head", defaultNormalized: 0.333333, valueMin: -1.5, valueMax: 3.0),
        ShapeSliderSpec(id: 14, paramIndex: 11, label: "Cheek Bones", category: "Head", defaultNormalized: 0.333333, valueMin: -0.5, valueMax: 1.0),
        ShapeSliderSpec(id: 18, paramIndex: 15, label: "Upper Cheeks", category: "Head", defaultNormalized: 0.375, valueMin: -1.5, valueMax: 2.5),
        ShapeSliderSpec(id: 193, paramIndex: 74, label: "Head Shape", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 629, paramIndex: 99, label: "Forehead Angle", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 646, paramIndex: 102, label: "Egg Head", category: "Head", defaultNormalized: 0.565217, valueMin: -1.3, valueMax: 1.0),
        ShapeSliderSpec(id: 647, paramIndex: 103, label: "Head Stretch", category: "Head", defaultNormalized: 0.333333, valueMin: -0.5, valueMax: 1.0),
        ShapeSliderSpec(id: 662, paramIndex: 111, label: "Face Shear", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 682, paramIndex: 119, label: "Head Size", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 773, paramIndex: 157, label: "Head Length", category: "Head", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),

        // MARK: Eyes (11)

        ShapeSliderSpec(id: 21, paramIndex: 18, label: "Upper Eyelid Fold", category: "Eyes", defaultNormalized: 0.133333, valueMin: -0.2, valueMax: 1.3),
        ShapeSliderSpec(id: 23, paramIndex: 20, label: "Eye Bags", category: "Eyes", defaultNormalized: 0.25, valueMin: -0.5, valueMax: 1.5),
        ShapeSliderSpec(id: 24, paramIndex: 21, label: "Eye Opening", category: "Eyes", defaultNormalized: 0.428571, valueMin: -1.5, valueMax: 2.0),
        ShapeSliderSpec(id: 196, paramIndex: 75, label: "Eye Spacing", category: "Eyes", defaultNormalized: 0.666667, valueMin: -2.0, valueMax: 1.0),
        ShapeSliderSpec(id: 518, paramIndex: 86, label: "Eyelash Length", category: "Eyes", defaultNormalized: 0.166667, valueMin: -0.3, valueMax: 1.5),
        ShapeSliderSpec(id: 650, paramIndex: 105, label: "Outer Eye Corner", category: "Eyes", defaultNormalized: 0.52, valueMin: -1.3, valueMax: 1.2),
        ShapeSliderSpec(id: 664, paramIndex: 113, label: "Eye Pop", category: "Eyes", defaultNormalized: 0.5, valueMin: -1.3, valueMax: 1.3),
        ShapeSliderSpec(id: 690, paramIndex: 123, label: "Eye Size", category: "Eyes", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 765, paramIndex: 155, label: "Puffy Eyelids", category: "Eyes", defaultNormalized: 0.107143, valueMin: -0.3, valueMax: 2.5),
        ShapeSliderSpec(id: 769, paramIndex: 156, label: "Eye Depth", category: "Eyes", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 880, paramIndex: 210, label: "Inner Eye Corner", category: "Eyes", defaultNormalized: 0.52, valueMin: -1.3, valueMax: 1.2),

        // MARK: Ears (4)

        ShapeSliderSpec(id: 15, paramIndex: 12, label: "Ear Angle", category: "Ears", defaultNormalized: 0.25, valueMin: -0.5, valueMax: 1.5),
        ShapeSliderSpec(id: 22, paramIndex: 19, label: "Attached Earlobes", category: "Ears", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 35, paramIndex: 27, label: "Ear Size", category: "Ears", defaultNormalized: 0.333333, valueMin: -1.0, valueMax: 2.0),
        ShapeSliderSpec(id: 796, paramIndex: 165, label: "Ear Tips", category: "Ears", defaultNormalized: 0.117647, valueMin: -0.4, valueMax: 3.0),

        // MARK: Nose (11)

        ShapeSliderSpec(id: 2, paramIndex: 1, label: "Nose Size", category: "Nose", defaultNormalized: 0.242424, valueMin: -0.8, valueMax: 2.5),
        ShapeSliderSpec(id: 4, paramIndex: 2, label: "Nostril Width", category: "Nose", defaultNormalized: 0.333333, valueMin: -0.5, valueMax: 1.0),
        ShapeSliderSpec(id: 6, paramIndex: 4, label: "Nose Tip Shape", category: "Nose", defaultNormalized: 0.230769, valueMin: -0.3, valueMax: 1.0),
        ShapeSliderSpec(id: 11, paramIndex: 8, label: "Upper Bridge", category: "Nose", defaultNormalized: 0.25, valueMin: -0.5, valueMax: 1.5),
        ShapeSliderSpec(id: 19, paramIndex: 16, label: "Nose Tip Angle", category: "Nose", defaultNormalized: 0.6, valueMin: -1.5, valueMax: 1.0),
        ShapeSliderSpec(id: 20, paramIndex: 17, label: "Nose Thickness", category: "Nose", defaultNormalized: 0.25, valueMin: -0.5, valueMax: 1.5),
        ShapeSliderSpec(id: 27, paramIndex: 23, label: "Bridge Width", category: "Nose", defaultNormalized: 0.52, valueMin: -1.3, valueMax: 1.2),
        ShapeSliderSpec(id: 517, paramIndex: 85, label: "Nose Width", category: "Nose", defaultNormalized: 0.333333, valueMin: -0.5, valueMax: 1.0),
        ShapeSliderSpec(id: 656, paramIndex: 109, label: "Crooked Nose", category: "Nose", defaultNormalized: 0.5, valueMin: -2.0, valueMax: 2.0),
        ShapeSliderSpec(id: 758, paramIndex: 149, label: "Lower Bridge", category: "Nose", defaultNormalized: 0.5, valueMin: -1.5, valueMax: 1.5),
        ShapeSliderSpec(id: 759, paramIndex: 150, label: "Nostril Division", category: "Nose", defaultNormalized: 0.6, valueMin: -1.0, valueMax: 1.5),

        // MARK: Mouth (9)

        ShapeSliderSpec(id: 25, paramIndex: 22, label: "Lip Cleft", category: "Mouth", defaultNormalized: 0.347826, valueMin: -0.8, valueMax: 1.5),
        ShapeSliderSpec(id: 155, paramIndex: 59, label: "Lip Width", category: "Mouth", defaultNormalized: 0.409091, valueMin: -0.9, valueMax: 1.3),
        ShapeSliderSpec(id: 505, paramIndex: 78, label: "Lip Thickness", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 506, paramIndex: 79, label: "Mouth Position", category: "Mouth", defaultNormalized: 0.5, valueMin: -2.0, valueMax: 2.0),
        ShapeSliderSpec(id: 653, paramIndex: 107, label: "Lip Fullness", category: "Mouth", defaultNormalized: 0.333333, valueMin: -1.0, valueMax: 2.0),
        ShapeSliderSpec(id: 659, paramIndex: 110, label: "Mouth Corner", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),
        ShapeSliderSpec(id: 663, paramIndex: 112, label: "Shift Mouth", category: "Mouth", defaultNormalized: 0.5, valueMin: -2.0, valueMax: 2.0),
        ShapeSliderSpec(id: 764, paramIndex: 154, label: "Lip Cleft Depth", category: "Mouth", defaultNormalized: 0.294118, valueMin: -0.5, valueMax: 1.2),
        ShapeSliderSpec(id: 799, paramIndex: 166, label: "Lip Ratio", category: "Mouth", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0),

        // MARK: Chin (9)

        ShapeSliderSpec(id: 5, paramIndex: 3, label: "Chin Cleft", category: "Chin", defaultNormalized: 0.090909, valueMin: -0.1, valueMax: 1.0),
        ShapeSliderSpec(id: 7, paramIndex: 5, label: "Chin Angle", category: "Chin", defaultNormalized: 0.5, valueMin: -0.5, valueMax: 0.5),
        ShapeSliderSpec(id: 8, paramIndex: 6, label: "Chin-Neck", category: "Chin", defaultNormalized: 0.25, valueMin: -0.5, valueMax: 1.5),
        ShapeSliderSpec(id: 12, paramIndex: 9, label: "Jowls", category: "Chin", defaultNormalized: 0.166667, valueMin: -0.5, valueMax: 2.5),
        ShapeSliderSpec(id: 13, paramIndex: 10, label: "Upper Chin Cleft", category: "Chin", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.5),
        ShapeSliderSpec(id: 17, paramIndex: 14, label: "Jaw Shape", category: "Chin", defaultNormalized: 0.333333, valueMin: -0.5, valueMax: 1.0),
        ShapeSliderSpec(id: 185, paramIndex: 72, label: "Chin Depth", category: "Chin", defaultNormalized: 0.5, valueMin: -1.0, valueMax: 1.0),
        ShapeSliderSpec(id: 665, paramIndex: 114, label: "Jaw Jut", category: "Chin", defaultNormalized: 0.5, valueMin: -2.0, valueMax: 2.0),
        ShapeSliderSpec(id: 760, paramIndex: 151, label: "Jaw Angle", category: "Chin", defaultNormalized: 0.375, valueMin: -1.2, valueMax: 2.0),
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

    /// Returns the canonical shape sliders matching `category`.
    static func sliders(forCategory category: String) -> [ShapeSliderSpec] {
        BodyShapeEditorPolicy.slidersForCategory(category, in: canonicalSliders)
    }

    // MARK: - Unified 17-Wearable Catalog (Sex-Tagged Sliders, Tints, Textures, Alpha)

    /// RGB color tint triple in normalized `[0, 1]` range.
    struct WearableTintRGB: Equatable {
        var red: Double
        var green: Double
        var blue: Double

        static let white = WearableTintRGB(red: 1.0, green: 1.0, blue: 1.0)

        var clamped: WearableTintRGB {
            WearableTintRGB(
                red: Self.clampChannel(red),
                green: Self.clampChannel(green),
                blue: Self.clampChannel(blue)
            )
        }

        private static func clampChannel(_ value: Double) -> Double {
            guard value.isFinite else { return 1.0 }
            return min(max(value, 0.0), 1.0)
        }

        // MARK: Mirror cycle 1123 — unified tint picker policy
        // (Android ec6e03d8 WearableColorTintUi/BodyShapeEditorState,
        // translated to iOS parameters: the sheet host presents this
        // in a single-window touch sheet with 44pt targets and safe
        // areas; the policy itself is presentation-free.)

        /// Quantized 8-bit channel, matching the wire byte the tint
        /// will actually bake to. Non-finite channels quantize as
        /// white, consistent with `clamped`.
        static func quantizedByte(_ value: Double) -> Int {
            Int((clampChannel(value) * 255.0).rounded())
        }

        /// Uppercase `#RRGGBB` for the quantized tint.
        var hexString: String {
            String(
                format: "#%02X%02X%02X",
                Self.quantizedByte(red),
                Self.quantizedByte(green),
                Self.quantizedByte(blue)
            )
        }

        /// Parses `#RGB`, `RGB`, `#RRGGBB` or `RRGGBB` (surrounding
        /// whitespace ignored). Strictly hex digits only — signs,
        /// `0x` prefixes and other lengths are rejected, never
        /// partially parsed.
        static func parseHex(_ raw: String) -> WearableTintRGB? {
            var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasPrefix("#") { text.removeFirst() }
            guard text.count == 3 || text.count == 6,
                  text.allSatisfy({ $0.isHexDigit }) else { return nil }
            let expanded = text.count == 3
                ? text.map { "\($0)\($0)" }.joined()
                : text
            guard let value = Int(expanded, radix: 16) else { return nil }
            return WearableTintRGB(
                red: Double((value >> 16) & 0xFF) / 255.0,
                green: Double((value >> 8) & 0xFF) / 255.0,
                blue: Double(value & 0xFF) / 255.0
            )
        }

        /// True when both tints bake to the same wire bytes, even if
        /// their raw channels differ below one quantization step.
        func matchesQuantized(_ other: WearableTintRGB) -> Bool {
            Self.quantizedByte(red) == Self.quantizedByte(other.red)
                && Self.quantizedByte(green) == Self.quantizedByte(other.green)
                && Self.quantizedByte(blue) == Self.quantizedByte(other.blue)
        }

        /// HSV form for slider presentation: hue in degrees
        /// `[0, 360)`, saturation and value in `[0, 1]`.
        struct HSV: Equatable {
            var hue: Double
            var saturation: Double
            var value: Double
        }

        var hsv: HSV {
            let c = clamped
            let maxChannel = max(c.red, c.green, c.blue)
            let minChannel = min(c.red, c.green, c.blue)
            let delta = maxChannel - minChannel
            var hue: Double
            if delta <= 1e-9 {
                hue = 0
            } else if maxChannel == c.red {
                hue = 60.0 * ((c.green - c.blue) / delta)
                    .truncatingRemainder(dividingBy: 6.0)
            } else if maxChannel == c.green {
                hue = 60.0 * (((c.blue - c.red) / delta) + 2.0)
            } else {
                hue = 60.0 * (((c.red - c.green) / delta) + 4.0)
            }
            if hue < 0 { hue += 360.0 }
            let saturation = maxChannel <= 1e-9 ? 0 : delta / maxChannel
            return HSV(hue: hue, saturation: saturation, value: maxChannel)
        }

        /// Inverse of `hsv`; hue wraps, saturation/value clamp, and
        /// non-finite input degrades to white via `clamped`.
        static func fromHSV(_ hsv: HSV) -> WearableTintRGB {
            guard hsv.hue.isFinite, hsv.saturation.isFinite, hsv.value.isFinite else {
                return .white
            }
            let hue = hsv.hue.truncatingRemainder(dividingBy: 360.0)
            let h = hue < 0 ? hue + 360.0 : hue
            let s = min(max(hsv.saturation, 0.0), 1.0)
            let v = min(max(hsv.value, 0.0), 1.0)
            let chroma = v * s
            let x = chroma * (1.0 - abs((h / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
            let m = v - chroma
            let sector: (Double, Double, Double)
            switch h {
            case ..<60.0: sector = (chroma, x, 0)
            case ..<120.0: sector = (x, chroma, 0)
            case ..<180.0: sector = (0, chroma, x)
            case ..<240.0: sector = (0, x, chroma)
            case ..<300.0: sector = (x, 0, chroma)
            default: sector = (chroma, 0, x)
            }
            return WearableTintRGB(
                red: sector.0 + m, green: sector.1 + m, blue: sector.2 + m
            ).clamped
        }

        /// One-tap quick swatch; `key` is the stable localization /
        /// accessibility-identifier suffix, never display copy.
        struct QuickSwatch: Equatable {
            let key: String
            let rgb: WearableTintRGB
        }

        /// The eight quick swatches shared with Android's picker, in
        /// presentation order.
        static let quickSwatches: [QuickSwatch] = [
            QuickSwatch(key: "white", rgb: WearableTintRGB(red: 1.0, green: 1.0, blue: 1.0)),
            QuickSwatch(key: "silver", rgb: WearableTintRGB(red: 0.75, green: 0.75, blue: 0.75)),
            QuickSwatch(key: "charcoal", rgb: WearableTintRGB(red: 0.20, green: 0.20, blue: 0.20)),
            QuickSwatch(key: "black", rgb: WearableTintRGB(red: 0.0, green: 0.0, blue: 0.0)),
            QuickSwatch(key: "crimson", rgb: WearableTintRGB(red: 0.85, green: 0.15, blue: 0.20)),
            QuickSwatch(key: "amber", rgb: WearableTintRGB(red: 0.95, green: 0.65, blue: 0.15)),
            QuickSwatch(key: "emerald", rgb: WearableTintRGB(red: 0.15, green: 0.65, blue: 0.35)),
            QuickSwatch(key: "cobalt", rgb: WearableTintRGB(red: 0.15, green: 0.40, blue: 0.85)),
        ]

        /// Reset policy: a draft that differs (quantized) from the
        /// saved tint resets to the saved tint; a saved tint that is
        /// itself non-white then resets to untinted white; already
        /// at the reset target returns nil so the host disables the
        /// reset control instead of offering a no-op.
        static func resetTarget(
            current: WearableTintRGB,
            saved: WearableTintRGB?
        ) -> WearableTintRGB? {
            if let saved, !current.matchesQuantized(saved) {
                return saved.clamped
            }
            if !current.matchesQuantized(.white) {
                return .white
            }
            return nil
        }
    }

    /// Standard Second Life / Firestorm wearable color tint swatch bound to
    /// its `avatar_lad.xml` RGB visual parameter IDs (and optional wire indices).
    struct WearableTintSpec: Equatable {
        let slotCode: Int
        let label: String
        let redParamId: Int
        let greenParamId: Int
        let blueParamId: Int
        let redWireIndex: Int?
        let greenWireIndex: Int?
        let blueWireIndex: Int?

        func readRGB(from wearable: CanonicalWearable) -> WearableTintRGB {
            let r = wearable.parameterValue(redParamId).map(Double.init) ?? 1.0
            let g = wearable.parameterValue(greenParamId).map(Double.init) ?? 1.0
            let b = wearable.parameterValue(blueParamId).map(Double.init) ?? 1.0
            return WearableTintRGB(red: r, green: g, blue: b).clamped
        }

        func readRGB(from wearable: CanonicalWearable?, visualParams: [UInt8]) -> WearableTintRGB {
            if let wearable {
                let hasAny = wearable.parameterValue(redParamId) != nil
                    || wearable.parameterValue(greenParamId) != nil
                    || wearable.parameterValue(blueParamId) != nil
                if hasAny {
                    return readRGB(from: wearable)
                }
            }
            let r = redWireIndex.flatMap { visualParams.indices.contains($0) ? Double(visualParams[$0]) / 255.0 : nil } ?? 1.0
            let g = greenWireIndex.flatMap { visualParams.indices.contains($0) ? Double(visualParams[$0]) / 255.0 : nil } ?? 1.0
            let b = blueWireIndex.flatMap { visualParams.indices.contains($0) ? Double(visualParams[$0]) / 255.0 : nil } ?? 1.0
            return WearableTintRGB(red: r, green: g, blue: b).clamped
        }

        func applyRGB(_ rgb: WearableTintRGB, to wearable: CanonicalWearable) -> CanonicalWearable {
            let clamped = rgb.clamped
            return wearable
                .withParameter(redParamId, Float(clamped.red))
                .withParameter(greenParamId, Float(clamped.green))
                .withParameter(blueParamId, Float(clamped.blue))
        }

        func applyRGBToVisualParams(_ rgb: WearableTintRGB, base: [UInt8]) -> [UInt8] {
            var out = WearableCodecPolicy.ensureStandardParamArray(base)
            let clamped = rgb.clamped
            if let rIdx = redWireIndex, out.indices.contains(rIdx) {
                out[rIdx] = ShapeSliderCatalog.normalizedToByte(clamped.red)
            }
            if let gIdx = greenWireIndex, out.indices.contains(gIdx) {
                out[gIdx] = ShapeSliderCatalog.normalizedToByte(clamped.green)
            }
            if let bIdx = blueWireIndex, out.indices.contains(bIdx) {
                out[bIdx] = ShapeSliderCatalog.normalizedToByte(clamped.blue)
            }
            return out
        }
    }

    /// All 11 standard wearable color tint swatches matching Firestorm `ColorSwatchCtrls`
    /// and `avatar_lad.xml` RGB parameter IDs.
    static let wearableTintSpecs: [WearableTintSpec] = [
        WearableTintSpec(slotCode: 4, label: "Shirt Tint", redParamId: 803, greenParamId: 804, blueParamId: 805, redWireIndex: 170, greenWireIndex: 171, blueWireIndex: 172),
        WearableTintSpec(slotCode: 5, label: "Pants Tint", redParamId: 806, greenParamId: 807, blueParamId: 808, redWireIndex: 173, greenWireIndex: 174, blueWireIndex: 175),
        WearableTintSpec(slotCode: 6, label: "Shoes Tint", redParamId: 812, greenParamId: 813, blueParamId: 817, redWireIndex: 176, greenWireIndex: 177, blueWireIndex: 181),
        WearableTintSpec(slotCode: 7, label: "Socks Tint", redParamId: 818, greenParamId: 819, blueParamId: 820, redWireIndex: 182, greenWireIndex: 183, blueWireIndex: 184),
        WearableTintSpec(slotCode: 8, label: "Jacket Tint", redParamId: 834, greenParamId: 835, blueParamId: 836, redWireIndex: 195, greenWireIndex: 196, blueWireIndex: 197),
        WearableTintSpec(slotCode: 9, label: "Gloves Tint", redParamId: 827, greenParamId: 829, blueParamId: 830, redWireIndex: 191, greenWireIndex: 193, blueWireIndex: 194),
        WearableTintSpec(slotCode: 10, label: "Undershirt Tint", redParamId: 821, greenParamId: 822, blueParamId: 823, redWireIndex: 185, greenWireIndex: 186, blueWireIndex: 187),
        WearableTintSpec(slotCode: 11, label: "Underpants Tint", redParamId: 824, greenParamId: 825, blueParamId: 826, redWireIndex: 188, greenWireIndex: 189, blueWireIndex: 190),
        WearableTintSpec(slotCode: 12, label: "Skirt Tint", redParamId: 921, greenParamId: 922, blueParamId: 923, redWireIndex: 211, greenWireIndex: 212, blueWireIndex: 213),
        WearableTintSpec(slotCode: 14, label: "Tattoo Tint", redParamId: 1071, greenParamId: 1072, blueParamId: 1073, redWireIndex: nil, greenWireIndex: nil, blueWireIndex: nil),
        WearableTintSpec(slotCode: 16, label: "Universal BoM Tint", redParamId: 1200, greenParamId: 1201, blueParamId: 1202, redWireIndex: nil, greenWireIndex: nil, blueWireIndex: nil),
    ]

    static func tintSpec(forSlotCode slotCode: Int) -> WearableTintSpec? {
        wearableTintSpecs.first { $0.slotCode == slotCode }
    }

    private static let femaleOnlyShapeParamIds: Set<Int> = [105, 507, 649, 684]
    private static let maleOnlyShapeParamIds: Set<Int> = [678, 685, 879]

    /// All 83 canonical Shape sliders wrapped as `SexTaggedSlider` entries.
    static let sexTaggedShapeSliders: [SexTaggedSlider] = canonicalSliders.map { spec in
        let sex: SliderSex
        if femaleOnlyShapeParamIds.contains(spec.id) {
            sex = .female
        } else if maleOnlyShapeParamIds.contains(spec.id) {
            sex = .male
        } else {
            sex = .unisex
        }
        return SexTaggedSlider(
            wearable: WearableSliderSpec(spec: spec, wearableTypeCode: 0),
            sex: sex
        )
    }

    private static func makeSlider(
        id: Int,
        paramIndex: Int,
        label: String,
        category: String,
        defaultNormalized: Double,
        valueMin: Double,
        valueMax: Double,
        wearableTypeCode: Int,
        sex: SliderSex = .unisex
    ) -> SexTaggedSlider {
        SexTaggedSlider(
            wearable: WearableSliderSpec(
                spec: ShapeSliderSpec(
                    id: id,
                    paramIndex: paramIndex,
                    label: label,
                    category: category,
                    defaultNormalized: defaultNormalized,
                    wearableParamId: id,
                    valueMin: valueMin,
                    valueMax: valueMax
                ),
                wearableTypeCode: wearableTypeCode
            ),
            sex: sex
        )
    }

    /// Verified non-shape `avatar_lad.xml` slider catalog covering Skin, Hair,
    /// Eyes, system clothing, Skirt, and Physics with true bounds and sex tags.
    static let nonShapeSliders: [SexTaggedSlider] = [
        // MARK: Skin (slot 1)

        makeSlider(id: 110, paramIndex: 37, label: "Skin Color", category: "Skin Pigment", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 0.1, wearableTypeCode: 1),
        makeSlider(id: 111, paramIndex: 38, label: "Pigment", category: "Skin Pigment", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 1),
        makeSlider(id: 108, paramIndex: 36, label: "Skin Tone Hue", category: "Skin Pigment", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 1),
        makeSlider(id: 116, paramIndex: 43, label: "Rosy Complexion", category: "Facial Detail", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 1),
        makeSlider(id: 117, paramIndex: 44, label: "Lip Pinkness", category: "Facial Detail", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 1),
        makeSlider(id: 165, paramIndex: 62, label: "Freckles", category: "Facial Detail", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 1),
        makeSlider(id: 775, paramIndex: 158, label: "Body Freckles", category: "Skin Pigment", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 1),
        makeSlider(id: 701, paramIndex: 127, label: "Lipstick", category: "Facial Detail", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 0.9, wearableTypeCode: 1),
        makeSlider(id: 702, paramIndex: 128, label: "Lipgloss", category: "Facial Detail", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 1),
        makeSlider(id: 703, paramIndex: 129, label: "Eyeliner", category: "Facial Detail", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 1),
        makeSlider(id: 704, paramIndex: 130, label: "Blush", category: "Facial Detail", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 0.9, wearableTypeCode: 1),

        // MARK: Hair (slot 2)

        makeSlider(id: 113, paramIndex: 40, label: "Red Hair", category: "Hair Color", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 114, paramIndex: 41, label: "Blonde Hair", category: "Hair Color", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 115, paramIndex: 42, label: "White Hair", category: "Hair Color", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 763, paramIndex: 153, label: "Hair Volume", category: "Hair Style", defaultNormalized: 0.55, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 130, paramIndex: 46, label: "Front Fringe", category: "Hair Style", defaultNormalized: 0.45, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 131, paramIndex: 47, label: "Side Fringe", category: "Hair Style", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 132, paramIndex: 48, label: "Back Fringe", category: "Hair Style", defaultNormalized: 0.39, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 133, paramIndex: 49, label: "Hair Front", category: "Hair Style", defaultNormalized: 0.25, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 134, paramIndex: 50, label: "Hair Sides", category: "Hair Style", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 750, paramIndex: 142, label: "Eyebrow Density", category: "Eyebrows", defaultNormalized: 0.7, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2),
        makeSlider(id: 166, paramIndex: 63, label: "Facial Hair Thickness", category: "Facial Hair", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2, sex: .male),
        makeSlider(id: 167, paramIndex: 64, label: "Sideburns", category: "Facial Hair", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2, sex: .male),
        makeSlider(id: 168, paramIndex: 65, label: "Mustache", category: "Facial Hair", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2, sex: .male),
        makeSlider(id: 169, paramIndex: 66, label: "Soul Patch", category: "Facial Hair", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2, sex: .male),
        makeSlider(id: 752, paramIndex: 143, label: "Chin Curtains", category: "Facial Hair", defaultNormalized: 0.5, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 2, sex: .male),

        // MARK: Eyes (slot 3)

        makeSlider(id: 98, paramIndex: 33, label: "Eye Lightness", category: "Eye Pigment", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 3),
        makeSlider(id: 99, paramIndex: 34, label: "Eye Color", category: "Eye Pigment", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 3),

        // MARK: Shirt (slot 4)

        makeSlider(id: 800, paramIndex: 167, label: "Sleeve Length", category: "Shirt Fit", defaultNormalized: 0.89, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 4),
        makeSlider(id: 801, paramIndex: 168, label: "Bottom Length", category: "Shirt Fit", defaultNormalized: 1.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 4),
        makeSlider(id: 802, paramIndex: 169, label: "Collar Front", category: "Shirt Fit", defaultNormalized: 0.78, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 4),
        makeSlider(id: 781, paramIndex: 161, label: "Collar Back", category: "Shirt Fit", defaultNormalized: 0.78, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 4),
        makeSlider(id: 828, paramIndex: 192, label: "Shirt Fit", category: "Shirt Fit", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 4),

        // MARK: Pants (slot 5)

        makeSlider(id: 815, paramIndex: 179, label: "Pants Length", category: "Pants Fit", defaultNormalized: 0.8, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 5),
        makeSlider(id: 814, paramIndex: 178, label: "Waist Height", category: "Pants Fit", defaultNormalized: 1.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 5),
        makeSlider(id: 816, paramIndex: 180, label: "Pants Fit", category: "Pants Fit", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 5),

        // MARK: Shoes (slot 6)

        makeSlider(id: 654, paramIndex: 108, label: "Toe Thickness", category: "Shoes Fit", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 2.0, wearableTypeCode: 6),
        makeSlider(id: 616, paramIndex: 94, label: "Shoe Height", category: "Shoes Fit", defaultNormalized: 0.1, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 6),
        makeSlider(id: 198, paramIndex: 76, label: "Heel Height", category: "Shoes Fit", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 6),
        makeSlider(id: 503, paramIndex: 77, label: "Platform Height", category: "Shoes Fit", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 6),

        // MARK: Socks (slot 7)

        makeSlider(id: 617, paramIndex: 95, label: "Socks Length", category: "Socks Fit", defaultNormalized: 0.35, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 7),

        // MARK: Jacket (slot 8)

        makeSlider(id: 606, paramIndex: 90, label: "Sleeve Length", category: "Jacket Fit", defaultNormalized: 0.8, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 8),
        makeSlider(id: 607, paramIndex: 91, label: "Collar Front", category: "Jacket Fit", defaultNormalized: 0.8, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 8),
        makeSlider(id: 608, paramIndex: 92, label: "Jacket Length", category: "Jacket Fit", defaultNormalized: 0.8, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 8),
        makeSlider(id: 609, paramIndex: 93, label: "Open Front", category: "Jacket Fit", defaultNormalized: 0.2, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 8),
        makeSlider(id: 780, paramIndex: 160, label: "Collar Back", category: "Jacket Fit", defaultNormalized: 0.8, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 8),

        // MARK: Gloves (slot 9)

        makeSlider(id: 93, paramIndex: 32, label: "Glove Length", category: "Gloves Fit", defaultNormalized: 0.798, valueMin: 0.01, valueMax: 1.0, wearableTypeCode: 9),
        makeSlider(id: 844, paramIndex: 201, label: "Finger Length", category: "Gloves Fit", defaultNormalized: 1.0, valueMin: 0.01, valueMax: 1.0, wearableTypeCode: 9),

        // MARK: Undershirt (slot 10)

        makeSlider(id: 603, paramIndex: 87, label: "Sleeve Length", category: "Undershirt Fit", defaultNormalized: 0.3939, valueMin: 0.01, valueMax: 1.0, wearableTypeCode: 10),
        makeSlider(id: 604, paramIndex: 88, label: "Bottom Length", category: "Undershirt Fit", defaultNormalized: 0.85, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 10),
        makeSlider(id: 605, paramIndex: 89, label: "Collar Front", category: "Undershirt Fit", defaultNormalized: 0.84, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 10),
        makeSlider(id: 779, paramIndex: 159, label: "Collar Back", category: "Undershirt Fit", defaultNormalized: 0.84, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 10),

        // MARK: Underpants (slot 11)

        makeSlider(id: 619, paramIndex: 96, label: "Underpants Length", category: "Underpants Fit", defaultNormalized: 0.3, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 11),
        makeSlider(id: 624, paramIndex: 97, label: "Waist Height", category: "Underpants Fit", defaultNormalized: 0.8, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 11),

        // MARK: Skirt (slot 12)

        makeSlider(id: 858, paramIndex: 203, label: "Skirt Length", category: "Skirt Fit", defaultNormalized: 0.3939, valueMin: 0.01, valueMax: 1.0, wearableTypeCode: 12),
        makeSlider(id: 859, paramIndex: 204, label: "Slit Front", category: "Skirt Fit", defaultNormalized: 1.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 12),
        makeSlider(id: 860, paramIndex: 205, label: "Slit Back", category: "Skirt Fit", defaultNormalized: 1.0, valueMin: 0.0, valueMax: 1.0, wearableTypeCode: 12),
        makeSlider(id: 848, paramIndex: 202, label: "Poofiness", category: "Skirt Fit", defaultNormalized: 0.1, valueMin: 0.0, valueMax: 2.0, wearableTypeCode: 12),

        // MARK: Physics (slot 15)

        makeSlider(id: 10000, paramIndex: 214, label: "Breast Mass", category: "Breast Physics", defaultNormalized: 0.0, valueMin: 0.1, valueMax: 1.0, wearableTypeCode: 15, sex: .female),
        makeSlider(id: 10001, paramIndex: 215, label: "Breast Gravity", category: "Breast Physics", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 30.0, wearableTypeCode: 15, sex: .female),
        makeSlider(id: 10002, paramIndex: 216, label: "Breast Drag", category: "Breast Physics", defaultNormalized: 0.1, valueMin: 0.0, valueMax: 10.0, wearableTypeCode: 15, sex: .female),
        makeSlider(id: 10003, paramIndex: 217, label: "Breast Bounce", category: "Breast Physics", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 3.0, wearableTypeCode: 15, sex: .female),
        makeSlider(id: 10011, paramIndex: 225, label: "Belly Mass", category: "Belly Physics", defaultNormalized: 0.0, valueMin: 0.1, valueMax: 1.0, wearableTypeCode: 15),
        makeSlider(id: 10012, paramIndex: 226, label: "Belly Gravity", category: "Belly Physics", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 30.0, wearableTypeCode: 15),
        makeSlider(id: 10013, paramIndex: 227, label: "Belly Drag", category: "Belly Physics", defaultNormalized: 0.1, valueMin: 0.0, valueMax: 10.0, wearableTypeCode: 15),
        makeSlider(id: 10014, paramIndex: 228, label: "Belly Bounce", category: "Belly Physics", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 3.0, wearableTypeCode: 15),
        makeSlider(id: 10018, paramIndex: 232, label: "Butt Mass", category: "Butt Physics", defaultNormalized: 0.0, valueMin: 0.1, valueMax: 1.0, wearableTypeCode: 15),
        makeSlider(id: 10019, paramIndex: 233, label: "Butt Gravity", category: "Butt Physics", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 30.0, wearableTypeCode: 15),
        makeSlider(id: 10020, paramIndex: 234, label: "Butt Drag", category: "Butt Physics", defaultNormalized: 0.1, valueMin: 0.0, valueMax: 10.0, wearableTypeCode: 15),
        makeSlider(id: 10021, paramIndex: 235, label: "Butt Bounce", category: "Butt Physics", defaultNormalized: 0.0, valueMin: 0.0, valueMax: 3.0, wearableTypeCode: 15),
    ]

    /// Combined sex-tagged slider catalog across all wearable types.
    static let allSexTaggedSliders: [SexTaggedSlider] = sexTaggedShapeSliders + nonShapeSliders

    /// Combined `WearableSliderSpec` list for `WearableCodecPolicy` / `CanonicalWearable` operations.
    static let allWearableSliderSpecs: [WearableSliderSpec] = allSexTaggedSliders.map(\.wearable)

    /// Maps each of the 15 textured wearable slots to its `TextureWearableKind`
    /// in `AvatarTextureSlotRegistryPolicy` (Shape and Physics carry no textures).
    static func textureWearableKind(for slot: WearableResolutionPolicy.Slot) -> TextureWearableKind? {
        switch slot {
        case .shape, .physics: return nil
        case .skin: return .skin
        case .hair: return .hair
        case .eyes: return .eyes
        case .shirt: return .shirt
        case .pants: return .pants
        case .shoes: return .shoes
        case .socks: return .socks
        case .jacket: return .jacket
        case .gloves: return .gloves
        case .undershirt: return .undershirt
        case .underpants: return .underpants
        case .skirt: return .skirt
        case .alpha: return .alpha
        case .tattoo: return .tattoo
        case .universal: return .universal
        }
    }

    /// Returns all canonical `AvatarTextureSlotRegistryPolicy` texture slots for a wearable slot.
    static func textureSlots(for slot: WearableResolutionPolicy.Slot) -> [WearableTextureSlotEntry] {
        guard let kind = textureWearableKind(for: slot) else { return [] }
        return AvatarTextureSlotRegistryPolicy.slots(kind: kind)
    }

    /// Resolves the effective texture UUID for a wearable texture slot,
    /// giving any draft wearable override precedence over the saved wearable.
    static func effectiveTextureId(
        teIndex: Int,
        draft: CanonicalWearable?,
        saved: CanonicalWearable?
    ) -> String? {
        UnifiedShapeEditorPolicy.resolveBaseColorTexture(
            overridePresent: draft != nil,
            overrideTexture: draft?.textureId(teIndex),
            materialTexture: saved?.textureId(teIndex)
        )
    }

    /// Returns the set of texture TE indices hidden (`IMG_INVISIBLE`) in `wearable`.
    static func hiddenAlphaSlots(in wearable: CanonicalWearable) -> Set<Int> {
        let invisibleId = AvatarTextureSlots.imgInvisible.uuidString.lowercased()
        var textureToSlots: [String: Set<Int>] = [:]
        var faceTextures: [String?] = []
        for entry in wearable.textures {
            let normalized = entry.textureId.lowercased()
            faceTextures.append(normalized)
            if normalized == invisibleId {
                textureToSlots[normalized, default: []].insert(entry.teIndex)
            }
        }
        return UnifiedShapeEditorPolicy.hiddenClassicSlots(
            faceTextures: faceTextures,
            slotsForTexture: { textureToSlots[$0] ?? [] }
        )
    }

    /// True when an alpha mask texture slot is set to `IMG_INVISIBLE` (hiding the body region).
    static func isAlphaRegionHidden(wearable: CanonicalWearable, teIndex: Int) -> Bool {
        hiddenAlphaSlots(in: wearable).contains(teIndex)
    }

    /// Toggles an alpha mask region between hidden (`IMG_INVISIBLE`) and visible (`IMG_DEFAULT_AVATAR`).
    static func withAlphaRegionHidden(
        wearable: CanonicalWearable,
        teIndex: Int,
        hidden: Bool
    ) -> CanonicalWearable {
        let textureId = hidden
            ? AvatarTextureSlots.imgInvisible.uuidString.lowercased()
            : AvatarTextureSlots.imgDefaultAvatar.uuidString.lowercased()
        return wearable.withTexture(teIndex, textureId)
    }
}
