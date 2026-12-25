//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import FactoryKit
import Foundation
import JellyfinAPI
import OrderedCollections

@Observable
@StatefulObservable
final class ServerUserAdminViewModel: ViewModel, Identifiable {

    @CasePathable
    enum Action {

        case cancel
        case refresh
        case getLibraries(isHidden: Bool? = false)
        case updatePolicy(UserPolicy)
        case updateConfiguration(UserConfiguration)
        case updateUsername(String)

        var transition: Transition {
            switch self {
            case .cancel:
                .to(.initial)

            case .refresh, .getLibraries:
                .to(.initial, then: .content)
                    .whenBackground(.refreshing)

            case .updatePolicy, .updateConfiguration, .updateUsername:
                .background(.updating)
            }
        }
    }

    enum BackgroundState {

        case updating
        case refreshing
    }

    enum Event {

        case error
        case updated
    }

    enum State {

        case initial
        case content
        case error
    }

    private var sharedLibraries = SharedBaseItems(wrappedValue: [])
    private var userRecord: UserRecord

    var libraries: [BaseItemDto] {
        sharedLibraries.wrappedValue
    }

    var user: UserDto {
        userRecord.snapshot
    }

    init(user: UserDto = dependency(\.currentUserSession)?.userData ?? UserDto()) {
        self.userRecord = .resolve(user)

        super.init()
    }

    @Function(\Action.Cases.refresh)
    private func _refresh() async throws {
        userRecord = try await requireUserSession().getUser(id: userRecord.id)
    }

    @Function(\Action.Cases.getLibraries)
    private func _getLibraries(_ isHidden: Bool?) async throws {
        let request = Paths.getMediaFolders(isHidden: isHidden)
        let response = try await send(request)

        sharedLibraries.wrappedValue = response.value.items ?? []
    }

    @Function(\Action.Cases.updatePolicy)
    private func _updatePolicy(_ policy: UserPolicy) async throws {
        guard let userID = user.id else {
            throw ErrorMessage("User ID is missing")
        }

        let request = Paths.updateUserPolicy(userID: userID, policy)
        try await send(request)

        userRecord = try await requireUserSession().getUser(id: userID)

        events.send(.updated)
    }

    @Function(\Action.Cases.updateConfiguration)
    private func _updateConfiguration(_ configuration: UserConfiguration) async throws {
        guard let userID = user.id else {
            throw ErrorMessage("User ID is missing")
        }

        userRecord = try await requireUserSession().updateUserConfiguration(configuration, for: userID)

        events.send(.updated)
    }

    @Function(\Action.Cases.updateUsername)
    private func _updateUsername(_ username: String) async throws {
        guard let userID = user.id else {
            throw ErrorMessage("User ID is missing")
        }

        var updatedUser = user
        updatedUser.name = username

        let request = Paths.updateUser(userID: userID, updatedUser)
        try await send(request)

        userRecord = try await requireUserSession().getUser(id: userID)
        events.send(.updated)
    }
}
