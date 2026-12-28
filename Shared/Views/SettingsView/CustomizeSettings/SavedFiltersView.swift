//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct SavedFiltersView: View {

    @Router
    private var router

    @StoredValue(.User.savedFilters)
    private var savedFilters

    @ContentBuilder
    var body: some View {
        Form(L10n.savedFilters, systemImage: "line.3.horizontal.decrease") {
            if savedFilters.isEmpty {
                #if os(tvOS)
                LabeledContent(L10n.savedFilters, value: L10n.none)
                    .labeledContentStyle(.focusable)
                #else
                Text(L10n.none)
                    .foregroundStyle(.secondary)
                #endif
            } else {
                ForEach(savedFilters) { filter in
                    ChevronButton(filter.name) {
                        router.route(to: .editFilters(filters: filter.filters, savedFilter: filter))
                    }
                }
            }
        }
    }
}
