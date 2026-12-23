# Google Drive / Photos: Google limits rclone's shared client_id from 2027-04-01

**Watch this thread:** [rclone forum — "Google Drive and Google Photos users - ACTION REQUIRED"](https://forum.rclone.org/t/google-drive-and-google-photos-users-action-required/54005)
(announcement by ncw, 2026-07-06; last checked 2026-12-22, newest post 2026-12-13).

**2026-12-10 recheck (post #28, ncw, 2026-11-26): Google's final plan.** The built-in client_id is **not** retired
and rclone stays on Google's "Standard" billing (no charges), but the id is far over quota and will be **heavily rate
limited from 2027-04-01**. Upstream's advice is unchanged: make your own client_id. Airclone users on the shared id
will see Google Drive / Photos slow down or fail from that date; told Jake 2026-12-10.

## What upstream said

- Google told rclone it will **start charging for API requests made with rclone's built-in default client_id**
  for Google Drive and Google Photos, "later in 2026, following 90 days of notice". rclone is hundreds of times
  over the free quota, so the cost would be very high. ncw estimates millions of dollars a year.
- rclone's plan:
  1. Warn in the next point release when a remote uses the shared id (`NOTICE: This remote uses rclone's shared
     Google Drive client_id, which is being retired…`).
  2. Post an update when the 90-day clock starts.
  3. Disable the default id before the 90 days end.
  4. Remove the default id in the next release.
- What users must do:
  1. Set their own `client_id` / `client_secret` ([guide](https://rclone.org/drive/#making-your-own-client-id)).
  2. Run `rclone config reconnect <remote>:` and answer **Y** to "refresh?". Without the reconnect, the old
     token keeps using the shared id.
  3. Service-account remotes are unaffected.

## Status timeline

| Date | Status |
| :--- | :--- |
| 2026-07-06 | Announced. No start date for the 90 days yet. |
| 2026-07-19 | Accounts in Google's **Advanced Protection Program** can't use a personal client_id. ncw passed this on to Google. |
| 2026-09-01 | Google Cloud consent screen now wants a **homepage URL and privacy policy** before "Publish app" works. Users got around it with any URL (2026-10-03: even `example.com`). The app then shows as "published, unverified", and sign-in shows a "not verified → continue" warning but works. |
| 2026-09-19 | ncw: "Google have gone silent… I think they are revising their plan". |
| 2026-10-16 | **No 90-day notice posted yet.** The shared id still works. |
| 2026-11-06 | **Still no 90-day notice** (newest post 2026-11-01). rclone 1.76.0 still ships the shared id and asks the same `config_shared_client_id` question, replayed through `rclone rcd`. |

## What it means for Airclone

Done for v1.2.0 (2026-12-22):

- The facts, the date and the links are in one place: [`google_sign_in.dart`](../app/lib/src/state/google_sign_in.dart).
  Everything the user reads says "limited from April 1, 2027", not "will stop working during 2026", which rclone's
  own question still says in 1.76.1 (`SharedClientIDConfigConfirm`; its log warning is up to date).
- Adding Google Drive or Photos: [`own_client_id_step.dart`](../app/lib/src/ui/add_remote/own_client_id_step.dart) gives the
  reason and the link, and the steps with **Publish app**, without which a sign-in lasts 7 days.
- Remotes already on the shared id: a line below their files, until it is closed, and "Sign in again" on a failure
  for too many requests. rclone asks `config_shared_client_id` again on a reconnect, so that is all it takes.
- Guide: [google-drive.md](../docs/guide/google-drive.md). Tests: `google_sign_in_test.dart`, `shared_client_id_test.dart`.

Still to watch:

- **2027-04-01**: the texts change by themselves (`googleLimitsNowProvider`). Look at the thread whether "limited" is
  what really happens.
- If rclone does remove the id one day, bumping our engine breaks every remote still on it. Read the drive changelog
  before each bump.
- Linux Style needs the line below its files too (`googleSignInBar`).
- Not an option: Airclone shipping its own shared Google client_id. It hits the same quota and pricing problem, and it
  needs Google verification. Per ncw, the last verification took 3 months and $600.
