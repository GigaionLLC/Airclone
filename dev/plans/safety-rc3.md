# Airclone 1.3.1-rc3 safety

| Metric | Value |
| --- | --- |
| Status | In progress |
| Base | 1.3.1-rc2 |

## Scope

Protect the names people read and verify file operations, extraction, and updates.
The lane brief defines the order and branch boundaries.

## Design

Format names at the display boundary. Keep original values in selection, sorting,
search matching, paths, clipboard actions, and editing. Use the same formatter in
the Flutter views served by the Web UI. Test the service layer against the pinned
engine with isolated config, home, and temporary directories.

## Execution and verification

- [x] Visible name formatting and rendering regressions.
- [x] Seeded file operations against rclone 1.76.1.
- [x] Recheck a destination after replace approval.
- [x] Canonical name equivalence on a normalizing Mac volume.
- [ ] Archive containment and transparent extraction failures.
- [ ] Update request and trust regressions.
- [ ] Security promises linked to executable tests.
- [ ] Suite isolation and split full run.

Run focused Flutter tests under the shared lock and scoped memory limit. Run the
docs and name checks before pushing each relevant topic. Run the split full suite
after the final topic.
