// Mirror cycle 528 (iOS): Android PR #347 "Measure Compose HUD
// layout slots and add compact phone controls" (merge
// 0b6df8fa2dfe11b4496d0fd33623366b7d414af9), translated to iOS
// parameters: touch, single-window phone/tablet, safe areas
// (notch / home indicator insets are inputs, never assumed 0),
// strict lifecycle. Pure Foundation policy; the SwiftUI host
// feeds measured sizes (GeometryReader / onGeometryChange) and
// mounts slots with leading/trailing alignment (RTL-correct).
//
// Credited prior iOS work, not duplicated: cycle 474
// HudSlotGeometry.topClearance + overlay coordination, cycle 484
// WorldHudSlotLayout.resolve / banner queue / coverage estimate.
// This file adds only the PR #347 delta: measured top-end
// clearance, banner-aware minimap offset, compact minimap
// (168/140 pt under 420 pt), compact chat stacked pill input
// width, narrow action rows, seated Stand band, and the pure
// top/bottom slot geometry solver with collision rects.
//
// Android defects deliberately NOT copied:
//  - solver rects could invert / leave the viewport on narrow
//    or degenerate sizes (banner left clamp overflow, top-start
//    right < left, minimap/stand left clamped to 0 overlapping
//    neighbours) -> every rect is sanitised and clamped inside
//    the safe viewport; non-finite / negative inputs read as 0.
//  - minimap height was a solver-only constant (236/256) with
//    no named contract -> named heights beside width/canvas.
//  - compact thresholds were re-derived inline at call sites
//    -> one predicate per threshold here.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

// MARK: - Measured slot constants (PR #347)

enum HudMeasuredSlot {
    static let verticalGutter: Double = 8
    static let horizontalGutter: Double = 8
    static let minTopEndWidth: Double = 56
    static let minBannerHeight: Double = 48
    static let compactPhoneMaxWidth: Double = 600
    static let narrowActionStackMaxWidth: Double = 430
    static let compactMinimapMaxWidth: Double = 420
    static let compactChatBarMaxWidth: Double = 420
    static let minimapCompactWidth: Double = 168
    static let minimapStandardWidth: Double = 196
    static let minimapCompactCanvas: Double = 140
    static let minimapStandardCanvas: Double = 160
    static let minimapCompactHeight: Double = 236
    static let minimapStandardHeight: Double = 256
    static let minTouchTarget: Double = 48
    static let chatBarMaxWidth: Double = 680
    static let bannerMaxWidth: Double = 460

    static func clean(_ value: Double) -> Double {
        value.isFinite ? max(value, 0) : 0
    }

    static func isCompactPhone(viewportWidth: Double) -> Bool {
        clean(viewportWidth) < compactPhoneMaxWidth
    }

    static func usesNarrowActionRows(viewportWidth: Double) -> Bool {
        clean(viewportWidth) < narrowActionStackMaxWidth
    }

    static func usesCompactMinimap(viewportWidth: Double) -> Bool {
        clean(viewportWidth) < compactMinimapMaxWidth
    }

    static func usesCompactChatBar(viewportWidth: Double) -> Bool {
        clean(viewportWidth) < compactChatBarMaxWidth
    }

    /// Minimap (width, canvas, height): 168/140/236 under
    /// 420 pt, else 196/160/256. Touch targets stay >= 48.
    static func minimapSize(viewportWidth: Double)
        -> (width: Double, canvas: Double, height: Double) {
        usesCompactMinimap(viewportWidth: viewportWidth)
            ? (minimapCompactWidth, minimapCompactCanvas, minimapCompactHeight)
            : (minimapStandardWidth, minimapStandardCanvas, minimapStandardHeight)
    }

    /// Trailing padding reserving the measured top-end row
    /// (Zen toggle, notification bell, MCP kill switch) so the
    /// top-start essentials row never collides with it.
    static func topStartEndPadding(measuredTopEndWidth: Double,
                                   gutter: Double = horizontalGutter,
                                   minTopEndWidth: Double = minTopEndWidth) -> Double {
        max(clean(measuredTopEndWidth), clean(minTopEndWidth)) + clean(gutter)
    }

    /// Minimap top offset: on compact phones an active
    /// top-center banner pushes the minimap below the banner's
    /// measured height (floored at 48) plus the gutter.
    static func minimapTopClearance(hudTopClearance: Double,
                                    measuredBannerHeight: Double,
                                    isCompactPhone: Bool,
                                    bannerActive: Bool,
                                    gutter: Double = verticalGutter,
                                    minBannerHeight: Double = minBannerHeight) -> Double {
        let base = clean(hudTopClearance)
        guard isCompactPhone, bannerActive else { return base }
        return base + max(clean(measuredBannerHeight), clean(minBannerHeight)) + clean(gutter)
    }

