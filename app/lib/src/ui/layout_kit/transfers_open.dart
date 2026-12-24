/// What every layout needs around its list of transfers, however it looks: when
/// it is on screen, when it goes again by itself, and the switch for that.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../state/jobs_controller.dart';
import '../theme/tokens.dart';
import 'back.dart';
import 'transfers.dart';

/// Whether the list belongs on screen now. One that opened by itself waits for
/// the question or page in front of the window of [context].
bool watchTransfersList(BuildContext context, WidgetRef ref) =>
    switch (ref.watch(transfersListProvider)) {
      TransfersShown.closed => false,
      TransfersShown.asked => true,
      TransfersShown.byItself => ModalRoute.isCurrentOf(context) ?? true,
    };

/// Closes the list for the user, who has seen by now what ended.
void closeTransfersList(WidgetRef ref) {
  ref.read(transfersListProvider.notifier).close();
  ref.read(seenTransfersProvider.notifier).markAll();
}

/// For what draws the list when it comes on the screen: one that was asked for
/// in another arrangement of the window is not opened again.
void forgetTransfersList(WidgetRef ref) {
  final list = ref.read(transfersListProvider.notifier);
  if (ref.read(transfersListProvider) != TransfersShown.asked) return;
  scheduleMicrotask(list.close);
}

/// For the button that the list hangs from: call [followTransfersList] in build
/// and give [transfersPortal] to an [OverlayPortal].
mixin KitTransfersAnchor<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final transfersPortal = OverlayPortalController();

  /// It is open because somebody asked for it, so it may have the keyboard.
  void transfersAsked() {}

  void closeTransfers() => closeTransfersList(ref);

  void followTransfersList() {
    final wanted = watchTransfersList(context, ref);
    if (wanted == transfersPortal.isShowing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || wanted == transfersPortal.isShowing) return;
      setState(wanted ? transfersPortal.show : transfersPortal.hide);
      if (!wanted) return KitFloats.instance.remove(closeTransfers);
      KitFloats.instance.add(closeTransfers);
      if (ref.read(transfersListProvider) == TransfersShown.asked) {
        transfersAsked();
      }
    });
  }

  /// One that was opened on purpose belongs to the window as it was then.
  @override
  void initState() {
    super.initState();
    forgetTransfersList(ref);
  }

  @override
  void dispose() {
    KitFloats.instance.remove(closeTransfers);
    super.dispose();
  }
}

/// Around the list. When it opened by itself it goes [after] all is done, unless
/// something failed or has something to say, the pointer rests on it or it was
/// used.
class KitTransfersLeave extends ConsumerStatefulWidget {
  const KitTransfersLeave({super.key, this.onUse, required this.child});

  /// A press anywhere in it.
  final VoidCallback? onUse;
  final Widget child;

  static const after = Duration(seconds: 6);

  @override
  ConsumerState<KitTransfersLeave> createState() => _KitTransfersLeaveState();
}

class _KitTransfersLeaveState extends ConsumerState<KitTransfersLeave> {
  Timer? _timer;
  bool _over = false;
  bool _used = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _wait(bool leaves) {
    if (!leaves) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    // Not marked as seen: the button goes on saying that all is done.
    _timer ??= Timer(
      KitTransfersLeave.after,
      () => ref.read(transfersListProvider.notifier).close(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final byItself =
        ref.watch(transfersListProvider) == TransfersShown.byItself;
    final well = ref.watch(
      jobsControllerProvider.select(
        (jobs) => !jobs.any(
          (j) =>
              j.isActive ||
              j.status == JobStatus.failed ||
              // A task says the same after every run.
              j.notice != null && !j.inBackground,
        ),
      ),
    );
    _wait(byItself && well && !_over && !_used);
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Listener(
        onPointerDown: (_) {
          if (!_used) setState(() => _used = true);
          widget.onUse?.call();
        },
        child: widget.child,
      ),
    );
  }
}

/// The check box that belongs in every list of transfers, always in sight.
class KitOpenTransfersSwitch extends ConsumerWidget {
  const KitOpenTransfersSwitch({
    super.key,
    required this.style,
    required this.accent,
    this.height = 32,
    this.padding = const EdgeInsets.symmetric(horizontal: Space.x2),
  });

  final TextStyle style;
  final Color accent;

  /// The least it is high. Large text makes it higher.
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(openTransfersProvider);
    void set(bool to) => ref.read(openTransfersProvider.notifier).set(to);
    return MergeSemantics(
      child: InkWell(
        key: const ValueKey('open-transfers'),
        onTap: () => set(!on),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Padding(
            padding: padding,
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 24,
                  child: Checkbox(
                    value: on,
                    onChanged: (to) => set(to!),
                    activeColor: accent,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                const SizedBox(width: Space.x2),
                Expanded(child: Text(kOpenTransfersLabel, style: style)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
