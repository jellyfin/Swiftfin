//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import JellyfinAPI
import SwiftUI

struct AutoDownloadRulesView: View {

    @State
    private var downloadManager = Container.shared.downloadManager()

    @State
    private var isPresentingNewRule = false
    @State
    private var editingRule: AutoDownloadRule?
    @State
    private var deletingRule: AutoDownloadRule?

    @ContentBuilder
    var body: some View {
        List {
            if downloadManager.autoRules.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label(L10n.noAutoDownloadRules, systemImage: "arrow.triangle.2.circlepath.circle")
                    } description: {
                        Text(L10n.noAutoDownloadRulesDescription)
                    } actions: {
                        Button(L10n.add) {
                            isPresentingNewRule = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(downloadManager.autoRules) { rule in
                        ruleRow(rule)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    deletingRule = rule
                                } label: {
                                    Label(L10n.delete, systemImage: "trash")
                                }

                                Button {
                                    editingRule = rule
                                } label: {
                                    Label(L10n.edit, systemImage: "pencil")
                                }
                                .tint(.blue)
                            }
                    }
                } header: {
                    Text(L10n.autoDownloadRules)
                } footer: {
                    Text(L10n.autoDownloadDescription)
                }
            }
        }
        .navigationTitle(L10n.autoDownloadRules)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !downloadManager.autoRules.isEmpty, !downloadManager.isEffectivelyOffline {
                    Button {
                        Task { @MainActor in
                            await downloadManager.syncAllAutoDownloadRules()
                        }
                    } label: {
                        if downloadManager.isSyncingRules {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                    }
                    .accessibilityLabel(L10n.syncNow)
                }

                Button {
                    isPresentingNewRule = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(L10n.add)
            }
        }
        .sheet(isPresented: $isPresentingNewRule) {
            AutoDownloadRuleEditorSheet()
        }
        .sheet(item: $editingRule) { rule in
            AutoDownloadRuleEditorSheet(existingRule: rule)
        }
        .confirmationDialog(
            L10n.stopAutoDownload,
            isPresented: Binding(
                get: { deletingRule != nil },
                set: {
                    if !$0 {
                        deletingRule = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            if let rule = deletingRule {
                Button(L10n.deleteRuleKeepDownloads) {
                    downloadManager.removeRule(id: rule.id, deleteDownloadedItems: false)
                    deletingRule = nil
                }

                Button(L10n.deleteRuleAndDownloads, role: .destructive) {
                    downloadManager.removeRule(id: rule.id, deleteDownloadedItems: true)
                    deletingRule = nil
                }

                Button(L10n.cancel, role: .cancel) {
                    deletingRule = nil
                }
            }
        }
    }

    @ContentBuilder
    private func ruleRow(_ rule: AutoDownloadRule) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: rule.sourceKind.systemImage)
                    .foregroundStyle(.tint)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.sourceName)
                        .font(.headline)
                        .lineLimit(1)

                    let summary = [rule.sourceKind.displayTitle, rule.scope.displayTitle].joined(separator: " • ")
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle(
                    L10n.enabled,
                    isOn: Binding(
                        get: { rule.isEnabled },
                        set: { downloadManager.toggleRule(id: rule.id, enabled: $0) }
                    )
                )
                .labelsHidden()
            }

            HStack(spacing: 10) {
                let retentionPreset = DownloadRetentionPreset(rawValue: rule.retentionDays ?? 0) ?? .days90
                Label(retentionPreset.displayTitle, systemImage: "clock")
                Label(rule.quality.displayTitle, systemImage: "film")

                Spacer()

                if let syncedAt = rule.lastSyncedAt {
                    Text(syncedAt, style: .relative)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            editingRule = rule
        }
    }
}

struct AutoDownloadRuleEditorSheet: View {

    @Environment(\.dismiss)
    private var dismiss

    @State
    private var downloadManager = Container.shared.downloadManager()

    let existingRule: AutoDownloadRule?
    let preselectedContainer: BaseItemDto?

    @State
    private var selectedSourceID: String
    @State
    private var selectedSourceName: String
    @State
    private var selectedSourceKind: AutoDownloadSourceKind
    @State
    private var scope: AutoDownloadScope
    @State
    private var quality: DownloadQuality
    @State
    private var retentionPreset: DownloadRetentionPreset
    @State
    private var watchedPolicy: WatchedPurgePolicy
    @State
    private var isEnabled: Bool

    @State
    private var candidates: [AutoDownloadCandidateSection] = []
    @State
    private var isLoadingCandidates = false
    @State
    private var searchText = ""

