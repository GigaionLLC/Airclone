import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'engine_controller.dart';

@immutable
class BandwidthState {
  const BandwidthState({this.rate = 'off', this.loading = false});

  /// 'off' for unlimited, or an rclone rate like '10M'.
  final String rate;
  final bool loading;

  bool get isLimited => rate != 'off' && rate.isNotEmpty;

  BandwidthState copyWith({String? rate, bool? loading}) =>
      BandwidthState(rate: rate ?? this.rate, loading: loading ?? this.loading);
}

/// Live global bandwidth limit via `core/bwlimit`.
class BandwidthController extends Notifier<BandwidthState> {
  /// The limit that was asked for last, by hand or by the timetable; null when
  /// none was. An engine starts without it, so every new one is told.
  String? _asked;

  /// Counts what was asked, so that an answer that comes late changes nothing.
  int _turn = 0;

  @override
  BandwidthState build() {
    ref.listen(
      engineControllerProvider.select((e) => e.isReady ? e.client : null),
      (_, client) {
        if (client == null) return;
        _asked == null ? _load() : setLimit(_asked!);
      },
    );
    _load();
    return const BandwidthState();
  }

  Future<void> _load() async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    final turn = _turn;
    try {
      final res = await RcApi(client).core.bwlimit();
      if (turn != _turn) return;
      final rate = (res['rate'] ?? 'off').toString();
      state = state.copyWith(rate: rate.isEmpty ? 'off' : rate);
    } catch (_) {
      /* engine not ready yet */
    }
  }

  /// Whether the engine has the limit now. Without an engine it gets it as soon
  /// as there is one.
  Future<bool> setLimit(String rate) async {
    _asked = rate;
    final turn = ++_turn;
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return false;
    state = state.copyWith(loading: true);
    try {
      await RcApi(client).core.bwlimit(rate: rate);
      if (turn == _turn) state = BandwidthState(rate: rate);
      return true;
    } catch (_) {
      if (turn == _turn) state = state.copyWith(loading: false);
      return false;
    }
  }
}

final bandwidthControllerProvider =
    NotifierProvider<BandwidthController, BandwidthState>(
      BandwidthController.new,
    );
