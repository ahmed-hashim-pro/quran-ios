//
//  ReaderBarBackground.swift
//  QuranEngine
//

import SwiftUI

extension View {
    /// The reader's bottom bars, the audio bar and the reading bar above it: glass from iOS 26.1, a thin-material
    /// panel before, in the system's own colours.
    @ViewBuilder
    public func readerBarBackground() -> some View {
        if #available(iOS 26.1, *) {
            glassEffect(in: .capsule)
                .padding(.horizontal)
        } else {
            background(BannerBackground(color: .clear))
        }
    }
}

struct BannerBackground: View {
    let color: Color
    @ScaledMetric private var cornerRadius = Dimensions.cornerRadius

    var body: some View {
        color
            .background(.thinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .ignoresSafeArea(edges: [.bottom, .leading, .trailing])
            .shadow(color: .label.opacity(0.33), radius: 2)
    }
}
