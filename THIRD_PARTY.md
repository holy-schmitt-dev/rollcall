# Third-party notices

## Code dependencies

Roll Call has no third-party code dependencies. `Package.swift` declares no packages. Roll Call uses only the Swift standard library and Apple's frameworks that ship with macOS. No third-party code is included in this repository.

## Data

| Data | File | Where it comes from |
|---|---|---|
| Hardware address prefixes and who each is assigned to | `Sources/NetworkMapCore/Resources/makers.tsv` | Built from the IEEE Registration Authority's public MA-L registry (`https://standards-oui.ieee.org/oui/oui.csv`) by `scripts/build-makers.py`. The first line of the file says when it was built and how many prefixes it holds. Organization names are reproduced as the registry publishes them |
| Short brand names for long registry names | `Sources/NetworkMapCore/Resources/maker-names.tsv` | Written by hand for this project |
| Test fixtures | `Fixtures/` | Captured from a home network with `scripts/capture-fixtures.py`, then copied in with people's names, hardware addresses, serial numbers and ids replaced. Product names and model numbers are as the devices announced them |

The app never downloads the registry. To refresh it, download the file yourself and run `scripts/build-makers.py <oui.csv> Sources/NetworkMapCore/Resources/makers.tsv`.

## Fonts

Roll Call uses the fonts that ship with macOS. It bundles none.

## Drawings and icon

The machines on the desk and the app icon were drawn for this project. Roll Call shows brand names in plain type and does not include any company's logo.

## Trademarks

Apple, macOS, Apple Intelligence, AirPlay, HomeKit and Bonjour are trademarks of Apple Inc. The names of other products and companies that Roll Call shows, or that appear in its code, tests and fixtures, belong to their owners. Roll Call uses them only to say what a device is. Roll Call is not affiliated with or endorsed by any of them. The company names on the made-up devices in the screenshots are invented or fictional and stand for no real product.
