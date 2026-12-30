//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension Section where Parent == Text, Footer == Text, Content: View {

    init(
        _ header: some Displayable,
        footer: some Displayable,
        @ContentBuilder content: @escaping () -> Content
    ) {
        self.init(content: content) {
            header.displayText
        } footer: {
            footer.displayText
        }
    }
}

// MARK: - Section Overloads

@ContentBuilder
@MainActor
func Section(
    _ title: String,
    footer: any Displayable? = nil,
    @ContentBuilder content: @escaping () -> some View,
    @LabeledContentBuilder learnMore: @escaping () -> AnyView
) -> some View {
    Section(
        title,
        content: content,
        footer: { footer?.displayText },
        learnMore: learnMore
    )
}

@ContentBuilder
@MainActor
func Section(
    _ title: String,
    @ContentBuilder content: @escaping () -> some View,
    @ContentBuilder footer: @escaping () -> some View,
    @LabeledContentBuilder learnMore: @escaping () -> AnyView
) -> some View {
    PresentationContent {
        Section {
            content()
        } header: {
            Text(title)
        } footer: {
            VStack(alignment: .leading) {
                footer()

                LearnMoreButton(
                    title,
                    content: learnMore
                )
            }
        }
    } largeView: {
        Section {
            content()
                .focusedValue(\.formLearnMore, (section: title, content: learnMore()))
        } header: {
            Text(title)
        } footer: {
            footer()
        }
    }
}

// MARK: - LearnMoreButton

private struct LearnMoreButton: View {

    @State
    private var isPresented = false

    private let content: AnyView
    private let title: String

    init(
        _ title: String,
        @LabeledContentBuilder content: @escaping () -> AnyView
    ) {
        self.content = content()
        self.title = title
    }

    @ContentBuilder
    var body: some View {
        Button(L10n.learnMore + .ellipsis) {
            isPresented = true
        }
        .foregroundStyle(Color.accentColor)
        .buttonStyle(.plain)
        .sheet(isPresented: $isPresented) {
            NavigationStack {
                ScrollView {
                    SeparatorVStack(alignment: .leading) {
                        Divider()
                            .padding(.vertical, 8)
                    } content: {
                        content
                            .labeledContentStyle(LearnMoreLabeledContentStyle())
                            .foregroundStyle(Color.primary, Color.secondary)
                    }
                    .edgePadding()
                }
                .navigationTitle(title.localizedCapitalized)
                .toolbarTitleDisplayMode(.inline)
                #if os(iOS)
                .navigationBarCloseButton {
                    isPresented = false
                }
                #endif
            }
        }
    }
}
