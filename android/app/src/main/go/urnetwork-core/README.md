# URnetwork core (`liburnetwork.so`)

The «URnetwork» core runs URnetwork's own SDK ([github.com/urnetwork/sdk](https://github.com/urnetwork/sdk),
MPL-2.0, © BringYour, Inc.) as a child process of SV VPN, built from the Go files in this folder.
The SDK itself is used unmodified; these files are the core program around it.

**Credit:** this core is adapted from MLM VPN's `third_party/urnetwork-core`
(https://github.com/mlmvpn/mlmvpn_android, GPL-3.0). Original developer: **mlmvpn**.
SV VPN changes: the module name, device description/version strings and the build
integration. The SDK calls, protocol and event contract are unchanged.

It is not URnetwork's gomobile AAR: SV VPN runs it as a child process, so a Go crash
ends the core, not the app.

## What the program does

One binary, picked by flags (see the comment at the top of `main.go`):

| job | flags | used by |
|---|---|---|
| make an instant account (terms accepted on the screen) | `-create` | the onboarding screen |
| sign in with a recovery phrase | `-restore` (phrase on stdin) | the account page |
| one API call (`/subscription/balance`, `/network/provider-locations`) | `-api balance\|locations -out FILE` | the usage card, the location picker |
| run a device | `-socks ADDR [-tun-sock PATH] [-location JSON] [-blocker] [-rules FILE] -control` | SV VPN's embedded URnetwork engine (`-socks` mode) |

- **SV VPN** starts the core with `-socks 127.0.0.1:PORT -blocker -control` and points sing-box at
  the local SOCKS5 server (CONNECT and UDP ASSOCIATE through the providers); the state folder is
  `files/urnetwork/tile` and the account token is `files/urnetwork/account/jwt`.
- **Upstream extra modes** (kept unchanged from MLM VPN): `-tun-sock` hands a VPN TUN to the core
  over a unix socket (`SCM_RIGHTS`) and carries it on the SDK's own packet path
  (`sdk.NewIoLoop`); the TUN takes the addresses and the resolver the SDK chose (`tunaddr` event);
  plain DNS to that resolver is upgraded to DoH inside the tunnel, where URnetwork's ad blocker
  works. The other jobs (MAE, Scout) use the same local SOCKS5 server.
- **Routing rules** (`-rules`): `local` entries are routed around the providers with the SDK's own
  per-host routing overrides (smart Iran: every Iranian range and every `.ir` name; the transport's
  «outside the tunnel» list), `block` entries are dropped (the «blocked» list).
- Every job runs in a folder of its own (`files/urnetwork/<job>`), as a device of its own in the
  account; the account's network token is one file all of them read (`files/urnetwork/account/jwt`).
- Events go to stdout as `[ur] ev {json}` lines: the provider window (`window`), the providers'
  countries (`providers`), the contract status (`contract`: balance used up), the client limit
  (`limit`), the blocker and its counts, the TUN's addresses, sign-in refusals. The app reads
  nothing else (`android/app/src/main/kotlin/com/takwan/takvpn/EmbeddedCores.kt`).

## Sources (pinned)

| module | repository | commit |
|---|---|---|
| sdk | https://github.com/urnetwork/sdk | `a9197cdc58535131442ee683b1dc32096f0245aa` |
| connect | https://github.com/urnetwork/connect | `3514941067d8939b6d661ff9875aa773e97b259b` |
| glog | https://github.com/urnetwork/glog | `fe810311aa908259ff133ce502bbf0618dd46a0c` |
| goidenticons | https://github.com/urnetwork/goidenticons | `e94d63579c6b9031d8e110d75cb1f0a9d15ea30a` |
| gvisor | https://github.com/urnetwork/gvisor | `c0783dba2eeff7b79692a7f122ffee5f8bd837c1` |

`go.mod` replaces them with sibling folders: clone each at its commit next to a folder holding these
files (`../sdk`, `../connect`, …), the way `go.mod` names them. `connect`'s `sctp` replacement is
inside the connect checkout.

## Build

Go 1.27 (the wrapper's `go.mod` replaces the pinned modules with sibling folders), no cgo,
arm64 only (Go cannot build `android/arm` without cgo):

```bash
CGO_ENABLED=0 GOOS=android GOARCH=arm64 go build -trimpath -ldflags "-s -w -checklinkname=0" -o liburnetwork.so .
```

`-checklinkname=0` is required: `wlynxg/anet` (Android interface listing) links to runtime
internals. In SV VPN the Gradle task `prepareUrnetworkCore` (`android/app/build.gradle.kts`)
downloads the pinned tarballs, lays out the sibling folders and runs this command; the result
goes to `android/build/generated/urnetworkJniLibs/arm64-v8a/liburnetwork.so` (about 48 MB,
handed to Android as `liburnetwork.so` in the universal APK).
