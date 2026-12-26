## Ratings

Swiftfin shows ratings in the header of an item and in its About section. Each rating can be turned on, turned off, and reordered in **Settings > Advanced > Items > Media Attributes**. The selection is stored per user on the device and applies to both places.

| Rating                          | Scale | Source                      | Default |
| ------------------------------- | ----- | --------------------------- | ------- |
| Critic rating                   | 100   | Jellyfin `CriticRating`     | On      |
| Community rating                | 10    | Jellyfin `CommunityRating`  | On      |
| Rotten Tomatoes audience rating | 100   | `rottenTomatoesAudience`    | Off     |
| IMDb rating                     | 10    | `imdb`                      | Off     |
| Kinopoisk rating                | 10    | `kinopoisk`                 | Off     |
| TMDB rating                     | 10    | `tmdb`                      | Off     |

The critic and community ratings are always the values stored by the Jellyfin server. Which service they come from depends on the metadata providers of the library, for example the community rating is often the TMDB rating. Swiftfin never replaces them with the rating of a specific service, so turning on both can show the same number twice.

Ratings without a value are hidden. Both ratings out of 100 show a percent sign while a rating that is off by default is turned on.

### Additional ratings

Ratings that are off by default require the Additional Ratings plugin on the Jellyfin server. While at least one of them is turned on, Swiftfin sends one authenticated request to the **current Jellyfin server** when a movie, series, season, or episode is opened or refreshed:

```
GET /AdditionalRatings/Items/{itemId}
```

```json
{ "imdb": 8.2, "kinopoisk": 7.8, "rottenTomatoesAudience": 99, "tmdb": 8.149 }
```

- Every field is an optional number. An item without ratings is `200` with `{}`.
- `0` out of 10 means that there are no votes and is hidden, `0%` is shown.
- `404` means that the plugin is not installed. This and any other error hide the additional ratings, the rest of the item is not affected.

Swiftfin does not contact any rating service, and does not send this request while all additional ratings are turned off.

### Tests

`Tools/RatingTests/run.sh` tests the response, defaults, and formatting on macOS without building the app.
