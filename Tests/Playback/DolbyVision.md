# Local MPV Dolby Vision negotiation on iOS

Use automatic compatibility, a Jellyfin server with transcoding enabled, the reported Dolby Vision Profile 8.1 sample, and a plain HDR10 file. Use the same server, audio track, bitrate and subtitle settings for each comparison. Capture the HDR10 and capable-device control requests on the base build before repeating them on the changed build.

| Device | File | Force HDR to transcode | Force Dolby Vision to transcode | Expected result |
| --- | --- | --- | --- | --- |
| Seventh-generation iPad | Profile 8.1 | Off | Off | Video encoded |
| Seventh-generation iPad | HDR10 | Off | Off | Same negotiation as base |
| Dolby Vision-capable iPad | Profile 8.1 | Off | Off | Same negotiation as base |
| Dolby Vision-capable iPad | Profile 8.1 | Off | On | Video encoded |

For each encoded case, inspect the posted playback-info body. Assert that AllowVideoStreamCopy, EnableDirectPlay and EnableDirectStream are false, EnableTranscoding is true, and AllowAudioStreamCopy is absent or true. Check the matching server FFmpeg log for a video encoder and play through the timestamp where playback originally failed.

For each control, compare the same request fields and the resulting playback method with the base build.
