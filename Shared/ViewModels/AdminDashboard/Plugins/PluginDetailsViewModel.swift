//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI

@MainActor
@Observable
@StatefulObservable
final class PluginDetailsViewModel: ViewModel, @MainActor Identifiable {

    @CasePathable
    enum Action {

        case refresh
        case setEnabled(isEnabled: Bool)
        case install
        case uninstall

        var transition: Transition {
            switch self {
            case .refresh:
                .background(.refreshing)
            case .setEnabled, .install, .uninstall:
                .background(.updating)
            }
        }
    }

    enum BackgroundState {

        case refreshing
        case updating
    }

    enum Event {

        case error
    }

    enum State {

        case error
        case initial
    }

    private(set) var configurationPage: ConfigurationPageInfo?
    private(set) var manifest: VersionInfo?
    var package: PackageInfo?
    var plugin: PluginInfo

    var id: String? {
        plugin.normalizedID
    }

    var versions: [VersionInfo] {
        if let versions = package?.versions, versions.isNotEmpty {
            return versions
        }

        return manifest.map { [$0] } ?? []
    }

    init(plugin: PluginInfo, package: PackageInfo?) {
        self.plugin = plugin
        self.package = package
    }

    @Function(\Action.Cases.refresh)
    private func _refresh() async throws {
        try await getPlugin()

        guard plugin.isInstalled else {
            configurationPage = nil
            manifest = nil
            return
        }

        try await getConfigurationPage()
        try await getManifest()
    }

    private func getPlugin() async throws {
        guard let id else { return }

        let request = Paths.getPlugins
        let response = try await send(request)

        let plugins = response.value.filter { $0.normalizedID == id }

        if let current = plugins.first(where: \.isInstalled) ?? plugins.first {
            plugin = current
        } else if let package {
            plugin = PluginInfo(package: package)
        } else {
            plugin.status = .deleted
        }
    }

    private func getConfigurationPage() async throws {
        guard let id else { return }

        let request = Paths.getConfigurationPages()
        let response = try await send(request)

        let pages = response.value.filter { $0.pluginID?.uppercased().replacing("-", with: "") == id }

        configurationPage = pages.first { $0.enableInMainMenu == true } ?? pages.first
    }

    private func getManifest() async throws {
        guard let id else { return }

        let request = Paths.getPluginManifest(pluginID: id).withResponse(VersionInfo.self)
        let response = try await send(request)

        manifest = response.value
    }

    @Function(\Action.Cases.setEnabled)
    private func _setEnabled(_ isEnabled: Bool) async throws {
        guard let id = plugin.id, let version = plugin.version else {
            logger.error("Plugin ID or version is missing")
            throw ErrorMessage(L10n.unknownError)
        }

        let request = isEnabled
            ? Paths.enablePlugin(pluginID: id, version: version)
            : Paths.disablePlugin(pluginID: id, version: version)
        try await send(request)

        // Don't assume the result as disabling a plugin can vary in outcome
        try await _refresh()
    }

    @Function(\Action.Cases.install)
    private func _install() async throws {
        guard let name = plugin.name else {
            logger.error("Plugin name is missing")
            throw ErrorMessage(L10n.unknownError)
        }

        let request = Paths.installPackage(
            name: name,
            parameters: .init(assemblyGuid: plugin.id)
        )
        try await send(request)

        try await _refresh()
    }

    @Function(\Action.Cases.uninstall)
    private func _uninstall() async throws {
        guard let id = plugin.id, let version = plugin.version else {
            logger.error("Plugin ID or version is missing")
            throw ErrorMessage(L10n.unknownError)
        }

        let request = Paths.uninstallPluginByVersion(pluginID: id, version: version)
        try await send(request)

        try await _refresh()
    }
}
