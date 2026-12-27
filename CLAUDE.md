# Roll Call: rules for every job

Roll Call is a free, open-source (MIT), local-only Mac app that shows a live picture of the devices on the network the Mac is connected to: what each one is, who made it, what it offers and when it comes and goes. It only looks. What it sends is listed in docs/requests.md.

## This repo is public
- Everything committed is published to a public GitHub repo. No secrets, tokens, internal studio names, internal URLs, personal names or personal email addresses in code, docs, tests, comments or commit messages.
- The only public contact is help@holyschmittstudios.dev. Copyright holder: Holy Schmitt Studios LLC.
- Never edit git config. Never add .gitlab-ci.yml or .github/workflows (no CI; tests run locally).

## Real networks stay out of the repo
- People's names, full hardware addresses, serial numbers and device ids never go into code, tests, docs, screenshots or commit messages. Device names on a real network often contain people's names.
- Raw captures, pictures of a real network, the app's saved files (~/Library/Application Support/NetworkMap) and working notes about a real network are never committed. The folders for them are in .gitignore; keep them there.
- Fixtures come from scripts/capture-fixtures.py followed by scripts/scrub-fixtures.py, then a read by hand: the scrub script misses router names, short id suffixes in device names and the internet provider's name.
- Screenshots and tests use made-up devices (the `--demo` launch options, made-up names in tests).

## Local only, read only
- Nothing is sent outside the Mac's own subnet. No analytics, crash reporters, update checkers, lookups or third-party SDKs. The maker registry ships inside the app.
- Everything that sends anything lives in Sources/NetworkMapCore/Discovery. A test fails if code elsewhere opens a socket, makes a web request or runs a program. Anything new that is sent gets a row in docs/requests.md in the same change.
- No sign-ins, no passwords, no request that changes a device. Do not get around macOS hiding hardware addresses with private interfaces; the one admin read the user asks for is the only route.
- A model is optional. Apple's on-device model, or a server on this Mac or this network that the user chose. Never Apple's cloud model, never a server on the internet.

## Commands
- `swift build`, `swift test`, and `./scripts/make-app.sh` to wrap the debug build into `build/Roll Call.app`.
- `scripts/package-app.sh` builds the release app into `dist/`. `scripts/release.sh` signs it, makes `dist/RollCall.dmg` and notarizes it; run it only when the maintainer asks for a release. Never create a tag or a GitHub release, and never notarize, without being asked.
- The README's download button points at `releases/latest/download/RollCall.dmg`, so every release's DMG is uploaded under exactly that name.
- Tests must never send anything to a real network or write outside a temporary folder. Never write the app's saved settings from a test or a development run; override them with launch arguments.

## Layout (SwiftPM only)
- NetworkMapCore: everything that can be tested. Model, Parsing (replies from devices), Discovery (everything that sends), Scan, Identify (kind, maker, name), Registry, Store, History, Present (the words and rows the window shows), Desk (layout, machines, motion), Words (the optional model).
- NetworkMapApp: the SwiftUI window. It has no tests; check it with the `--demo` and `--capture` launch options in DebugCapture.swift.
- The package, targets and bundle identifier keep the working name NetworkMap. The app's name is Roll Call. Do not rename the bundle identifier: it would reset people's saved devices and Local Network permission.

## Quality
- Test first: write the failing test, watch it fail, then the code, then the whole suite. Never delete, skip or weaken a test to get green.
- Swift 6 language mode. Inject clocks and calendars so tests are deterministic.
- A guess about a device is worded as a guess ("Probably a phone"). The detail panel shows how the app knows.
- Accessibility: every control has a label, is reachable from the keyboard and honors Reduce Motion. Text passes WCAG AA in light and dark.
- Copy is plain and describes only what the code does. Brand names are plain type; no company's logo is drawn.
- New machines and icons follow the Beigeware look: flat isometric boxes, cream case, thin ink outline, one gold accent.
