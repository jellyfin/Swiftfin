//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Foundation

@MainActor
@Observable
class JumpProgressObserver {

    private(set) var amount: Duration = .zero
    private let timer: PokeIntervalTimer

    var expiration: AnyPublisher<Void, Never> {
        timer.eraseToAnyPublisher()
    }

    @ObservationIgnored
    private var timerCancellable: AnyCancellable?

    init(interval: TimeInterval = 2) {
        timer = .init(defaultInterval: interval)

        timerCancellable = timer
            .sink { [weak self] _ in
                self?.amount = .zero
            }
    }

    func reset() {
        timer.stop()
        amount = .zero
    }

    func record(_ offset: Duration) {
        guard offset != .zero else { return }

        let sameDirection = (amount < .zero) == (offset < .zero)
        amount = sameDirection ? amount + offset : offset
        timer.poke()
    }
}
