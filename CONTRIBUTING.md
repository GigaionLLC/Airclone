# Contributing to Airclone

Thank you for helping. Airclone is young and still in beta, so the most useful contribution
right now is a good bug report. Code is welcome too. This page covers both.

## Reporting a bug or asking for a feature

[Open an issue](https://github.com/GigaionLLC/Airclone/issues). Say which version and platform you
are on, and how you installed Airclone (an app store, the Releases page, or your own build). If you
can, attach a problem report: **Settings → Diagnostics → Problem report → Copy report**. Secrets are
stripped as it is recorded, but skim it before you post it.

Never paste your `rclone.conf`, a token, or a password into an issue.

**Questions, ideas and how-tos** go in
[Discussions](https://github.com/GigaionLLC/Airclone/discussions). Issues are for things that are
broken.

**Security problems** go to **Report a vulnerability** under the
[Security tab](https://github.com/GigaionLLC/Airclone/security), not to a public issue.

## Before you write code

For anything bigger than a small fix, open an issue first and describe what you want to change.
It is much better to agree on an approach before you spend an evening on it than to find out
afterwards that it does not fit. [Vision & North Star](wiki/core/01-vision-north-star.md) says what
Airclone is trying to be.

Then read [AGENT.md](AGENT.md). It is the entry point to the project's documentation, written for
people and AI agents alike. These rules come up most:

- **Everything that talks to rclone goes through `RcloneClient`.** See
  [Core Architecture](wiki/core/08-core-architecture.md).
- **UI uses the design tokens, never hard-coded colors or spacing.** See
  [Design System](wiki/core/06-design-system.md).
- **No telemetry and no new network requests.** Airclone contacts nothing it does not have to, and
  [PRIVACY.md](PRIVACY.md) is a promise about that. Discuss any new outbound connection in an issue
  first.

## Your contribution and its rights

There is nothing to sign. **By contributing to this repository, you agree to these terms:**

- **Your contribution becomes the property of Gigaion, LLC.** You hereby transfer the copyright in it to Gigaion, LLC, which
  publishes Airclone, at the moment you contribute it. Opening the pull request, or sending the contribution in another
  way, is your signature for this.
- **Gigaion, LLC may use it in any way**, in Airclone and in anything else it makes: copy, change, publish, sell and license it,
  under any license, open or closed. Where the transfer is not possible or not valid, you give Gigaion, LLC this permission
  instead: worldwide, free of charge, permanent, not to be taken back, and with the right to pass it on. In both cases it
  includes any patent of yours that your contribution needs, and you will not use moral rights against such use.
- **You can go on using your own work.** Gigaion, LLC gives you a permanent, free permission to use what you contributed for
  anything you like, also in other projects.
- **You confirm that you may do this:** the work is yours, and if your employer or somebody else has rights
  to it, they have agreed. If you are not an adult where you live, a parent or guardian has agreed. Say so clearly when a
  part comes [from somewhere else](#code-from-somewhere-else); that part stays under its own license.

A contribution is anything you send to be included in the project, such as a pull request, a patch, or code, text or
pictures in an issue. It comes as it is, without a warranty, and Gigaion, LLC does not have to use it.

**Why we need this.** Airclone is also sold in app stores, whose terms do not fit the AGPLv3. Gigaion, LLC can only publish it
there if it may license all of the code on other terms too, and only an owner can act against somebody who copies Airclone and
ignores its license. Every version already released under the AGPLv3 stays under the
AGPLv3 for everyone who has a copy.

## Using AI tools

AI-assisted contributions are welcome. Airclone itself is written by AI (see the README's
[Built by AI](README.md#-built-by-ai) section). Three rules apply:

- **You are responsible for everything you submit**, whether you typed it or a tool did. Read it,
  understand it, and test it.
- **Say so in the pull request.** If an AI tool wrote a substantial part of the change, name the
  tool in the description.
- **Don't submit output you have not read.**

## Code from somewhere else

Do not copy code from another project, an answer site, or anywhere else without saying so in the
pull request, with its source and its license. Code under a permissive license such as MIT, BSD or
Apache-2.0 is usually fine. Code under a copyleft license (the GPL family, MPL and the like) is
not: Gigaion, LLC could use it only on that license's terms, and that would keep
Airclone out of the app stores.

## Making the change

The app is Flutter, in [`app/`](app/). CI pins **Flutter 3.47.0**, so format with that version. An
older formatter produces changes that CI rejects. Before you push:

```bash
cd app
flutter pub get
dart format .
flutter analyze   # CI fails on any finding, info-level lints included
flutter test
```

To run analyze and test without installing Flutter, use `docker compose run --rm flutter flutter
analyze` (or `... flutter test`) from the repo root. Do not format from that container, because its
Flutter lags the pinned version.

- **Tests.** Pure logic, meaning plain data in and plain data out, gets unit tests in
  [`app/test/`](app/test/). See [Validation Standards](wiki/core/11-validation-standards.md).
- **Docs.** If you change behavior that a doc describes, update the doc in the same pull request.
  `python tool/check-docs.py` finds broken links, and CI runs it too.
- **Commits.** Use `type(scope): summary`, for example `fix(browser): …` or `docs(readme): …`, with
  a body that says *why*. `git log` has plenty of examples.
- **No secrets or personal data.** This repository is public. Never commit tokens, config files,
  real remote names, email addresses or street addresses. Use invented ones, also in tests and
  comments. `python tool/check_names.py` finds the usual slips, and CI runs it too.
- **One change per pull request.** A focused pull request gets reviewed sooner.

## What happens next

CI runs, and a maintainer reviews the pull request. This is a small project, so
a review can take a few days. We may ask for changes, or decline a change that does not fit where
Airclone is going. That is a judgment about the project, not about your work.

## Contact

For questions about the rights to a contribution:
[billing@gigaion.com](mailto:billing@gigaion.com). Everything else goes through
[issues](https://github.com/GigaionLLC/Airclone/issues).

## License

Airclone is licensed under the [GNU Affero General Public License v3.0](LICENSE). Your
contributions are published as part of it, on the [terms above](#your-contribution-and-its-rights).
