# 📦 Parcel Plan: Keep file details (metadata) in the transfer dialog

## 📊 State Dashboard
| Metric | Value |
| :--- | :--- |
| **Status** | `IMPLEMENTED` |
| **Version** | 1.4.2 |
| **Active Persona** | Architect |
| **Last Updated** | 2026-12-28 07:45 |

## 1️⃣ Phase 1: Expansion & Scoping
* **Intent:** Offer the owner's "Keep file details (metadata)" choice in the sync/copy window, with a
  remembered default for new tasks, and leave every copy that starts without that
  window unchanged.
* **In Scope:** `TransferOptions` JSON field, RC `_config.Metadata`, command preview,
  dialog checkbox + remember box, remembered provider, tests, guide/wiki/changelog.
* **Out of Scope:** Turning metadata on by default, changing paste/drag/backup/photo
  paths, widening Web UI allowlists or permissions, console translator changes.

## 2️⃣ Phase 2: Requirements & Context
* **Relevant Docs Found:** `docs/guide/transferring.md`, `wiki/core/07-state-context.md`,
  `~/git/Airclone/reference/research/metadata/REPORT.md` (read only).
* **Relevant Code Found:** `state/transfer_options.dart`,
  `ui/transfer_options_dialog.dart`, `state/mount_defaults.dart`,
  `state/media_prefs.dart`, `ui/tasks_panel.dart`, `state/transfer_service.dart`.

## 3️⃣ Phase 3: User Clarification
* **Open Questions:**
  - `[x]` Remembered default scope -> **Answer:** shared with new windows only; saved
    tasks keep their own JSON value; old JSON reads false.

## 4️⃣ Phase 4: Detailed Execution Plan
* **Architecture & Files to Touch:**
  - `app/lib/src/state/transfer_options.dart` -> field, JSON, preview, RC config for
    one-way and bisync.
  - `app/lib/src/state/transfer_defaults.dart` -> SharedPreferences bool default.
  - `app/lib/src/ui/transfer_options_dialog.dart` -> Keep file details (metadata) + remember box
    in all four modes; edit mode shows task value.
  - `app/lib/src/ui/tasks_panel.dart` -> editTask marks editingExisting.
* **Test Verification Plan:**
  - Unit/widget tests for JSON, old JSON, RC call on/off each mode, preview,
    remembered default, cancel, edit, phone fit.
  - Real-engine local-to-local 0755/0400 copy and bisync `_config` proof on rclone
    1.76.1.

## 7️⃣ Phase 7: Implementation Checklist (Execution)
- [x] Add field + RC/preview changes.
- [x] Add remembered default provider + dialog controls.
- [x] Add tests and guide/wiki/changelog text.
- [x] Run touched tests and full suite; docs checks and carveout.

## 8️⃣ Phase 8: Verification Dashboard
* **Verification Status:** `PASS`
* **Report:**
  - [x] Touched tests pass; full suite recorded in lane report.
  - [x] `tool/check-docs.py` 0 broken links, `tool/carveout_paths.py` exit 0.
  - [x] Old JSON and existing tasks stay off.

## ✅ Completion Note
Implemented as planned. Copies that start without the dialog keep the previous
behaviour because the field defaults false and is never seeded from the remembered
default outside the dialog.
