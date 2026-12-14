//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI
@_spi(Advanced) import SwiftUIIntrospect

struct ItemOverviewView: View {

    @AdaptiveLayout
    private var viewLayout

    @Router
    private var router

    @SharedBaseItem
    var item: BaseItemDto

    @ContentBuilder
    var body: some View {
        ScrollView {
            VStack(alignment: viewLayout.value(standard: .leading, large: .center), spacing: 10) {
                if let firstTagline = item.firstTagline {
                    Text(firstTagline)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.leading)
                }

                if let overview = $item.overview {
                    Text(overview.attributedString)
                        .font(.body)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .edgePadding()
            #if os(tvOS)
            .focusable()
            #endif
        }
        .scrollIndicators(.hidden)
        #if os(tvOS)
        .introspect(.scrollView, on: .tvOS(.v26...)) { scrollView in
            // The Siri Remote can pan static text once the content has focus and accepts indirect touches.
            let pan = scrollView.panGestureRecognizer
            let remoteTouch = NSNumber(value: UITouch.TouchType.indirect.rawValue)
            if !pan.allowedTouchTypes.contains(remoteTouch) {
                pan.allowedTouchTypes.append(remoteTouch)
            }
        }
        #endif
        .navigationTitle(item.displayTitle)
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton {
            router.dismiss()
        }
    }
}