    /// Bottom padding for the seated Stand / quick-touch band:
    /// above both bottom clusters plus gutter on compact
    /// phones, else the plain bottom clearance.
    static func bottomCenterBandBottomPadding(hudBottomClearance: Double,
                                              measuredMovementPadHeight: Double,
                                              measuredActionClusterHeight: Double,
                                              isCompactPhone: Bool,
                                              bottomClustersVisible: Bool,
                                              minClusterHeight: Double = 0,
                                              gutter: Double = verticalGutter) -> Double {
        let base = clean(hudBottomClearance)
        guard isCompactPhone, bottomClustersVisible else { return base }
        let cluster = max(clean(measuredMovementPadHeight),
                          clean(measuredActionClusterHeight),
                          clean(minClusterHeight))
        return base + cluster + clean(gutter)
    }

    /// Chat text-field width. Under 420 pt the range toggle and
    /// channel label combine into one 48 pt stacked pill,
    /// leaving >= 180 pt (182) on a 360 pt phone.
    static func chatBarInputWidth(viewportWidth: Double,
                                  outerHorizontalPadding: Double = 16,
                                  rowHorizontalPadding: Double = 8,
                                  itemSpacing: Double = 2,
                                  historyButtonWidth: Double = 48,
                                  sendButtonWidth: Double = 48,
                                  compactRangeChannelWidth: Double = 48,
                                  wideRangeWidth: Double = 62,
                                  wideChannelWidth: Double = 46,
                                  wideInputInnerPadding: Double = 8,
                                  compactInputInnerPadding: Double = 4) -> Double {
        let width = clean(viewportWidth)
        let barWidth = min(max(width - clean(outerHorizontalPadding), 0), chatBarMaxWidth)
        let chrome: Double
        if usesCompactChatBar(viewportWidth: width) {
            chrome = clean(rowHorizontalPadding) + clean(itemSpacing) * 3
                + clean(historyButtonWidth) + clean(compactRangeChannelWidth)
                + clean(sendButtonWidth) + clean(compactInputInnerPadding)
        } else {
            chrome = clean(rowHorizontalPadding) + clean(itemSpacing) * 3
                + clean(historyButtonWidth) + clean(wideRangeWidth)
                + clean(wideChannelWidth) + 6 + clean(sendButtonWidth)
                + clean(wideInputInnerPadding)
        }
        return max(barWidth - chrome, 0)
    }
}

// MARK: - Collision rects

struct HudSlotRect: Equatable {
    var left: Double
    var top: Double
    var right: Double
    var bottom: Double

    var width: Double { max(right - left, 0) }
    var height: Double { max(bottom - top, 0) }

    func overlaps(_ other: HudSlotRect) -> Bool {
        left < other.right && right > other.left
            && top < other.bottom && bottom > other.top
    }

    func verticalGap(to below: HudSlotRect) -> Double { below.top - bottom }
    func horizontalGap(to rightward: HudSlotRect) -> Double { rightward.left - right }

    /// Clamp inside [minX, maxX] x [minY, maxY], shrinking
    /// rather than inverting when the slot cannot fit.
    func clamped(minX: Double, minY: Double, maxX: Double, maxY: Double) -> HudSlotRect {
        let loX = min(minX, maxX), hiX = max(minX, maxX)
        let loY = min(minY, maxY), hiY = max(minY, maxY)
        let l = min(max(left, loX), hiX)
        let t = min(max(top, loY), hiY)
        return HudSlotRect(left: l, top: t,
                           right: min(max(right, l), hiX),
                           bottom: min(max(bottom, t), hiY))
    }
}

struct HudTopSlotGeometry: Equatable {
    var topStartBounds: HudSlotRect?
    var topEndBounds: HudSlotRect
    var bannerBounds: HudSlotRect?
    var minimapBounds: HudSlotRect?
}

struct HudBottomSlotGeometry: Equatable {
    var movementPadBounds: HudSlotRect
    var actionClusterBounds: HudSlotRect
    var standButtonBounds: HudSlotRect?
    var chatBarBounds: HudSlotRect?
    var standButtonBottomPadding: Double
    var compactActionRows: Bool
}

// MARK: - Geometry solver

