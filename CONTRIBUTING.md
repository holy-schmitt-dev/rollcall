# Contributing

Thanks for your interest in Roll Call. Issues and small, focused pull requests are welcome.

## Before you open a pull request

- Run `swift build` and `swift test` and make sure both pass. There is no CI, so tests run on your Mac.
- Tests must never send anything to a real network. Network code sits behind protocols, and tests use fakes or a small server on this Mac.
- Do not delete, skip or weaken a test to make it pass.

## Rules for the code

- **Nothing leaves the local network.** No analytics, crash reporters, update checkers, lookups or third-party SDKs. Everything that sends anything lives in `Sources/NetworkMapCore/Discovery/`, and a test fails if code anywhere else opens a socket, makes a web request or runs a program.
- **Every request is written down.** If a change sends something new, add it to [docs/requests.md](docs/requests.md) in the same pull request. A test checks that every file in `Discovery/` and every port is listed there.
- **Roll Call only looks.** No sign-ins, no passwords, no request that changes a device, no following an address a device hands over to somewhere outside the Mac's own subnet.
- **No new dependencies** unless there is a strong reason. Any new dependency needs a note on its license and its privacy impact in the pull request, and an entry in [THIRD_PARTY.md](THIRD_PARTY.md).
- **Accessibility:** every control has a label and works from the keyboard. Honor Reduce Motion. Text must meet WCAG AA contrast in light and dark.
- **Plain copy:** describe only what the code does. A guess about a device is worded as a guess.
- If a change reads, stores or sends new data, update [PRIVACY.md](PRIVACY.md) in the same pull request.

## Fixtures and private details

The tests read captures of a real home network in `Fixtures/`, with private details replaced. If you add your own:

- Never commit a raw capture. `scripts/capture-fixtures.py` writes one, and `scripts/scrub-fixtures.py` copies it into `Fixtures/` with people's names, hardware addresses, serial numbers and long ids replaced.
- Read what is left before you commit it. The scrub script does not catch everything: check router names, short id suffixes in device names (such as the last characters of a hardware address) and the name of your internet provider.
- People's names, full hardware addresses and serial numbers never go into code, tests, docs, screenshots or commit messages. Screenshots use the made-up devices from the `--demo` launch option.

## Commits

Use a GitHub noreply address or another address you are happy to publish. This repository is public, so leave out secrets, tokens and personal details.

## Security

Please do not report security issues in public. See [SECURITY.md](SECURITY.md).

## License

By contributing, you agree that your contribution is licensed under the [MIT License](LICENSE).

Questions: help@holyschmittstudios.dev
