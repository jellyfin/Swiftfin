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
final class ServerTaskViewModel: ViewModel, @MainActor Identifiable {

    @CasePathable
    enum Action {

        case start
        case stop
        case addTrigger(TaskTriggerInfo)
        case removeTrigger(TaskTriggerInfo)

        var transition: Transition {
            .background(.updating)
        }
    }

    enum BackgroundState {

        case updating
    }

    enum Event {

        case error
    }

    enum State {

        case error
        case initial
    }

    var task: TaskInfo

    var id: String? {
        task.id
    }

    init(task: TaskInfo) {
        self.task = task
    }

    @Function(\Action.Cases.start)
    private func _start() async throws {
        guard let id = task.id else { return }

        task.state = .running

        let request = Paths.startTask(taskID: id)
        try await send(request)
    }

    @Function(\Action.Cases.stop)
    private func _stop() async throws {
        guard let id = task.id else { return }

        task.state = .cancelling

        let request = Paths.stopTask(taskID: id)
        try await send(request)
    }

    @Function(\Action.Cases.addTrigger)
    private func _addTrigger(_ trigger: TaskTriggerInfo) async throws {
        let updatedTriggers = (task.triggers ?? [])
            .appending(trigger)

        try await updateTriggers(updatedTriggers)
    }

    @Function(\Action.Cases.removeTrigger)
    private func _removeTrigger(_ trigger: TaskTriggerInfo) async throws {
        let updatedTriggers = (task.triggers ?? [])
            .filtering { $0 == trigger }

        try await updateTriggers(updatedTriggers)
    }

    private func updateTriggers(_ updatedTriggers: [TaskTriggerInfo]) async throws {
        guard let id = task.id else { return }

        let previousTriggers = task.triggers
        task.triggers = updatedTriggers

        do {
            let updateRequest = Paths.updateTask(taskID: id, updatedTriggers)
            try await send(updateRequest)
        } catch {
            task.triggers = previousTriggers
            throw error
        }
    }
}
