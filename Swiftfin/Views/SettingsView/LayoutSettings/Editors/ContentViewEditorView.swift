//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct ContentViewEditorView: View {

    @State
    private var editMode: EditMode = .inactive

    @State
    private var view: ContentViewConfiguration

    @State
    private var isAddGroupPresented = false
    @State
    private var selectedGroupSource: ContentGroupSource?

    @State
    private var isIconPickerPresented = false

    @Router
    private var router

    private let onSave: (ContentViewConfiguration) -> Void

    init(
        view: ContentViewConfiguration = .init(),
        onSave: @escaping (ContentViewConfiguration) -> Void
    ) {
        _view = State(initialValue: view)
        self.onSave = onSave
    }

    private var isEditing: Bool {
        editMode.isEditing
    }

    private func addSelectedGroup() {
        guard let selectedGroupSource else { return }

        self.selectedGroupSource = nil
        let group = ContentGroupConfiguration(source: selectedGroupSource)
        view.groups.append(group)
        routeToGroup(group)
    }

    private func routeToGroup(_ group: ContentGroupConfiguration) {
        guard let index = view.groups.firstIndex(where: { $0.id == group.id }) else { return }

        router.route(
            to: NavigationRoute(id: "layout-group-\(group.id)") {
                ContentGroupEditorView(group: $view.groups[index])
            }
        )
    }

    private func preview() {
        let previewConfiguration = view
        router.route(
            to: NavigationRoute(id: "layout-preview-\(view.id)") {
                ContentGroupView(
                    provider: ContentViewGroupProvider(configuration: previewConfiguration)
                )
                .environment(\.router, .init(navigationCoordinator: nil, isRootOfPath: false))
            }
        )
    }

    private func save() {
        guard view.hasValidName else { return }

        onSave(view)
        router.dismiss()
    }

    @ContentBuilder
    private var saveButton: some View {
        Group {
            if #available(iOS 26, *) {
                Button(role: .confirm, action: save)
            } else {
                Button(L10n.save, systemImage: "checkmark", action: save)
                    .labelStyle(.iconOnly)
                    .backport
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
            }
        }
        .disabled(!view.hasValidName || isEditing)
    }

    @ContentBuilder
    var body: some View {
        Form(systemImage: "rectangle.3.group") {
            Section {
                TextField(L10n.name, text: $view.name)
                ChevronButton {
                    isIconPickerPresented = true
                } label: {
                    Label(L10n.icon, systemImage: view.icon)
                }
                .accessibilityValue(TabIcon.choices.first { $0.systemImage == view.icon }?.title ?? L10n.icon)
            }

            Section {
                ChevronButton(action: preview) {
                    Label(L10n.preview, systemImage: "play.rectangle.fill")
                }
                .disabled(view.groups.isEmpty || isEditing)
            } footer: {
                Text(L10n.previewDescription)
            }

            Section {
                ForEach(view.groups) { group in
                    if isEditing {
                        Label(group.displayTitle, systemImage: group.systemImage)
                    } else {
                        ChevronButton {
                            routeToGroup(group)
                        } label: {
                            Label(group.displayTitle, systemImage: group.systemImage)
                        }
                    }
                }
                .onMove { view.groups.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { view.groups.remove(atOffsets: $0) }

                Button(L10n.add, systemImage: "plus") {
                    isAddGroupPresented = true
                }
                .labelStyle(.titleAndIcon)
                .disabled(isEditing)
            } header: {
                HStack {
                    Text(L10n.groups)

                    Spacer()

                    if view.groups.isNotEmpty {
                        Button(isEditing ? L10n.done : L10n.edit) {
                            withAnimation {
                                editMode = isEditing ? .inactive : .active
                            }
                        }
                    }
                }
            } footer: {
                Text(L10n.groupsDescription)
            }
        }
        .labelStyle(.listRow)
        .environment(\.editMode, $editMode)
        .onChange(of: view.groups.isEmpty) { _, isEmpty in
            if isEmpty {
                editMode = .inactive
            }
        }
        .navigationTitle(view.displayTitle)
        .toolbarTitleDisplayMode(.inline)
        .navigationBarCloseButton { router.dismiss() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                saveButton
            }
        }
        .sheet(isPresented: $isAddGroupPresented, onDismiss: addSelectedGroup) {
            AddGroupSheet { source in
                selectedGroupSource = source
                isAddGroupPresented = false
            }
        }
        .sheet(isPresented: $isIconPickerPresented) {
            TabIconPicker(selection: $view.icon)
        }
    }
}

private struct AddGroupSheet: View {

    @Environment(\.dismiss)
    private var dismiss

    let onSelect: (ContentGroupSource) -> Void

    @ContentBuilder
    private func row(_ source: ContentGroupSource) -> some View {
        Button(source.displayTitle, systemImage: source.systemImage) {
            onSelect(source)
        }
        .foregroundStyle(.primary)
    }

    @ContentBuilder
    var body: some View {
        NavigationStack {
            Form(systemImage: "plus") {
                Section {
                    row(.library(.init()))
                    row(.resume(.init()))
                    row(.nextUp(.init()))
                    row(.genres(.init()))
                }

                Section(L10n.liveTV) {
                    ForEach(LiveTVElement.allCases, id: \.self) { element in
                        row(.liveTV(.init(element: element)))
                    }
                }
            }
            .labelStyle(.listRow)
            .navigationTitle(L10n.groups)
            .toolbarTitleDisplayMode(.inline)
            .navigationBarCloseButton { dismiss() }
        }
    }
}
