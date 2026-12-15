#!/usr/bin/env bash
# Runs the certificate UI test (TLSCertificateTests) in an iOS or tvOS simulator against the mTLS test proxy (dev only, see README.md).
# Start ./jellyfin.sh and ./run.sh first. The test starts from a fresh app: it removes the app and its keychain items.
# Usage: ui-test.sh [simulator id or name] (default: "iPhone 17", for tvOS for example "Apple TV 4K (3rd generation)")
# Tests: testBrokenCertificates, testClientCertificate (CA, client certificate, sign in),
# testPlaybackWithAVPlayer and testPlaybackWithMPV (both need the signed in app from testClientCertificate),
# testImportFromFile (iOS only) and testRemoveServer (deletes the server and signs out) need it too.
# To run some tests only: TEST="testPlaybackWithAVPlayer testPlaybackWithMPV" ui-test.sh
# KEEP_APP=1 keeps the app and its certificates, so the playback tests can run again on their own.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE/../.."

DEVICE="${1:-iPhone 17}"
if [[ ! "$DEVICE" =~ ^[0-9A-F-]{36}$ ]]; then
	DEVICE="$(xcrun simctl list devices available | grep -F "    $DEVICE (" | head -1 | grep -oE '[0-9A-F-]{36}')"
fi

# The runtime line above the device says which platform it is
if xcrun simctl list devices available | grep -E -- "^-- |$DEVICE" | grep -B1 -F "$DEVICE" | head -1 | grep -q tvOS; then
	SCHEME="Swiftfin tvOS"
	TESTS="Swiftfin tvOS Screenshots"
	PLATFORM_SETTINGS=(ARCHS=x86_64)
else
	SCHEME="Swiftfin"
	TESTS="Swiftfin iOS Screenshots"
	PLATFORM_SETTINGS=()
fi

curl -sf --cacert "$HERE/certs/ca.pem" https://localhost:8921/System/Info/Public >/dev/null ||
	{ echo "The test proxy or Jellyfin is not running. Start jellyfin.sh and run.sh first." >&2; exit 1; }

"$HERE/check-log.sh" --clear
xcrun simctl boot "$DEVICE" 2>/dev/null || true

if [[ -z "${KEEP_APP:-}" ]]; then
	xcrun simctl uninstall "$DEVICE" org.jellyfin.swiftfin || true
	xcrun simctl keychain "$DEVICE" reset
fi

if [[ "$SCHEME" == Swiftfin ]]; then
	# testImportFromFile picks these files in On My iPhone › Swiftfin, the Documents folder of the app.
	# A fresh app is installed by xcodebuild, so wait for it in the background.
	(
		for _ in $(seq 300); do
			if APP="$(xcrun simctl get_app_container "$DEVICE" org.jellyfin.swiftfin data 2>/dev/null)"; then
				mkdir -p "$APP/Documents"
				cp "$HERE/certs/ca.pem" "$HERE/certs/client.p12" "$APP/Documents/"
				exit
			fi
			sleep 2
		done
	) &
fi

ONLY=()
for test in ${TEST:-}; do
	ONLY+=(-only-testing:"$TESTS/TLSCertificateTests/$test")
done
[[ ${#ONLY[@]} -gt 0 ]] || ONLY=(-only-testing:"$TESTS/TLSCertificateTests")

# TEST_RUNNER_ variables reach the test process without the prefix
status=0
TEST_RUNNER_TLS_TEST=1 xcodebuild test \
	-project Swiftfin.xcodeproj \
	-scheme "$SCHEME" \
	-destination "id=$DEVICE" \
	"${ONLY[@]}" \
	-skipMacroValidation -skipPackagePluginValidation -disableAutomaticPackageResolution \
	ONLY_ACTIVE_ARCH=YES ${PLATFORM_SETTINGS[@]+"${PLATFORM_SETTINGS[@]}"} \
	CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
	"${@:2}" || status=$?

"$HERE/check-log.sh" || true
exit $status
