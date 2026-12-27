# Security

## Reporting a vulnerability

Please report security issues privately by email to **help@holyschmittstudios.dev**, with "Roll Call security" in the subject. Do not open a public issue or pull request for a vulnerability.

It helps to include:

- what an attacker can do, and from where (a device on the same network, a web page, another app, another user account);
- steps or a small proof of concept to reproduce it;
- your macOS version and the commit you tested.

Roll Call is a free project maintained on a best-effort basis. We will reply as soon as we can, work on a fix, and credit you in the fix's notes if you would like that.

## Supported versions

Reports are taken against the latest code on the `main` branch. There is no release yet.

## In scope

Roll Call reads whatever the devices on a network choose to say, so every device is a source of untrusted input. These are the places where that input reaches the app:

- **Reading replies** (`Sources/NetworkMapCore/Parsing`). Multicast DNS messages, UPnP descriptions, web front pages, service greetings and the neighbour table. A reply that crashes the app, hangs it, or makes it use far more memory or time than the limits in [docs/requests.md](docs/requests.md) allow.
- **Where requests go** (`Sources/NetworkMapCore/Discovery`). The app should send only to addresses inside the Mac's own subnet, and should ask a device for its description only at the address that answered. A way for a device to point the app at another host, at the internet, or at a different network than the one a close look started on.
- **Signing in or changing a device.** The app should never send a credential or a request that changes anything. A reply that gets it to do either.
- **The admin read** (`Sources/NetworkMapCore/Discovery/AdminRead.swift`). "Find their makers" runs one fixed command, `/usr/sbin/arp -an`, with admin rights after the macOS password prompt. A way to get anything else run with those rights, or to put text from the network or the user into that command.
- **Device text reaching a model** (`Sources/NetworkMapCore/Words`). Names and descriptions a device announces go into the brief a model reads, and the app checks what the model writes before showing it. Device text that gets past that check, or that makes the app show something a device did not say as if it were known.
- **Another local model** (`Sources/NetworkMapCore/Discovery/ModelServer.swift`). The server address you type should be accepted only for this Mac, an address inside the current network, or a `.local` name, and used only on the network it was chosen on. A way to get device details sent anywhere else.
- **Links.** Clicking a device's web page hands its address to your browser. A way for a device to make that link open something other than its own address.
- **Saved files** (`Sources/NetworkMapCore/Store`, `Sources/NetworkMapCore/History`). A reply that makes the app write outside its own folder in `~/Library/Application Support/NetworkMap`, or lose what is saved there.
- Any network traffic to the internet at all. Roll Call is meant to send none.

## By design, not a vulnerability

- **Roll Call pings every address on the local network and tries a short list of ports on each device that answers.** That is what it is for. The list is in [docs/requests.md](docs/requests.md).
- It shows whatever names devices announce, including names that contain people's names. They stay on your Mac.
- Roll Call is not sandboxed, because it reads the Mac's neighbour table and default route with system tools.
- One question can travel beyond the local network without the app sending it there: a reverse-name lookup goes to the router, and a router with no answer may pass it to its own upstream name server. See [docs/requests.md](docs/requests.md).
- Builds you make yourself are signed with whatever identity your Mac has, or ad hoc. They are as trustworthy as the toolchain and the code you built from.

## Out of scope

- Problems that need an attacker who already has administrator access or can run arbitrary code as you, unless Roll Call lets them do something they otherwise could not.
- Weaknesses in the devices Roll Call finds, such as an open port or an old web server. Please report those to the device's maker.
- Bugs in macOS itself. Please report those to Apple.
