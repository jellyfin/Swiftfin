//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

@MainActor
struct QueueErrorView: PresentationView {

    @AdaptiveLayout
    private var viewLayout

    @Environment(VideoPlayer.ViewState.self)
    private var viewState

    let retry: () -> Void

    @ContentBuilder
    private var retryButton: some View {
        AlternateLayoutView {
            Label(L10n.retry, systemImage: "arrow.clockwise")
                .font(.subheadline)
                .fontWeight(.semibold)
                .padding(.horizontal, viewLayout.supplementCardInset)
                .frame(height: viewLayout.supplementLogoHeight)
        } content: {
            Button(action: retry) {
                Label(L10n.retry, systemImage: "arrow.clockwise")
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }
            .buttonStyle(.supplementAction)
            .frame(height: viewLayout.supplementLogoHeight)
        }
    }

    @ContentBuilder
    private var errorCard: some View {
        let cardShape = RoundedRectangle(cornerRadius: viewLayout.supplementCardCornerRadius)

        VStack(alignment: .leading, spacing: viewLayout.supplementCardInset) {
            Text(L10n.unknownError)
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .frame(maxHeight: .infinity, alignment: .topLeading)

            retryButton
        }
        .padding(viewLayout.supplementCardInset)
        .background(.thinMaterial, in: cardShape)
        .clipShape(cardShape)
        .padding(viewLayout.supplementContentInsets(safeArea: viewState.supplementInsets))
        .focusSection()
    }

    @ContentBuilder
    var standardView: some View {
        CompactOrRegularView(isCompact: viewState.isCompact) {
            ErrorView(error: ErrorMessage(L10n.unknownError))
                .refreshable { retry() }
                .padding(viewLayout.supplementContentInsets(safeArea: viewState.supplementInsets))
        } regularView: {
            errorCard
        }
    }

    @ContentBuilder
    var largeView: some View {
        errorCard
    }
}