enum HudMeasuredSlotLayout {
    /// Top region: top-start essentials, top-end controls
    /// (MCP kill switch + Zen toggle; mute + bell in Zen),
    /// top-center banner, banner-aware minimap. Coordinates
    /// are full-viewport points; safe-area insets shift the
    /// usable region (notch / Dynamic Island).
    static func solveTopSlots(viewportWidth: Double,
                              viewportHeight: Double,
                              safeAreaTop: Double = 0,
                              safeAreaLeading: Double = 0,
                              safeAreaTrailing: Double = 0,
                              zenMode: Bool = false,
                              mcpKillSwitchVisible: Bool = false,
                              mcpKillSwitchWidth: Double = 112,
                              topStartContentHeight: Double = 48,
                              bannerActive: Bool = false,
                              bannerHeight: Double = 56,
                              minimapVisible: Bool = false) -> HudTopSlotGeometry {
        let w = HudMeasuredSlot.clean(viewportWidth)
        let h = HudMeasuredSlot.clean(viewportHeight)
        let topInset = HudMeasuredSlot.clean(safeAreaTop)
        let lead = HudMeasuredSlot.clean(safeAreaLeading)
        let trail = HudMeasuredSlot.clean(safeAreaTrailing)
        let edge = 8.0
        let usableLeft = lead, usableRight = max(w - trail, lead)

        var widths: [Double] = []
        if mcpKillSwitchVisible { widths.append(HudMeasuredSlot.clean(mcpKillSwitchWidth)) }
        if zenMode { widths.append(48); widths.append(48) }
        widths.append(48)
        let topEndWidth = widths.reduce(0, +) + Double(max(widths.count - 1, 0)) * 8
        let topEnd = HudSlotRect(left: usableRight - edge - topEndWidth,
                                 top: topInset + edge,
                                 right: usableRight - edge,
                                 bottom: topInset + edge + 48)
            .clamped(minX: usableLeft, minY: topInset, maxX: usableRight, maxY: max(h, topInset))

        let endPadding = HudMeasuredSlot.topStartEndPadding(
            measuredTopEndWidth: topEndWidth + edge + trail
        )
        let contentHeight = HudMeasuredSlot.clean(topStartContentHeight)
        let topStart: HudSlotRect? = zenMode ? nil : HudSlotRect(
            left: usableLeft + edge, top: topInset + edge,
            right: w - endPadding,
            bottom: topInset + edge + contentHeight
        )
        .clamped(minX: usableLeft, minY: topInset, maxX: usableRight, maxY: max(h, topInset))

        let measuredTop = zenMode ? 0 : edge + contentHeight
        let clearance = HudSlotGeometry.topClearance(
            measuredTopHudHeight: measuredTop, safeAreaTop: topInset
        )

        let banner: HudSlotRect? = bannerActive ? {
            let bannerW = min(max(w - 24, 0), HudMeasuredSlot.bannerMaxWidth)
            let bannerH = max(HudMeasuredSlot.clean(bannerHeight),
                              HudMeasuredSlot.minBannerHeight)
            let left = max((w - bannerW) / 2, 12)
            return HudSlotRect(left: left, top: clearance,
                               right: left + bannerW, bottom: clearance + bannerH)
                .clamped(minX: usableLeft, minY: topInset, maxX: usableRight, maxY: max(h, topInset))
        }() : nil

        let minimap: HudSlotRect? = (minimapVisible && !zenMode) ? {
            let size = HudMeasuredSlot.minimapSize(viewportWidth: w)
            let top = HudMeasuredSlot.minimapTopClearance(
                hudTopClearance: clearance,
                measuredBannerHeight: bannerActive ? bannerHeight : 0,
                isCompactPhone: HudMeasuredSlot.isCompactPhone(viewportWidth: w),
                bannerActive: bannerActive
            )
            let right = usableRight - 10
            return HudSlotRect(left: right - size.width, top: top,
                               right: right, bottom: top + size.height)
                .clamped(minX: usableLeft, minY: topInset, maxX: usableRight, maxY: max(h, topInset))
        }() : nil

        return HudTopSlotGeometry(topStartBounds: topStart, topEndBounds: topEnd,
                                  bannerBounds: banner, minimapBounds: minimap)
    }

