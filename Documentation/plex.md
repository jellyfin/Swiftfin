# Plex support

Swiftfin's screens only know Jellyfin. A Plex server is supported by translating between the two in [`Shared/PlexBridge`](../Shared/PlexBridge).

- A Plex server is stored with `/plex-bridge` at the end of its URL. `PlexURLProtocol` answers every request below that path by calling Plex and returning Jellyfin's JSON.
- Video, audio and subtitles don't pass through the bridge. `PlexBridge.playerURL(for:)` gives players a direct Plex URL.
- Sign-in reuses the Quick Connect screen with the code from plex.tv/link, or a Plex email and password.

## Not supported

Music and photo libraries, Live TV, favorites, trailers streamed from the internet, scrubbing previews, multi-part files, and Jellyfin's server administration. Changes made in another Plex app appear after a refresh, because Plex has no equivalent of Jellyfin's socket.

## Testing

```bash
$ cd Tools/PlexBridge && swift test
```
