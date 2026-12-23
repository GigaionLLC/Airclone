# 🧪 A beta of rclone

rclone puts a beta on <https://beta.rclone.org/> for every change, often weeks before the release that has it. There
are two ways to use one, and **stable stays the default in both**.

| Way | For whom | How |
| :--- | :--- | :--- |
| **Settings → Engine → Beta** | One person who wants to try a fix, in any normal version of Airclone | Nothing to build. See [the guide](../docs/guide/getting-started.md#trying-a-beta-of-rclone) |
| **A test release that carries a beta** | Many testers, or a fix that Airclone itself has to be changed for | The steps below |

**When to use it:** a fix that our users wait for is in a beta and not yet in a stable release. Not to have the newest
features early, and not for a security fix: that waits for the stable release and the
[bump playbook](rclone-bump-playbook.md).

## ⛔ NEVER

- **Never a beta in a final release (`vX.Y.Z`), and never in a store.** Checked four times: `release.yml` refuses the
  tag before anything is built, `ci.yml` refuses a pull request to `main` with a pin, `ship.yml` refuses to ship such
  a tag, and `submit-msstore.yml` looks at the tag and into the package. No `.msix` is built at all with a pin.
- **Never on `main`.** The test release is tagged on a branch of its own.
- **Never a pin whose files nobody has looked at.** rclone publishes no checksums for betas, so the ones in the pin are
  the only ones there are.

## What can carry one

| Build | Engine in a test release with a pin |
| :--- | :--- |
| Windows installer and zip, Linux AppImage, tar.gz and Flatpak, Docker image | **The beta**, as the program beside the app |
| macOS download | Stable. It has no program inside, only librclone. A tester on a Mac chooses Beta in Settings |
| In-process engine (librclone) everywhere, Android, iPhone and iPad | Stable: built from source at `RCLONE_VERSION` |
| Microsoft Store package | Not built |

On Windows and Linux an engine that the user updated in Settings is used instead when it is newer than the beta. A
stable 1.77.0 is newer than every 1.77.0-beta.

## Steps

| # | Do | Command / where | Success |
| :-- | :--- | :--- | :--- |
| 1 | Find the beta with the fix | The commit on GitHub, then the number and hash in <https://beta.rclone.org/> | The whole version, such as `1.77.0-beta.10947.8c7410122` |
| 2 | Branch from what the test release is of | `git switch -c test/rclone-beta origin/main` | |
| 3 | Make the pin | `python tool/beta_pin.py make 1.77.0-beta.10947.8c7410122 > pin.json` | It prints the version, the date and three checksums |
| 4 | Look at the files | Download one of them again on another connection and compare its SHA-256. Run it with an empty config and try the fix. Steps 5 to 8 of the [bump playbook](rclone-bump-playbook.md) if the beta is far ahead of our stable pin | The fix works, nothing that Airclone uses has changed |
| 5 | Put it in | Move `pin.json` to `dev/rclone-beta-pin.json`, then `python tool/beta_pin.py check --tag vX.Y.Z-rc1` | `beta pin: v1.77.0-beta…` |
| 6 | Notes | `dev/releases/vX.Y.Z-rc1.md`: which beta, its date, which fix, that it is for testing | |
| 7 | Review | The pin is a SECURITY carve-out ([`tool/carveout_paths.py`](../tool/carveout_paths.py)): a written review before the tag | |
| 8 | Tag that branch, when Jake has asked for the test release | `vX.Y.Z-rc1` or `vX.Y.Z-beta1`; no other form is accepted | `release.yml` is green, and its two "Put the pinned beta" steps say `bundled the beta rclone …` |
| 9 | Check the files | Install one. Settings → Engine | `rclone 1.77.0 beta 10947, built December 21, 2026` and "This is a test version of Airclone" |

To build without a tag, run `release.yml` by hand on the branch: the same files, as artifacts only.

## Going back

- **A tester** installs the last normal release over it: its stable engine replaces the beta. Somebody who chose a beta
  in Settings uses "Back to stable".
- **The project** has nothing to undo: `main` never had the pin. Delete the branch when the stable release with the fix
  is out, and take that one through the [bump playbook](rclone-bump-playbook.md). `beta_pin.py` refuses a pin that is
  older than `RCLONE_VERSION`.
- **Betas disappear** from the server after a while. A tag cannot be built again then; its files stay on its release.

## How it works

- The pin is [`rclone-beta-pin.json`](rclone-beta-pin.json), a file of its own so that nothing that looks for
  `RCLONE_VERSION` (the weekly bump, CI, the build scripts) can take it for the stable pin. Empty means that
  [`tool/beta_pin.py`](../tool/beta_pin.py) does nothing.
- `beta_pin.py bundle` runs after the stable rclone is in place and before signing. It checks the SHA-256, replaces the
  program, asks it for its version, and puts `rclone-beta.json` beside it, from which the app has the date.
- In the app: [`beta_engine.dart`](../app/lib/src/rclone/beta_engine.dart) (download, checks, the choice),
  [`rclone_version.dart`](../app/lib/src/rclone/rclone_version.dart) (order and names),
  [`engine_controller.dart`](../app/lib/src/state/engine_controller.dart) (changing over, and giving a beta up).

## Related

[rclone bump playbook](rclone-bump-playbook.md) · [Store release playbook](store-release-playbook.md) · [Dev hub](README.md)