    init(
        existingRule: AutoDownloadRule? = nil,
        preselectedContainer: BaseItemDto? = nil
    ) {
        self.existingRule = existingRule
        self.preselectedContainer = preselectedContainer

        let defaultRetention = Defaults[.Downloads.defaultRetentionPreset]
        let defaultQuality = Defaults[.Downloads.defaultQuality]

        if let existingRule {
            _selectedSourceID = State(initialValue: existingRule.sourceID)
            _selectedSourceName = State(initialValue: existingRule.sourceName)
            _selectedSourceKind = State(initialValue: existingRule.sourceKind)
            _scope = State(initialValue: existingRule.scope)
            _quality = State(initialValue: existingRule.quality)
            _retentionPreset = State(initialValue: DownloadRetentionPreset(rawValue: existingRule.retentionDays ?? 0) ?? defaultRetention)
            _watchedPolicy = State(initialValue: existingRule.watchedPurgeOverride ?? Defaults[.Downloads.watchedPurgePolicy])
            _isEnabled = State(initialValue: existingRule.isEnabled)
        } else if let container = preselectedContainer {
            _selectedSourceID = State(initialValue: container.id ?? "")
            _selectedSourceName = State(initialValue: container.displayTitle)
            _selectedSourceKind = State(initialValue: AutoDownloadSourceKind.infer(from: container) ?? .folder)
            _scope = State(initialValue: container.type == .series ? .latestUnwatched(5) : .allItems)
            _quality = State(initialValue: defaultQuality)
            _retentionPreset = State(initialValue: defaultRetention)
            _watchedPolicy = State(initialValue: Defaults[.Downloads.watchedPurgePolicy])
            _isEnabled = State(initialValue: true)
        } else {
            _selectedSourceID = State(initialValue: "")
            _selectedSourceName = State(initialValue: "")
            _selectedSourceKind = State(initialValue: .folder)
            _scope = State(initialValue: .allItems)
            _quality = State(initialValue: defaultQuality)
            _retentionPreset = State(initialValue: defaultRetention)
            _watchedPolicy = State(initialValue: Defaults[.Downloads.watchedPurgePolicy])
            _isEnabled = State(initialValue: true)
        }
    }

    private var canSave: Bool {
        !selectedSourceID.isEmpty
    }

    @ContentBuilder
    var body: some View {
        NavigationStack {
            Form {
                if existingRule == nil, preselectedContainer == nil {
                    sourcePickerSection
                } else {
                    Section {
                        LabeledContent(selectedSourceKind.displayTitle) {
                            Label(selectedSourceName, systemImage: selectedSourceKind.systemImage)
                        }
                    }
                }

                Section {
                    Toggle(L10n.enabled, isOn: $isEnabled)

                    Picker(L10n.ruleScope, selection: $scope) {
                        ForEach(AutoDownloadScope.presets, id: \.self) { option in
                            Text(option.displayTitle)
                                .tag(option)
                        }
                    }

                    Picker(L10n.downloadQuality, selection: $quality) {
                        ForEach(DownloadQuality.allCases) { option in
                            Text(option.displayTitle)
                                .tag(option)
                        }
                    }
                }

                Section {
                    Picker(L10n.autoPurgeAge, selection: $retentionPreset) {
                        ForEach(DownloadRetentionPreset.allCases) { preset in
                            Text(preset.displayTitle)
                                .tag(preset)
                        }
                    }

                    Picker(L10n.deleteAfterWatched, selection: $watchedPolicy) {
                        ForEach(WatchedPurgePolicy.allCases) { policy in
                            Text(policy.displayTitle)
                                .tag(policy)
                        }
                    }
                } header: {
                    Text(L10n.retentionPolicy)
                } footer: {
                    Text(L10n.autoPurgeDescription)
                }

                if let existingRule {
                    Section {
                        Button(L10n.stopAutoDownload, role: .destructive) {
                            downloadManager.removeRule(id: existingRule.id, deleteDownloadedItems: false)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(L10n.autoDownload)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.cancel) {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.save) {
                        saveRule()
                    }
                    .disabled(!canSave)
                }
            }
            .task {
                guard existingRule == nil, preselectedContainer == nil else { return }

                isLoadingCandidates = true
                defer { isLoadingCandidates = false }
                candidates = await (try? downloadManager.fetchAutoDownloadCandidates()) ?? []
            }
        }
    }

    @ContentBuilder
    private var sourcePickerSection: some View {
        Section {
            if isLoadingCandidates {
                HStack {
                    ProgressView()
                    Text(L10n.selectAutoDownloadSource)
                        .foregroundStyle(.secondary)
                }
            } else if candidates.isEmpty {
                Text(L10n.noResults)
                    .foregroundStyle(.secondary)
            } else {
                TextField(L10n.search, text: $searchText)

                ForEach(candidates) { section in
                    let filtered = section.items.filter { item in
                        searchText.isEmpty || item.displayTitle.localizedCaseInsensitiveContains(searchText)
                    }
                    if !filtered.isEmpty {
                        DisclosureGroup(section.title) {
                            ForEach(filtered, id: \.id) { candidate in
                                let cid = candidate.id ?? ""
                                Button {
                                    selectedSourceID = cid
                                    selectedSourceName = candidate.displayTitle
                                    selectedSourceKind = section.kind
                                    scope = section.kind == .series ? .latestUnwatched(5) : .allItems
                                } label: {
                                    HStack {
                                        Label(candidate.displayTitle, systemImage: section.kind.systemImage)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if selectedSourceID == cid {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(.tint)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } header: {
            Text(L10n.selectAutoDownloadSource)
        }
    }

    private func saveRule() {
        let rule = AutoDownloadRule(
            id: existingRule?.id ?? UUID(),
            sourceID: selectedSourceID,
            sourceName: selectedSourceName,
            sourceKind: selectedSourceKind,
            scope: scope,
            quality: quality,
            retentionDays: retentionPreset.days,
            watchedPurgeOverride: watchedPolicy,
            isEnabled: isEnabled,
            createdAt: existingRule?.createdAt ?? Date(),
            lastSyncedAt: existingRule?.lastSyncedAt,
            lastSyncedItemCount: existingRule?.lastSyncedItemCount ?? 0,
            excludedItemIDs: existingRule?.excludedItemIDs ?? []
        )

        downloadManager.addOrUpdateRule(rule, syncImmediately: true)
        dismiss()
    }
}
