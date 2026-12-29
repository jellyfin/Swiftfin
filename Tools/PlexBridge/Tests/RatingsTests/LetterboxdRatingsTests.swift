//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
@testable import Ratings
import XCTest

final class LetterboxdRatingsTests: XCTestCase {

    private func stars(_ json: String) throws -> Double? {
        try MDBList.letterboxdRating(from: Data(json.utf8))?.stars
    }

    func testReadsLetterboxdRating() throws {
        XCTAssertEqual(try stars(#"{"title":"A","ratings":[{"source":"imdb","value":7.4},{"source":"letterboxd","value":3.9,"score":78}]}"#), 3.9)
        XCTAssertEqual(try stars(#"{"ratings":[{"source":"letterboxd","value":7.8}]}"#), 3.9)
        XCTAssertNil(try stars(#"{"ratings":[{"source":"letterboxd","value":null}]}"#))
        XCTAssertNil(try stars(#"{"ratings":[{"source":"imdb","value":7.4}]}"#))
        XCTAssertNil(try stars("{}"))
    }

    func testPath() {
        XCTAssertEqual(MDBList.path(providerIDs: ["Tmdb": "12", "Imdb": "tt34"]), "tmdb/movie/12")
        XCTAssertEqual(MDBList.path(providerIDs: ["Imdb": "tt34"]), "imdb/movie/tt34")
        XCTAssertNil(MDBList.path(providerIDs: ["Tmdb": "../user"]))
        XCTAssertNil(MDBList.path(providerIDs: nil))
    }

    func testNoLookupWithoutKeyOrServer() async {
        let ratings = LetterboxdRatings(baseURL: URL(string: "http://127.0.0.1:1")!, file: nil)
        let withoutKey = await ratings.rating(providerIDs: ["Tmdb": "12"], key: "")
        let unreachable = await ratings.rating(providerIDs: ["Tmdb": "12"], key: "k")
        XCTAssertNil(withoutKey)
        XCTAssertNil(unreachable)
    }
}
