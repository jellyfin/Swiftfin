//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AsyncAlgorithms
import Combine
import Foundation
import JellyfinAPI
import Logging

@MainActor
extension UserSession {

    var userData: UserDto {
        currentUser.value ?? UserDto(id: user.id)
    }

    var isAutoPlayEnabled: Bool {
        currentUser.pendingAutoPlay ?? (userData.configuration?.enableNextEpisodeAutoPlay == true)
    }

    func setAutoPlay(_ enabled: Bool) async throws {
        let isSaving = currentUser.pendingAutoPlay != nil
        currentUser.pendingAutoPlay = enabled
        guard !isSaving else { return }

        defer { currentUser.pendingAutoPlay = nil }

        let changes = ObservableValues { [currentUser] in currentUser.pendingAutoPlay }
        for await requested in changes.debounce(for: .milliseconds(200)) {
            guard let requested else { return }
            guard requested == currentUser.pendingAutoPlay else { continue }

            var configuration = userData.configuration ?? UserConfiguration()
            guard requested != (configuration.enableNextEpisodeAutoPlay ?? false) else { return }

            configuration.enableNextEpisodeAutoPlay = requested

            do {
                _ = try await updateUserConfiguration(configuration, for: user.id)
                if currentUser.pendingAutoPlay == requested {
                    return
                }
            } catch where currentUser.pendingAutoPlay != requested {
                continue
            }
        }
    }

    /// Only account changes affecting library visibility require a collection refresh.
    var userLibraryChanges: AnyPublisher<Void, Never> {
        users.changes
            .compactMap { [userID = user.id] change -> UserDto? in
                guard case let .updated(data) = change, data.id == userID else { return nil }

                return data
            }
            .prepend(userData)
            .removeDuplicates {
                $0.policy == $1.policy &&
                    $0.configuration?.latestItemsExcludes == $1.configuration?.latestItemsExcludes &&
                    $0.configuration?.myMediaExcludes == $1.configuration?.myMediaExcludes &&
                    $0.configuration?.groupedFolders == $1.configuration?.groupedFolders
            }
            .dropFirst()
            .map { _ in () }
            .eraseToAnyPublisher()
    }

    func getUser(id: String) async throws -> UserRecord {
        let request = Paths.getUserByID(userID: id)
        let response = try await send(request)
        guard response.value.id == id else { throw UserStore.StoreError.invalidUserID }

        let record = try users.record(for: response.value)
        guard record.value != nil else { throw UserStore.StoreError.userUnavailable }

        return record
    }

    func updateUserConfiguration(_ configuration: UserConfiguration, for userID: String) async throws -> UserRecord {
        try await send(Paths.updateUserConfiguration(userID: userID, configuration))
        return try await getUser(id: userID)
    }

    func observeUserChanges() {
        userChanges.removeAll()
        userRefresh?.cancel()
        userRefresh = nil
        guard users.isActive else { return }

        // Seed the active account before views or socket messages access it.
        _ = currentUser

        userLibraryChanges
            .sink { [weak self] in
                self?.items.libraryDidChange()
            }
            .store(in: &userChanges)

        users.changes
            .sink { [weak self] change in
                guard let self,
                      self.users.isActive,
                      case let .updated(data) = change,
                      let storedUser = StoredValues[.User.users].first(where: {
                          $0.id == data.id && $0.serverID == self.server.id
                      }) else { return }

                storedUser.updateUserData(data)
            }
            .store(in: &userChanges)

        serverSocketManager.events
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                guard let self, self.users.isActive, !self.userChanges.isEmpty else { return }

                switch event {
                case .connected:
                    // Recover account changes missed while disconnected or backgrounded.
                    self.refreshCurrentUser()

                case let .message(message):
                    try? self.users.receive(message)

                default:
                    break
                }
            }
            .store(in: &userChanges)

        // Plex has no socket to report a connection.
        if PlexBridge.isPlex(server.currentURL) {
            refreshCurrentUser()
        }
    }

    private func refreshCurrentUser() {
        userRefresh?.cancel()
        userRefresh = Task { @MainActor [weak self] in
            guard let self else { return }

            do {
                _ = try await self.getUser(id: self.user.id)
            } catch is CancellationError {
            } catch {
                Logger.swiftfin().error("Unable to refresh current user: \(error.localizedDescription)")
            }
        }
    }
}