    /// Bottom thumb zone: movement pad, opposing action
    /// cluster (two compact rows under 430 pt, worn-HUD
    /// controls collapsed behind Adjust HUD), seated Stand
    /// band above both clusters, chat bar above the home
    /// indicator (safeAreaBottom).
    static func solveBottomSlots(viewportWidth: Double,
                                 viewportHeight: Double,
                                 safeAreaBottom: Double = 0,
                                 safeAreaLeading: Double = 0,
                                 safeAreaTrailing: Double = 0,
                                 placement: ThumbstickPlacement = .left,
                                 useDpad: Bool = false,
                                 movementPadRevealed: Bool = true,
                                 isSeated: Bool = false,
                                 isFlying: Bool = false,
                                 hasWornHud: Bool = false,
                                 hudAdjustActive: Bool = false,
                                 chatBarVisible: Bool = true) -> HudBottomSlotGeometry {
        let w = HudMeasuredSlot.clean(viewportWidth)
        let h = HudMeasuredSlot.clean(viewportHeight)
        let bottomInset = HudMeasuredSlot.clean(safeAreaBottom)
        let lead = HudMeasuredSlot.clean(safeAreaLeading)
        let trail = HudMeasuredSlot.clean(safeAreaTrailing)
        let compact = HudMeasuredSlot.isCompactPhone(viewportWidth: w)
        let compactRows = HudMeasuredSlot.usesNarrowActionRows(viewportWidth: w)
        let slots = WorldHudSlotLayout.resolve(placement)
        let edge = 12.0
        let bottomClearance = (chatBarVisible ? 70.0 : 16.0) + bottomInset
        let bottomY = h - bottomClearance

        let chat: HudSlotRect? = chatBarVisible ? {
            let chatW = min(max(w - 16, 0), HudMeasuredSlot.chatBarMaxWidth)
            let left = (w - chatW) / 2
            return HudSlotRect(left: left, top: h - bottomInset - 58,
                               right: left + chatW, bottom: h - bottomInset - 6)
                .clamped(minX: lead, minY: 0, maxX: max(w - trail, lead), maxY: h)
        }() : nil

        let diameter = compact ? 112.0 : 136.0
        let pad: (Double, Double)
        if slots.autoHideWhenIdle && !movementPadRevealed {
            pad = (48, 48)
        } else if useDpad {
            pad = (152, 208)
        } else {
            pad = (diameter, 48 + 8 + diameter)
        }

        let action: (Double, Double)
        if compactRows {
            var rows = 1
            if (!isSeated && !isFlying) || hasWornHud { rows += 1 }
            if !isSeated { rows += 1 }
            if hasWornHud {
                rows += 1
                if hudAdjustActive { rows += 2 }
            }
            let rowWidth: Double
            if hasWornHud && hudAdjustActive {
                rowWidth = 166
            } else if !isSeated {
                rowWidth = 158
            } else if hasWornHud {
                rowWidth = 162
            } else {
                rowWidth = 156
            }
            action = (rowWidth, Double(rows) * 48 + Double(max(rows - 1, 0)) * 6)
        } else {
            var rows = 1
            if !isSeated { rows += 1 }
            if hasWornHud { rows += 1 }
            let wideWidth: Double = hasWornHud ? 312
                : (!isSeated && !isFlying ? 228 : 160)
            action = (wideWidth, Double(rows) * 48 + Double(max(rows - 1, 0)) * 6)
        }

        func cornerRect(width: Double, height: Double, leading: Bool) -> HudSlotRect {
            let left = leading ? lead + edge : w - trail - edge - width
            return HudSlotRect(left: left, top: bottomY - height,
                               right: left + width, bottom: bottomY)
                .clamped(minX: lead, minY: 0, maxX: max(w - trail, lead), maxY: h)
        }
        let padBounds = cornerRect(width: pad.0, height: pad.1,
                                   leading: slots.movementPadCorner == .bottomLeading)
        let actionBounds = cornerRect(width: action.0, height: action.1,
                                      leading: slots.camFlyCorner == .bottomLeading)

        let standPadding = HudMeasuredSlot.bottomCenterBandBottomPadding(
            hudBottomClearance: bottomClearance,
            measuredMovementPadHeight: pad.1,
            measuredActionClusterHeight: action.1,
            isCompactPhone: compact, bottomClustersVisible: true
        )
        let stand: HudSlotRect? = isSeated ? {
            let standW = 128.0, standH = 48.0
            let left = (w - standW) / 2
            let bottom = h - standPadding
            return HudSlotRect(left: left, top: bottom - standH,
                               right: left + standW, bottom: bottom)
                .clamped(minX: lead, minY: 0, maxX: max(w - trail, lead), maxY: h)
        }() : nil

        return HudBottomSlotGeometry(movementPadBounds: padBounds,
                                     actionClusterBounds: actionBounds,
                                     standButtonBounds: stand,
                                     chatBarBounds: chat,
                                     standButtonBottomPadding: standPadding,
                                     compactActionRows: compactRows)
    }
}
