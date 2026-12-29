# Choose the rclone engine version

Airclone 1.5.0 includes rclone 1.76.1. On a direct Windows, macOS or Linux download, open **Settings → Engine → rclone engine version** to choose the current version, one of the last three earlier series, or a beta. The earlier choices are 1.75.2 (October 9, 2026), 1.74.4 (July 8, 2026) and 1.73.5 (April 19, 2026). Choose an earlier version only when it helps with a specific cloud or workflow. The choice is remembered by series.

An earlier version downloads only when you choose it. Airclone fetches it from `downloads.rclone.org` over HTTPS, checks its SHA256 against the value included in Airclone, then asks the program to report its exact version. If the download fails or you are offline, the running engine stays in place. If the chosen program is later missing or cannot start, Airclone goes back to the current stable engine and shows a message. A scheduled run, the command line and Assistant access use the same chosen engine.

**Older rclone versions have known security holes fixed in later releases.** Airclone warns you before the switch and keeps a note in Settings while an older version runs. Archive extraction is unavailable below 1.76.1: older versions can abort a valid extract at Airclone's safety limit, and earlier releases also lacked archive escape fixes. Moves, deletes and transfers that depend on newer link handling may be refused with a message. Airclone saves a config backup before changing engines.

A cloud set up with a newer backend may not open in an older rclone. Airclone names configured clouds it knows the chosen version cannot open before the switch: KDrive and Dosya on all three older versions, and Huawei Drive on 1.73.5. Other newer options may be missing from older versions. Switch back to the current version to use them.

Store-managed builds, iPhone and iPad, and Flathub show the engine version they run but have no version selector. Their engine arrives with the app or store update. Android version delivery is being developed separately. A beta remains available only where Airclone already permits it; see [Trying a beta of rclone](getting-started.md#trying-a-beta-of-rclone).
