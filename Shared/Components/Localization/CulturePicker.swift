//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

// TODO: This only shows `None` when the device is offline or there is no server connection.
// - Need a local version purely off Apple's localization values
// TODO: Option to remove `None` as an option
// - Likely just an init for Binding<String> instead of Binding<String?>
struct CulturePicker: View {

    @State
    private var viewModel: PagingLibraryViewModel<CultureLibrary>

    private let isUsingTwoLetterISO: Bool
    private let selection: Binding<String?>
    private let title: Text

    init(_ title: some Displayable, twoLetterISOLanguageName: Binding<String?>) {
        self.isUsingTwoLetterISO = true
        self.selection = twoLetterISOLanguageName
        self.title = title.displayText
        self._viewModel = .init(initialValue: .init(library: .init()))
    }

    init(_ title: some Displayable, threeLetterISOLanguageName: Binding<String?>) {
        self.isUsingTwoLetterISO = false
        self.selection = threeLetterISOLanguageName
        self.title = title.displayText
        self._viewModel = .init(initialValue: .init(library: .init()))
    }

    private var currentCulture: CultureDto? {
        if isUsingTwoLetterISO {
            viewModel.elements.first(property: \.twoLetterISOLanguageName, equalTo: selection.wrappedValue)
        } else {
            viewModel.elements.first(property: \.threeLetterISOLanguageName, equalTo: selection.wrappedValue)
        }
    }

    @ContentBuilder
    private var picker: some View {
        let _selection = {
            if isUsingTwoLetterISO {
                selection.map(
                    getter: { iso in viewModel.elements.first(property: \.twoLetterISOLanguageName, equalTo: iso) },
                    setter: { $0?.twoLetterISOLanguageName }
                )
            } else {
                selection.map(
                    getter: { iso in viewModel.elements.first(property: \.threeLetterISOLanguageName, equalTo: iso) },
                    setter: { $0?.threeLetterISOLanguageName }
                )
            }
        }()

        Picker(
            title,
            sources: viewModel.elements,
            selection: _selection
        )
    }

    @ContentBuilder
    var body: some View {
        Group {
            #if os(tvOS)
            ListRowMenu(
                title,
                subtitle: currentCulture
            ) {
                picker
            }
            .menuStyle(.borderlessButton)
            .listRowInsets(.zero)
            #else
            picker
            #endif
        }
        .enabled(viewModel.state == .content)
        .onFirstAppear {
            viewModel.refresh()
        }
    }
}
