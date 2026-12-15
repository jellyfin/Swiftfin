# mTLS test proxy

A local [Caddy](https://caddyserver.com) reverse proxy for testing Swiftfin's custom CA and client certificate (mTLS) support against a real Jellyfin server. Development only.

| Port | Protocol | What it does |
|---|---|---|
| 8920 | https | Server certificate from a private CA. A client certificate is **required**. `/tls-test/test.m4a` is a short test audio file (created by `generate.sh`); everything else goes to Jellyfin. |
| 8921 | https | Server certificate from the same private CA. No client certificate. |
| 8922 | https | Expired server certificate (valid until 1 February 2020). |
| 8923 | https | Server certificate for `wrong.example`, so it does not match the address. |
| 8924 | https | Server certificate valid for 10 years, which iOS refuses (at most 825 days). |
| 8930 | http | Serves `ca.pem`, `client.p12`, `client-with-ca.p12` (a client certificate from the server CA, with that CA) and `client-expired.p12` (expired on 1 February 2020), for "Import from URL". |

The proxy forwards requests to `JELLYFIN_UPSTREAM` (default `localhost:8096`) and keeps the path.

## Setup

Install the tools once (MacPorts):

```sh
sudo port install caddy colima docker
colima start
```

Start a test Jellyfin server in Docker. The first run creates two short test videos in `media/` with ffmpeg (`media.sh`):

- H.264 + AAC in MP4, which plays directly
- HEVC 10-bit + AC3 in MKV, which usually needs transcoding (HLS)

```sh
Tools/tls-test-proxy/jellyfin.sh
```

`jellyfin.sh` then runs `setup.sh`, which finishes the setup wizard with the user `test` (password `jellyfin`), adds `/media/Movies` as a Movies library and creates trickplay images, so posters and scrubbing previews can be tested too. `setup.sh` is safe to run again.

Start the proxy. The first run creates the certificates in `certs/`:

```sh
Tools/tls-test-proxy/run.sh
# or with a server on another machine:
JELLYFIN_UPSTREAM=192.168.1.10:8096 Tools/tls-test-proxy/run.sh
```

To create new certificates, run `Tools/tls-test-proxy/generate.sh`. It uses the LAN address of `en0` in the server certificate, so a real device can also connect. Set `LAN_IP` to change it. The password of `client.p12` is `jellyfin` (set `P12_PASSWORD` to change it).

`certs/`, `media/` and `jellyfin/` are ignored by git.

## Check with curl

```sh
cd Tools/tls-test-proxy
# Works:
curl --cacert certs/ca.pem --cert certs/client.pem --key certs/client.key https://localhost:8920/System/Info/Public
# Fails, no client certificate:
curl --cacert certs/ca.pem https://localhost:8920/System/Info/Public
# Works, custom CA only:
curl --cacert certs/ca.pem https://localhost:8921/System/Info/Public
```

## Test in the app (simulator)

1. Connect to `https://localhost:8920`.
2. The app says the certificate is not trusted. Choose **Import certificate**, then **Import from URL**, and enter `http://localhost:8930/ca.pem`.
3. Connect again. The app says the server requires a client certificate. Import `http://localhost:8930/client.p12` the same way and enter the password `jellyfin`. The file also holds the CA that issued the client certificate, so the app asks whether to trust it. Choose **Skip**: it is not the CA of the server.
4. Connect again. Sign in, check the images on the home screen, and play both test videos with each player (Settings → Advanced → Video Player → Player: MPV and AVPlayer).

On iOS you can also use **Import from file** and pick `certs/ca.pem` or `certs/client.p12`. To put them in the simulator, drag them onto its window and save them in Files, or copy them into the Documents folder of the app (`xcrun simctl get_app_container booted org.jellyfin.swiftfin data`), which shows up as On My iPhone › Swiftfin.

One file can also be enough when the same CA issued the server and the client certificate: `client-with-ca.p12` holds such a client certificate and the server CA. Import only that file on a fresh address and choose **Trust** when the app asks. iOS only reads the CA certificates of the client certificate chain from a .p12 file, other certificates in it are ignored.

You can also add the certificates before connecting: type the address, then use **Advanced → Certificates** under the URL field. After signing in, they are under **Settings → Server → Certificates**.

To check the error messages, connect to ports 8922 and 8923 and import `ca.pem` for each when asked. The import is tested and undone, and the app explains why: expired or wrong address. Port 8924 fails at once with "refused by the system", because iOS refuses a certificate valid for more than 825 days before it looks at the CA, so the app does not offer an import.

To check an expired client certificate, import `http://localhost:8930/client-expired.p12` (password `jellyfin`) for 8920.

On a real device, use the Mac's LAN address instead of `localhost`.

## Automatic UI test

`ui-test.sh` runs all the steps above in an iOS or tvOS simulator with XCUITest (`Tools/Screenshots/Tests/TLSCertificateTests.swift`). Start `jellyfin.sh` and `run.sh` first. The tests are:

- `testBrokenCertificates`: the error messages of ports 8922, 8923 and 8924.
- `testClientCertificate`: the CA and client certificate import on 8920 (with a wrong password first), then sign in.
- `testImportFromFile` (iOS only): removes the client certificate and the CA of 8920 and imports them again with the system file picker. The script copies `ca.pem` and `client.p12` into the Documents folder of the app (On My iPhone › Swiftfin).
- `testPlaybackWithAVPlayer` and `testPlaybackWithMPV`: both test videos with each player.
- `testRemoveServer`: deletes the server, then checks that 8920 is not trusted again and has no certificates. Then it imports only `client-with-ca.p12` and trusts its CA, which is enough to connect. It signs out, so it runs last.

All tests after `testClientCertificate` need the signed in app that it leaves behind.

```sh
Tools/tls-test-proxy/ui-test.sh                                # all tests, simulator "iPhone 17"
Tools/tls-test-proxy/ui-test.sh "iPhone 17 Pro"                # another simulator, by name or id
Tools/tls-test-proxy/ui-test.sh "Apple TV 4K (3rd generation)" # tvOS
TEST=testClientCertificate ui-test.sh                          # some tests only, separated by spaces
KEEP_APP=1 TEST=testPlaybackWithAVPlayer ui-test.sh            # again, without a fresh app
```

Unless `KEEP_APP` is set, the script removes the app and resets the simulator keychain first. The tests are skipped unless `TLS_TEST` is set, so screenshot runs do not need the proxy. On tvOS the test uses the remote: the focus moves with the arrows, text goes in with the full screen keyboard, and Menu leaves the player.

## How the app uses the certificates

- **API calls, images, the websocket and trickplay** answer the TLS challenges in a URLSession delegate (`CertificateSessionDelegate`).
- **The web view** answers them in its `WKNavigationDelegate`.
- **mpv** gets the CA, the client certificate and its key as PEM files (`tls-ca-file`, `tls-cert-file`, `tls-key-file`).
- **The native player (AVPlayer)** can't answer TLS challenges: AVFoundation never passes them to the app for media. For servers with certificates, the player loads media through a local proxy (`LoopbackProxy`). It listens on `127.0.0.1` only, and its URLs contain a random secret.
- **Chromecast** is not supported, because the device loads the media itself.
