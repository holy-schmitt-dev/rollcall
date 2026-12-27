# Roll Call privacy

Last updated: December 26, 2026

Roll Call runs only on your Mac. It does not collect, send or sell any data. It has no analytics, no crash reporting service, no ads, no third-party code and no account, and it sends nothing to the internet.

This describes the code in this repository today and the releases built from it. This policy will be updated before any change to what Roll Call reads, stores or sends.

## What Roll Call looks at

Roll Call looks at the network your Mac is connected to and at nothing else. It listens for what devices announce, pings each address on the network, tries a short list of ports on each device that answers, reads the front page of any web port it finds, and asks the router two read-only questions. It never sends a password, never signs in and never changes a device.

Every request, the code that sends it and the limits on it are listed in [docs/requests.md](docs/requests.md). Nothing is sent to an address outside your Mac's own network.

One question can travel further without the app sending it there. When Roll Call asks your router for a device's name, a router that has no answer may pass the question to its own upstream name server, usually your internet provider's. That question holds one private address, such as 192.168.1.20, and nothing else.

## Other people's devices

Devices announce names, and names often contain people's names, such as a phone named after its owner. Roll Call shows the names it hears from every device on the network, including devices that belong to other people. Those names are saved on your Mac with the rest and are not sent anywhere.

## Files Roll Call keeps

Roll Call keeps plain JSON files in `~/Library/Application Support/NetworkMap/` on your Mac:

- `networks/`, one file per network: the devices seen there, what each one announced (names, model, software version, services, open ports, the title of its web page), its address, its hardware address when the app knows it, when it was first and last heard from, and any name, kind or brand you gave it.
- `history/`, one file per network: when each device was first seen, when it went quiet and came back, and which days it was here. It is kept only for networks the app can recognise again. Comings and goings are kept for 180 days, the days a device was here for 60 days, and a device not heard from for 400 days is forgotten.
- `words.json`: the sentences a model wrote about devices, so they are not written again.

The files in `networks/` and `history/` can be read only by your user account. You can read or delete any of these files yourself. Deleting the folder makes Roll Call forget everything it has seen.

Roll Call also keeps a few settings in its macOS preferences: light or dark, the layout of the window, which model writes descriptions, the address of a model server if you typed one, which networks you marked as yours, and for each network which devices still count as new arrivals.

## Models

A model is optional. Without one, Roll Call still identifies devices and writes its own summary.

- **Apple's on-device model.** Runs on your Mac through Apple's Foundation Models framework. Roll Call never uses Apple's cloud model.
- **Another local model.** Only if you choose it in Settings and type its address. The address must be this Mac, an address inside the network your Mac is on, or a `.local` name, and a server on another machine is used only on the network where you chose it. Roll Call sends it a short brief for each device: what it is, its maker and model, the names it goes by, its description and what it offers. No address, hardware address or identifier is in the brief. What that server does with the brief is up to the server.

Names that devices announce are part of the brief, so a name that contains a person's name reaches the model you chose.

## The admin read

Only if you press "Find their makers", Roll Call asks macOS to run one fixed command, `/usr/sbin/arp -an`, with admin rights. macOS shows the password prompt, and Roll Call never sees the password. The command reads your Mac's own table of neighbours, which holds the hardware addresses macOS hides from apps. Nothing is installed, nothing is sent to any device and nothing is changed.

## Links

If you click a device's web page in the detail panel, Roll Call hands that address to your browser. The app itself loads nothing.

## Contact

Questions: help@holyschmittstudios.dev
