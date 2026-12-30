//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct FilterView: View {

    #if os(iOS)
    @Router
    private var router
    #endif

    let type: ItemFilterType
    let viewModel: FilterViewModel

    @ContentBuilder
    private func selector(group: ItemFilterType.Group) -> some View {
        let source = group.values(viewModel.allFilters)

        if source.isEmpty {
            Text(L10n.none)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            SelectorView(
                selection: Binding {
                    group.values(viewModel.currentFilters)
                } set: {
                    group.setValues(&viewModel.currentFilters, $0)
                },
                sources: source,
                type: group.selectorType
            )
        }
    }

    @ContentBuilder
    private var sections: some View {
        let groups = type.groups

        ForEach(groups) { group in
            Section {
                selector(group: group)
            } header: {
                if groups.count > 1 {
                    group.displayText
                }
            }
        }
    }

    @ContentBuilder
    private var resetButton: some View {
        Button(L10n.reset) {
            viewModel.reset(filterType: type)
        }
    }

    @ContentBuilder
    var body: some View {
        #if os(tvOS)
        SelectorForm(
            title: type.displayText,
            systemImage: type.systemImage,
            hasOptions: viewModel.allFilters.hasOptions(for: type),
            isActionEnabled: viewModel.isFilterSelected(type: type)
        ) {
            sections
        } action: {
            resetButton
        }
        #else
        Form(systemImage: type.systemImage) {
            sections
        }
        .navigationTitle(type.displayText)
        .navigationBarCloseButton {
            router.dismiss()
        }
        .topBarTrailing {
            resetButton
                .enabled(viewModel.isFilterSelected(type: type))
        }
        #endif
    }
}
