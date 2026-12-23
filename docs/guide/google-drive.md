# Google Drive and Google Photos: your own sign-in

**In short:** Google limits the sign-in that every app with rclone shares. From **April 1, 2027**,
Google Drive and Google Photos will be slow, and will often fail, for everybody who uses that shared
sign-in. With a sign-in of your own you do not notice any of it. Making one takes about ten minutes,
once.

## Why this happens

Airclone uses [rclone](https://rclone.org/) to talk to your clouds. To talk to Google, an app needs a
**client ID**, a kind of name badge. rclone has always come with one that everybody shares, and Google
counts all requests made with it together. That is far more than Google allows one app, so it will slow
them down.

This is Google's decision. It is the same in every app that uses rclone, and Airclone cannot change it.
rclone tells the whole story here:
[Google Drive and Google Photos users: action required](https://forum.rclone.org/t/google-drive-and-google-photos-users-action-required/54005/28).

You are not affected if you already use your own client ID, or a service account.

> rclone's own screens and web pages may still say that the shared one "will stop working during 2026".
> That was the first plan. Since November 26, 2026, the plan is: it stays, but heavily limited from
> April 1, 2027.

## Make your own

Do this on a computer. You need the Google account whose files you want to see.

1. Open the [Google Cloud console](https://console.cloud.google.com/) and create a project. Any name
   will do.
2. Enable the **Google Drive API** for it. For Google Photos, enable the **Photos Library API** instead.
3. Set up the **consent screen**: choose **External**, and add your own Google account as a test user.
4. Create an **OAuth client** of type **Desktop app**. Google shows a client ID and a client secret:
   Airclone asks for both.
5. Under **Audience**, press **Publish app**. If you do not, Google signs you out again every 7 days. If
   the button is gray, first fill in a home page and a privacy policy under **Branding**.

Google changes these pages now and then. rclone keeps the full instructions up to date:
[Google Drive](https://rclone.org/drive/#making-your-own-client-id) and
[Google Photos](https://rclone.org/googlephotos/#making-your-own-client-id).

## Use it in Airclone

**For a new cloud:** add Google Drive as usual. When Airclone asks how to sign in, choose
**Set up my own sign-in** and paste the client ID and the client secret.

**For a cloud you already have:** choose **Sign in again** from its **⋯** menu, or **Set up my own** in
the line below its files. Then the same as above. The name, folders and all settings stay as they are.

When you sign in, Google says that it **has not verified this app**. The app is the one you just made.
Choose **Advanced**, and go on.

## If it does not work

- **You are signed out every week.** The app is still in testing: press **Publish app** (step 5).
- **"Access blocked" or `policy_enforced`.** People whose Google account has **Advanced Protection**
  report that Google refuses a client ID of their own when it asks for all files. rclone has passed this
  on to Google.
- **A work or school account.** Your administrator may have to allow the app.
- **Files are missing after the change.** This happens only if the remote's **scope** is `drive.file`: it
  shows just the files made with the same client ID. Do not run a sync before you see all of them.

## Related pages

- [Getting started](getting-started.md): adding a cloud, and signing in again
- [Troubleshooting](troubleshooting.md)
