#!/usr/bin/env bash
# Creates two short 720p test videos (small, so the simulator can play them without lagging) for the test server (dev only, see README.md):
# H.264 + AAC in MP4 with an external SRT subtitle file, which plays directly, and
# HEVC 10-bit + AC3 in MKV with an embedded subtitle track, which usually needs transcoding (HLS).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

h264="media/Movies/TLS Test H264 (2026)"
hevc="media/Movies/TLS Test HEVC (2026)"
mkdir -p "$h264" "$hevc"

# One subtitle line every 5 seconds, so a missing subtitle is easy to see
subtitles() { # label
	for i in $(seq 0 11); do
		printf '%d\n00:00:%02d,000 --> 00:00:%02d,500\n%s subtitle %d\n\n' $((i + 1)) $((i * 5)) $((i * 5 + 4)) "$1" $((i + 1))
	done
}
subtitles "External" > "$h264/TLS Test H264 (2026).en.srt"
subtitles "Embedded" > media/embedded.srt

ffmpeg -hide_banner -loglevel error -y \
	-f lavfi -i "testsrc2=size=1280x720:rate=30" -f lavfi -i "sine=frequency=440:sample_rate=48000" -t 60 \
	-c:v libx264 -preset veryfast -pix_fmt yuv420p -c:a aac -b:a 128k -movflags +faststart \
	"$h264/TLS Test H264 (2026).mp4"

ffmpeg -hide_banner -loglevel error -y \
	-f lavfi -i "testsrc2=size=1280x720:rate=30" -f lavfi -i "sine=frequency=660:sample_rate=48000" -i media/embedded.srt -t 60 \
	-map 0:v -map 1:a -map 2:s \
	-c:v libx265 -preset ultrafast -x265-params log-level=error -pix_fmt yuv420p10le -tag:v hvc1 -c:a ac3 \
	-c:s srt -metadata:s:s:0 language=eng -metadata:s:s:0 title="Embedded" \
	"$hevc/TLS Test HEVC (2026).mkv"
rm media/embedded.srt

echo "Test videos in $HERE/media/Movies"
