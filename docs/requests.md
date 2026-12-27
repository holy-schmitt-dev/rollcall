# What the app sends

Every request Roll Call makes, where the code is and the level it belongs to. All of it lives in `Sources/NetworkMapCore/Discovery/`; `RequestAuditTests` fails the build if code anywhere else opens a socket, makes a web request or runs a program.

There are two levels. Listening rows are sent as soon as the app opens. Looking-closely rows are sent in the close look that follows, on every network the Mac joins. The limits that apply to every row are listed under the table.

| What is sent | Code | Level |
|---|---|---|
| Multicast DNS questions to 224.0.0.251, port 5353: which services exist, each service's details, each host's address | `ServiceBrowser.swift`, `ServiceAssembler.swift`, `SocketKit.swift` | Listening |
| One multicast DNS question, to learn whether macOS allows local network access | `RouterClient.swift` (`LiveAccessCheck`) | Both |
| UPnP search to 239.255.255.250, port 1900 | `UPnPClient.swift` | Listening |
| HTTP GET of the description a device advertised, only at the address that answered the search | `UPnPClient.swift`, `LocalHTTP.swift` | Listening |
| Reading the Mac's neighbour table with `arp -a`. Nothing leaves the Mac | `Neighbours.swift`, `SocketKit.swift` (`ToolRunner`) | Listening |
| Reading the Mac's own address and default route (`getifaddrs`, `route -n get default`). Nothing leaves the Mac | `Subnet.swift` | Both |
| Ping (ICMP echo) to a device that announced itself | `Pinger.swift` | Listening |
| Reverse-name DNS question sent to the router's own address, port 53, for a device already found | `RouterClient.swift` (`LiveRouterNames`) | Listening |
| Ping to every address on the subnet, at most 254 | `Pinger.swift` | Looking closely |
| The same reverse-name question for every address that answers | `RouterClient.swift` (`LiveRouterNames`) | Looking closely |
| TCP connection attempt on each listed port, closed at once | `PortChecker.swift` | Looking closely |
| HTTP or HTTPS GET of `/` on a web port found open. No redirects followed, no cookies, no credentials, at most 64 KB and 3 seconds | `WebReader.swift`, `LocalHTTP.swift` | Looking closely |
| Opening a connection on port 21, 22 or 23 and reading the greeting. Nothing is written | `PortChecker.swift` (`LiveGreetingReader`) | Looking closely |
| UPnP requests `GetStatusInfo` and `GetGenericPortMappingEntry` to the router, at the address that answered the search | `RouterClient.swift` (`LiveRouterClient`), `LocalHTTP.swift` | Looking closely |
| HTTP GET of `/v1/models` on a model server whose address the user typed in Settings. Only this Mac, an address inside the network this Mac is on, or a `something.local` name is accepted; a server on another machine is used only on the network it was chosen on | `ModelServer.swift`, `LocalHTTP.swift` | Both, only when the user chose another local model |
| HTTP POST to `/v1/chat/completions` on that server, once per device and again only when the device says something new: the app's instructions and the device's brief (what it is, maker, model, the names it goes by, its description, what it offers). No address, hardware address or identifier is in it. No redirect is followed, and up to 90 seconds is waited | `ModelServer.swift` (`ServerWriter`), `LocalHTTP.swift` | Both, only when the user chose another local model |

The ports checked at the looking-closely level: 21, 22, 23, 53, 80, 443, 445, 548, 554, 631, 1883, 5000, 5001, 6668, 7000, 7100, 8008, 8009, 8080, 8443, 8554, 8883, 8888, 9000, 9999, 10001, 49152, 49153, 62078.

## Rules that hold for every row

- Nothing is sent to an address outside the Mac's own subnet. An address a device announces is dropped before use if it is outside (`NetworkScanner`, test `anythingPointingOutsideTheNetworkIsDropped`).
- Descriptions and router questions go only to the address that answered the search, so a device cannot point the app at another host (`UPnPClient.descriptionURL`, `LiveRouterClient`). An answer to the search from an address outside the Mac's subnet is dropped before anything is fetched (`UPnPClient.replies(from:within:)`, test `aDescriptionIsNotFetchedFromOutsideTheNetwork`).
- No credential is ever sent, no login is tried, and no request changes a device. The router is asked only the two read-only questions above.
- Each device gets one connection at a time (test `lookingCloselyUsesEverySourceOneConnectionAtATimePerDevice`).
- The looking-closely rows always run, on every network. There is no switch that turns them off. Each close look is still tied to the exact network it started on. A different router identifier, a different subnet, a named network that stops naming itself, or a sleep long enough to have been carried elsewhere ends it (`CloseLookSafetyTests`, `VouchedNetworkTests`). A close look asked for while the window still showed another network is ignored, and a network is remembered as the user's only after a close look has run on it.
- A round of requests stops part-way when the Mac changes network, changes address, or sleeps: at most the handful of requests already under way finish, and nothing from that round is kept or saved (`MovingNetworkTests`).
- Only the router can say which network this is: a gateway description served from the router's own address. In a round where a network that names itself does not, nothing beyond the two discovery rows is sent (`NetworkIdentityTests`, test `aPassInWhichTheNetworkDoesNotNameItselfSendsNothingMore`).
- Nothing goes to the internet: no update check, no analytics, no lookups. The maker registry ships inside the app.
- One thing can travel further without the app sending it there: the reverse-name question goes to the router, and a router that has no answer may pass the question to its own upstream name server. That question holds one private address such as 192.168.1.20 and nothing else.

## How it was checked

- `RequestAuditTests` runs with every build.
- 2026-12-25, macOS 27.2.1: `nettop` watched the app through a two-minute close look on a home network of 43 devices. It had connections to 42 local addresses and to nothing outside the local network.

## With admin rights, only when the user asks

- `AdminRead.swift` runs one fixed command, `/usr/sbin/arp -an`, with admin rights after the macOS password prompt (through `/usr/bin/osascript`, the command handed over as one argument), when the user presses "Find their makers". macOS shows the prompt; the app never sees the password. It reads this Mac's own table of neighbours (macOS 27 hides it from apps). Nothing is sent to any device, nothing is installed and nothing is changed.

## Not requests

- `EmptyStates.swift` opens System Settings when the user presses the button.
- `DeviceDetailView.swift` hands a device's web page to the user's browser when they click the link. The app itself loads nothing.
- `InventoryStore.swift` reads and writes one file per network under `~/Library/Application Support/NetworkMap`.
- `AppleWriter.swift` asks Apple's on-device model to describe a device. The model runs on this Mac; Apple's cloud model is never used.
- `TellingCache.swift` keeps the descriptions already written in `words.json` in the same folder, only for networks the app can tell apart.
