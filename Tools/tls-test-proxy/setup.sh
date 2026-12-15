#!/usr/bin/env bash
# Sets up the test Jellyfin server started by jellyfin.sh (dev only, see README.md):
# finishes the setup wizard with the user "test" (password "jellyfin"), adds /media/Movies as a Movies library
# with trickplay images, and creates them. Turns on subtitles for the user. Safe to run again.
set -euo pipefail

J="${JELLYFIN_URL:-http://localhost:8096}"
USER_NAME="${JELLYFIN_USER:-test}"
PASSWORD="${JELLYFIN_PASSWORD:-jellyfin}"
CLIENT='MediaBrowser Client="tls-test", Device="setup.sh", DeviceId="tls-test-setup", Version="1.0"'
JSON='Content-Type: application/json'

PYTHON="$(command -v python3.13 || command -v python3)"
py() { "$PYTHON" -I -c "$1"; }

echo "Waiting for Jellyfin on $J"
for _ in $(seq 1 60); do
	curl -sf "$J/System/Info/Public" >/dev/null && break
	sleep 2
done

if [ "$(curl -s "$J/System/Info/Public" | py 'import json,sys;print(json.load(sys.stdin)["StartupWizardCompleted"])')" = "False" ]; then
	echo "Finishing the setup wizard"
	curl -sf -X POST "$J/Startup/Configuration" -H "$JSON" -d '{"UICulture":"en-US","MetadataCountryCode":"US","PreferredMetadataLanguage":"en"}'
	curl -sf "$J/Startup/User" >/dev/null
	curl -sf -X POST "$J/Startup/User" -H "$JSON" -d "{\"Name\":\"$USER_NAME\",\"Password\":\"$PASSWORD\"}"
	curl -sf -X POST "$J/Startup/RemoteAccess" -H "$JSON" -d '{"EnableRemoteAccess":true}'
	curl -sf -X POST "$J/Startup/Complete"
fi

TOKEN="$(curl -sf -X POST "$J/Users/AuthenticateByName" -H "$JSON" -H "Authorization: $CLIENT" \
	-d "{\"Username\":\"$USER_NAME\",\"Pw\":\"$PASSWORD\"}" | py 'import json,sys;print(json.load(sys.stdin)["AccessToken"])')"
AUTH="$CLIENT, Token=\"$TOKEN\""

if ! curl -sf "$J/Library/VirtualFolders" -H "Authorization: $AUTH" | grep -q '"Name":"Movies"'; then
	echo "Adding the Movies library"
	curl -sf -X POST "$J/Library/VirtualFolders?name=Movies&collectionType=movies&refreshLibrary=true" \
		-H "Authorization: $AUTH" -H "$JSON" -d '{"LibraryOptions":{"PathInfos":[{"Path":"/media/Movies"}],"EnableRealtimeMonitor":false}}'
fi

echo "Turning on subtitles for the user"
USER_ID="$(curl -sf "$J/Users/Me" -H "Authorization: $AUTH" | py 'import json,sys;print(json.load(sys.stdin)["Id"])')"
curl -sf "$J/Users/$USER_ID" -H "Authorization: $AUTH" | py '
import json, sys
configuration = json.load(sys.stdin)["Configuration"]
configuration["SubtitleMode"] = "Always"
configuration["SubtitleLanguagePreference"] = "eng"
print(json.dumps(configuration))
' | curl -sf -X POST "$J/Users/Configuration?userId=$USER_ID" -H "Authorization: $AUTH" -H "$JSON" --data-binary @-

echo "Turning on trickplay images"
curl -sf "$J/Library/VirtualFolders" -H "Authorization: $AUTH" | py '
import json, sys
folder = next(f for f in json.load(sys.stdin) if f["Name"] == "Movies")
options = folder["LibraryOptions"]
options["EnableTrickplayImageExtraction"] = True
options["ExtractTrickplayImagesDuringLibraryScan"] = True
print(json.dumps({"Id": folder["ItemId"], "LibraryOptions": options}))
' | curl -sf -X POST "$J/Library/VirtualFolders/LibraryOptions" -H "Authorization: $AUTH" -H "$JSON" --data-binary @-

echo "Waiting for the library scan"
for _ in $(seq 1 60); do
	COUNT="$(curl -sf "$J/Items?Recursive=true&IncludeItemTypes=Movie" -H "Authorization: $AUTH" | py 'import json,sys;print(json.load(sys.stdin)["TotalRecordCount"])')"
	[ "$COUNT" -ge 2 ] && break
	sleep 2
done

echo "Creating trickplay images"
TASK="$(curl -sf "$J/ScheduledTasks" -H "Authorization: $AUTH" | py 'import json,sys;print(next(t["Id"] for t in json.load(sys.stdin) if t.get("Key") == "RefreshTrickplayImages"))')"
curl -sf -X POST "$J/ScheduledTasks/Running/$TASK" -H "Authorization: $AUTH"
for _ in $(seq 1 60); do
	sleep 3
	[ "$(curl -sf "$J/ScheduledTasks/$TASK" -H "Authorization: $AUTH" | py 'import json,sys;print(json.load(sys.stdin)["State"])')" = "Idle" ] && break
done

curl -sf "$J/Items?Recursive=true&IncludeItemTypes=Movie&Fields=Trickplay" -H "Authorization: $AUTH" | py '
import json, sys
for item in json.load(sys.stdin)["Items"]:
    print("  %s: poster %s, trickplay %s" % (item["Name"], "Primary" in item.get("ImageTags", {}), bool(item.get("Trickplay"))))
'
echo "Jellyfin is ready: $J, user $USER_NAME, password $PASSWORD"
