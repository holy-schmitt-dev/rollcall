<p align="center">
  <img src="docs/images/rollcall-icon.png" width="160" alt="Roll Call app icon: a cream cube with a green screen showing a tick, standing on a purple plate">
</p>

<h1 align="center">Roll Call</h1>

See what's on your network.

<p align="center">
  <a href="https://github.com/holy-schmitt-dev/rollcall/releases/latest/download/RollCall.dmg">
    <img src="https://img.shields.io/badge/Download-Roll%20Call%20for%20Mac-5B3FD9?style=for-the-badge&logo=apple&logoColor=white" alt="Download Roll Call for Mac">
  </a>
</p>

Roll Call is a free, open-source Mac app that shows a live picture of every device on the network your Mac is connected to: what each one is, who made it, what it offers and when it comes and goes. Each device is drawn as a small beige machine on one desk.

It only looks. Roll Call never signs in to anything, never changes a device, and sends nothing to the internet.

> **Status: early development.** Version 0.1.0 is the first release. You can download it above, or build the app from source and run the tests. It has been run on two home networks. Several parts below have not been through a full check; the table under [Feature status](#feature-status) says which.

## Download

**[Download Roll Call for macOS](https://github.com/holy-schmitt-dev/rollcall/releases/latest/download/RollCall.dmg)**: this link always fetches `RollCall.dmg` from the newest release. Roll Call needs macOS 26 or later on a Mac with Apple Silicon.

1. Open `RollCall.dmg` and drag Roll Call to Applications.
2. Open Roll Call. If macOS asks you to confirm opening an app downloaded from the internet, click Open.
3. When macOS asks whether Roll Call may find devices on your local network, click Allow. Without it the app can see nothing.

The DMG also includes these steps in "How to open Roll Call.txt". Release builds are made with `scripts/release.sh`, which signs the app with a Developer ID and has Apple notarize the DMG.

## Screenshots

The devices in these pictures are made up.

![Roll Call in light mode: an isometric desk with twenty small beige machines standing on trays labeled by maker, brand buttons above it, the device list below, and a panel on the right listing what stands out, such as two ports open to the internet and seven devices back after a while](docs/images/desk-light.png)

![Roll Call in dark mode with the finding "ports open to the internet" open: the two devices it names are listed with their port numbers, and the television among them stays lit on the desk while the other machines step back](docs/images/desk-dark.png)

![Roll Call in light mode with the router picked: the desk has moved in on the router, which stands on a purple plate with a name tag, and the panel on the right shows a plain summary, its reply time, a two-week history strip, what it offers and the technical details](docs/images/device-light.png)

## What it does

- **One desk for the whole network.** Devices stand on trays by maker. A newcomer drops in, a machine flashes when its device answers and goes dull when it stops. You can zoom, pan and turn the desk, and picking a device moves in on it.
- **Says what each device is.** Roll Call reads what devices announce about themselves and works out a kind, a maker and a name: routers and mesh points, phones, televisions, speakers, cameras, games consoles, kitchen appliances and more. A guess is worded as a guess, and the detail panel shows how the app knows.
- **A detail panel for every device.** A plain summary, how fast it answers, what it offers (a web page, AirPlay, casting, file sharing), and behind a button everything it said, word for word.
- **What stands out.** Ports the router has opened to the internet, things your own Mac is sharing, devices with a web page anyone on the network can open, new arrivals, devices back after a day or more, slow or silent ones. Open a finding and its devices light up on the desk.
- **History.** For each device: when it was first seen, when it went quiet and when it came back, with a two-week strip of the days it was here. History is recorded while the app is open.
- **Here now, and away.** The desk and the list show the devices that are here. One button brings up the ones that have not been heard from for half an hour or more.
- **Plain words, from a model on your Mac.** Roll Call can ask Apple's on-device model, or another model server on your Mac or your network, to describe a device in a sentence. The model is optional: the app identifies devices and writes its own summary without one.
- **Your names.** Give any device a name, a kind or a brand. A device that says nothing about itself stays "Unknown" until you do.
- **Works with no internet.** The registry of hardware makers ships inside the app. There are no accounts, no update checks and no lookups.

## Before you run it

Roll Call looks closely at whatever network your Mac joins, without asking first. That means a ping to every address on the network and a connection attempt on a short list of ports on each device that answers. On a home network this is harmless. On a network run by someone else, such as an office, a school or a hotel, it can look like scanning to the people who run it and may be against their rules. Run Roll Call on networks that are yours or that you are allowed to look at.

Everything it sends is listed in [docs/requests.md](docs/requests.md).

## Feature status

| Feature | How it works | Status |
|---|---|---|
| Finding devices | Bonjour (multicast DNS), a UPnP search, the Mac's own table of neighbours, ping, and reverse names from the router | Built and unit tested. Run on two home networks |
| Close look | A ping to every address on the subnet, 29 common ports, the front page of any web port, the greeting on ports 21, 22 and 23 | Built and unit tested. Run on two home networks |
| Router report | Two read-only UPnP questions to the router: its status and the ports it has opened to the internet | Built and unit tested. Run against two routers |
| Kind, maker and name | Rules over what a device announces, plus the bundled IEEE registry of hardware address prefixes | Built and unit tested. macOS hides hardware addresses from apps, so a device that announces nothing has no maker until you run "Find their makers" or name it yourself |
| The desk | Drawn in SwiftUI from flat isometric boxes | Built. The layout and motion rules are unit tested; the window was checked in pictures with made-up devices, not by hand |
| History and away | A log per network of first sightings, silences and returns | Built and unit tested. "Went quiet" and "came back" have only been seen with made-up data so far |
| Descriptions by Apple's on-device model | Apple's Foundation Models framework, on this Mac | Built. Run on one Mac with Apple Intelligence turned on |
| Descriptions by another local model | A server on this Mac or this network that answers `/v1/models` and `/v1/chat/completions` | Built and unit tested. Run against one server on the same Mac. A server on a second machine has not been tried |
| Find their makers | One read of `/usr/sbin/arp -an` with admin rights, after the macOS password prompt | Built and unit tested with fakes. Not yet run end to end |
| Reduce Motion | Motion is replaced by plain state changes | Unit tested. Not yet checked by eye |
| Download | A DMG built by `scripts/release.sh`: Developer ID signing, notarization by Apple, stapling | Version 0.1.0 is signed, notarized and stapled, and macOS accepts the DMG and the app inside it. The release app was opened on one Mac. The DMG has not yet been downloaded and opened on a second Mac |

## Requirements

- macOS 26 or later. Roll Call is developed on macOS 27.2 and has not been tried on macOS 26.
- The download is built for Apple Silicon.
- To build: a Swift 6.2 toolchain (the one in current Xcode).
- Optional: Apple Intelligence turned on, for descriptions from Apple's on-device model.

## Build from source

```sh
swift build
swift test
```

The tests use fakes and captured replies. Running them sends nothing to your network.

To wrap the build into an app that macOS treats as one, with its own name and its own Local Network permission:

```sh
./scripts/make-app.sh
open "build/Roll Call.app"
```

The script signs the app with an Apple Development or Developer ID identity if your Mac has one, and ad hoc otherwise.

The package, its targets and the bundle identifier keep the working name NetworkMap. The app's name is Roll Call.

### Make a release build

```sh
scripts/package-app.sh
```

This builds the app in release and writes `dist/Roll Call.app`, ad-hoc signed for your Mac only. `scripts/release.sh` goes on to sign it with a Developer ID, make `dist/RollCall.dmg` and have Apple notarize it. It needs a Developer ID identity and notary credentials in your keychain, and it uploads nothing except the notarization submission. The comments at the top of the script say how to run it.

## Permissions

- **Local Network.** macOS asks the first time Roll Call opens. Without it the app can see nothing.
- **Your Mac password**, only if you press "Find their makers". macOS shows the prompt and Roll Call never sees the password. It runs one fixed command that reads this Mac's table of neighbours. Nothing is installed.

Roll Call does not ask for Location, Camera, Microphone, Screen Recording, Accessibility or Full Disk Access.

## Privacy

Roll Call has no analytics, crash reporting or account, and sends nothing to the internet. What it learns about your network is saved in `~/Library/Application Support/NetworkMap/` on your Mac and stays there. If you choose another local model, a short description of each device goes to the server you chose, which must be on your Mac or your network.

One question can travel further without the app sending it there: when Roll Call asks your router for a device's name, a router that has no answer may pass the question to its own upstream name server. Details are in [PRIVACY.md](PRIVACY.md) and [docs/requests.md](docs/requests.md).

## Support

Roll Call is free and maintained on a best-effort basis.

- Contributing: [CONTRIBUTING.md](CONTRIBUTING.md)
- Security issues: please report privately, see [SECURITY.md](SECURITY.md)
- Third-party notes and credits: [THIRD_PARTY.md](THIRD_PARTY.md)
- Everything the app sends: [docs/requests.md](docs/requests.md)

## License

MIT. See [LICENSE](LICENSE). Copyright (c) 2026 Holy Schmitt Studios LLC.

Provided as is, with no warranty. Roll Call is not affiliated with or endorsed by Apple or by the maker of any device it shows. Product and company names belong to their owners and are used only to say what a device is.

## Contact

help@holyschmittstudios.dev

Made by Holy Schmitt Studios LLC.
