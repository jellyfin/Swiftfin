# Plex support

Swiftfin's screens only know Jellyfin. A Plex server is supported by translating between the two in [`Shared/PlexBridge`](../Shared/PlexBridge).

- A Plex server is stored with `/plex-bridge` at the end of its URL. `PlexURLProtocol` answers every request below that path by calling Plex and returning Jellyfin's JSON.
- Video, audio and subtitles don't pass through the bridge. `PlexBridge.playerURL(for:)` gives players a direct Plex URL.
- "Sign in with Plex" (`PlexSignInViewModel`) opens Plex's own page on iPhone and iPad, and shows a code for plex.tv/link on Apple TV. The app never sees a password.
- After signing in, the account's servers are looked up, so no address has to be typed. The home, internet and relay addresses that Plex reports are saved as connections, and the app switches between them.
- Favorites are the person's Plex Watchlist (`PlexWatchlist`), so the heart is only offered for movies and shows. The Watchlist belongs to the plex.tv account, not the server, and needs the account's own token.

## Not supported

Music and photo libraries, Live TV, trailers streamed from the internet, scrubbing previews, multi-part files, and Jellyfin's server administration. Changes made in another Plex app appear after a refresh, because Plex has no equivalent of Jellyfin's socket.

## Testing

```bash
$ cd Tools/PlexBridge && swift test
```

## Letterboxd ratings

Movie pages show Letterboxd's average when an MDBList key is saved under Settings, Advanced, Items. Letterboxd's own API isn't open to personal projects, and its terms forbid scraping. [MDBList's rules](https://docs.mdblist.com/docs/api_usage) require everyone to use their own key and allow caching for 7 days, so never commit a key. A private build can include one by setting `MDBLIST_API_KEY` in the git-ignored `XcodeConfig/DevelopmentTeam.xcconfig`, which also hides the setting. Anyone with the app can extract that key.
