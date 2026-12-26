//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

// Run with `Tools/RatingTests/run.sh`.

var failures = 0

func expect<Value: Equatable>(_ actual: Value, _ expected: Value, _ name: String) {
    guard actual != expected else { return }

    failures += 1
    print("FAILED \(name): expected \(expected), got \(actual)")
}

func decode(_ json: String) -> AdditionalRatings? {
    try? JSONDecoder().decode(AdditionalRatings.self, from: Data(json.utf8))
}

func values(_ ratings: AdditionalRatings?, item: BaseItemDto = .init()) -> [ItemRating: Float] {
    ItemRating.allCases.reduce(into: [:]) { result, rating in
        result[rating] = rating.value(for: item, additionalRatings: ratings)
    }
}

let locale = Locale(identifier: "en_US")
let item = BaseItemDto(communityRating: 6.5, criticRating: 92)

// MARK: Response

let full = decode(#"{"imdb":8.2,"kinopoisk":7.8,"rottenTomatoesAudience":99,"tmdb":8.149}"#)
expect(values(full), [.imdb: 8.2, .kinopoisk: 7.8, .audience: 99, .tmdb: 8.149], "full response")
expect(decode("{}"), AdditionalRatings(), "empty response")
expect(values(decode("{}")), [:], "empty response hides ratings")
expect(values(decode(#"{"imdb":null,"tmdb":7,"other":1}"#)), [.tmdb: 7], "partial response")
expect(decode(#"{"imdb":"8.2"}"#), nil, "unexpected types are an error")
expect(values(nil), [:], "missing plugin")
expect(Paths.getAdditionalRatings(itemID: "abc").path, "/AdditionalRatings/Items/abc", "path")
expect(Paths.getAdditionalRatings(itemID: "abc").method, "GET", "method")

// MARK: Native ratings

expect(values(nil, item: item), [.community: 6.5, .critics: 92], "native ratings without plugin")
expect(values(full, item: item)[.community], 6.5, "community is not replaced")
expect(values(full, item: item)[.critics], 92, "critics is not replaced")

// MARK: Bounds

expect(values(.init(imdb: 0, kinopoisk: 0, rottenTomatoesAudience: 0, tmdb: 0)), [.audience: 0], "zero is only valid for percent")
expect(values(.init(imdb: 10, kinopoisk: 10.1, rottenTomatoesAudience: 100, tmdb: -1)), [.imdb: 10, .audience: 100], "bounds")
expect(values(.init(imdb: .nan, rottenTomatoesAudience: .infinity)), [:], "not finite")

// MARK: Settings

expect(
    ItemViewAttribute.defaultAttributes,
    [.ratingCritics, .ratingCommunity, .ratingOfficial, .videoQuality, .audioChannels, .subtitles],
    "defaults are unchanged"
)
expect(ItemViewAttribute.defaultAttributes.hasAdditionalRatings, false, "nothing is requested by default")
expect(ItemRating.allCases.count, ItemViewAttribute.allCases.compactMap(\.rating).count, "every rating has a setting")
for attribute in ItemViewAttribute.allCases {
    expect([attribute].hasAdditionalRatings, attribute.rating?.isAdditional == true, "request for \(attribute)")
}

let stored = #"["ratingCritics","ratingCommunity","ratingOfficial","videoQuality","audioChannels","subtitles"]"#
expect(
    try? JSONDecoder().decode([ItemViewAttribute].self, from: Data(stored.utf8)),
    ItemViewAttribute.defaultAttributes,
    "settings of earlier versions"
)

// MARK: Format

func format(_ value: Float, _ rating: ItemRating, percentSign: Bool = true) -> String {
    ItemRatingFormatStyle.itemRating(rating, showsPercentSign: percentSign).locale(locale).format(value)
}

func spoken(_ value: Float, _ rating: ItemRating) -> String {
    ItemRatingFormatStyle.itemRating(rating, showsPercentSign: true).locale(locale).accessibilityFormat.format(value)
}

expect(format(92, .critics, percentSign: false), "92", "critics by default")
expect(format(6.5, .community, percentSign: false), "6.5", "community by default")
expect(format(92, .critics), "92%", "critics")
expect(format(99, .audience), "99%", "audience")
expect(format(0, .audience), "0%", "audience zero")
expect(format(8.149, .tmdb), "8.1", "tmdb")
expect(format(8, .imdb), "8.0", "imdb")
expect(
    ItemRatingFormatStyle.itemRating(.kinopoisk, showsPercentSign: true).locale(.init(identifier: "ru_RU")).format(7.8),
    "7,8",
    "decimal separator"
)
expect(spoken(8.2, .imdb), "IMDb rating: 8.2 out of 10", "spoken imdb")
expect(spoken(99, .audience), "Rotten Tomatoes audience rating: 99%", "spoken audience")
expect(spoken(92, .critics), "Critic rating: 92%", "spoken critics")
expect(spoken(6.5, .community), "Community rating: 6.5 out of 10", "spoken community")
expect(ItemRatingFormatStyle.communityRating.poster.locale(locale).format(8), "★ 8", "poster community")
expect(ItemRatingFormatStyle.criticRating.poster.locale(locale).format(92), "92% critics", "poster critics")

print(failures == 0 ? "Rating tests passed." : "\(failures) rating test(s) failed.")
exit(failures == 0 ? 0 : 1)
