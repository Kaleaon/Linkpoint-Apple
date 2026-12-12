// Linkpoint for iOS — pure-SwiftUI wrapping flow layout (iOS 17 / macOS 14).
//
// Replaces crowded non-wrapping HStacks for action button rows (Director
// playback controls, Text Mode object actions, Group Session header actions)
// so controls wrap onto additional lines cleanly at compact iPhone widths and
// large Dynamic Type sizes without horizontal clipping.
//
// Deliberately free of UIKit and SessionBridge imports so `LinkpointCore`
// compiles it and `LinkpointTests` unit tests its row-wrapping geometry under
// `swift test`.

import SwiftUI

/// One laid-out horizontal row produced by `WrappingFlowLayout.arrange`.
struct WrappingFlowRow: Equatable, Sendable {
    let indices: [Int]
    let width: CGFloat
    let height: CGFloat
}

/// Complete geometry output of `WrappingFlowLayout.arrange`.
struct WrappingFlowArrangement: Equatable, Sendable {
    let rows: [WrappingFlowRow]
    let frames: [CGRect]
    let boundingSize: CGSize
}

/// A pure-SwiftUI `Layout` that places children left-to-right and wraps onto
/// additional rows whenever the next child would exceed the proposed width.
struct WrappingFlowLayout: Layout {
    var horizontalSpacing: CGFloat
    var verticalSpacing: CGFloat

    init(horizontalSpacing: CGFloat = 8, verticalSpacing: CGFloat = 8) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    /// Computes row breaks, item frames (origin at `(0, 0)`), and the tight
    /// bounding size for a sequence of measured item sizes.
    static func arrange(
        itemSizes: [CGSize],
        maxWidth: CGFloat?,
        horizontalSpacing: CGFloat = 8,
        verticalSpacing: CGFloat = 8
    ) -> WrappingFlowArrangement {
        guard !itemSizes.isEmpty else {
            return WrappingFlowArrangement(rows: [], frames: [], boundingSize: .zero)
        }

        let hSpacing = max(horizontalSpacing, 0)
        let vSpacing = max(verticalSpacing, 0)
        let widthLimit = maxWidth.map { max($0, 0) } ?? .infinity

        var rows: [WrappingFlowRow] = []
        var frames: [CGRect] = []
        frames.reserveCapacity(itemSizes.count)

        var currentIndices: [Int] = []
        var currentRowWidth: CGFloat = 0
        var currentRowHeight: CGFloat = 0
        var currentY: CGFloat = 0

        for (index, rawSize) in itemSizes.enumerated() {
            let itemWidth = max(rawSize.width, 0)
            let itemHeight = max(rawSize.height, 0)

            let candidateWidth = currentIndices.isEmpty
                ? itemWidth
                : currentRowWidth + hSpacing + itemWidth

            if !currentIndices.isEmpty && candidateWidth > widthLimit {
                rows.append(WrappingFlowRow(
                    indices: currentIndices,
                    width: currentRowWidth,
                    height: currentRowHeight
                ))
                currentY += currentRowHeight + vSpacing
                currentIndices = []
                currentRowWidth = 0
                currentRowHeight = 0
            }

            let originX = currentIndices.isEmpty ? 0 : currentRowWidth + hSpacing
            frames.append(CGRect(
                x: originX,
                y: currentY,
                width: itemWidth,
                height: itemHeight
            ))

            currentIndices.append(index)
            currentRowWidth = originX + itemWidth
            currentRowHeight = max(currentRowHeight, itemHeight)
        }

        if !currentIndices.isEmpty {
            rows.append(WrappingFlowRow(
                indices: currentIndices,
                width: currentRowWidth,
                height: currentRowHeight
            ))
        }

        let maxRowWidth = rows.map(\.width).max() ?? 0
        let totalHeight = currentY + currentRowHeight

        return WrappingFlowArrangement(
            rows: rows,
            frames: frames,
            boundingSize: CGSize(width: maxRowWidth, height: totalHeight)
        )
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let childProposal = ProposedViewSize(width: proposal.width, height: nil)
        let sizes = subviews.map { $0.sizeThatFits(childProposal) }
        return Self.arrange(
            itemSizes: sizes,
            maxWidth: proposal.width,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing
        ).boundingSize
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let childProposal = ProposedViewSize(width: bounds.width, height: nil)
        let sizes = subviews.map { $0.sizeThatFits(childProposal) }
        let arrangement = Self.arrange(
            itemSizes: sizes,
            maxWidth: bounds.width,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing
        )

        for (index, subview) in subviews.enumerated() {
            let frame = arrangement.frames[index]
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }
}
