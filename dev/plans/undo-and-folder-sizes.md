# Undo and folder sizes

## Scope

Add in-memory undo for rename and ordinary moves. Show folder sizes on request.
On desktop, also measure eligible local folders in the background when enabled.

## Execution

- [x] A. Record individual arrivals and group them by the original user action.
  Compare the current item and the recorded item before restoring it. Check the
  old parent and name, use the existing guarded move, and verify the result.
  Wire shared commands into all layouts and test with rclone and widget tests.
- [ ] B. Extend the size display and folder menus. Count eligible local folders
  with a cancellable budget off the UI isolate. Cancel and invalidate across
  navigation, transfers and changes. Measure scroll frames, listing time and
  memory with the setting on and off.
- [ ] Collect and inspect screenshots, run the split suite and finish the guide.

The caller approved the same write protection as current moves. An external
writer can still arrive between the final check and the engine write.
