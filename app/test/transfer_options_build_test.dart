import 'package:airclone/src/state/transfer_options.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildRcCall', () {
    test('plain copy carries srcFs/dstFs + async, no _config', () {
      final call = buildRcCall(const TransferOptions(), 'a:', 'b:');
      expect(call.method, 'sync/copy');
      expect(call.params['srcFs'], 'a:');
      expect(call.params['dstFs'], 'b:');
      expect(call.params['_async'], true);
      expect(call.params.containsKey('_config'), isFalse);
    });

    test('keepReplaced adds Suffix + SuffixKeepExtension to _config', () {
      final call = buildRcCall(
        const TransferOptions(mode: TransferMode.sync, keepReplaced: true),
        'a:',
        'b:',
      );
      expect(call.method, 'sync/sync');
      final config = call.params['_config'] as Map<String, dynamic>;
      expect(config['Suffix'], '.replaced');
      expect(config['SuffixKeepExtension'], true);
    });

    test('keepReplaced off leaves Suffix unset', () {
      final call = buildRcCall(const TransferOptions(), 'a:', 'b:');
      expect(call.params.containsKey('_config'), isFalse);
    });

    test('preview shows the suffix flags when keepReplaced', () {
      const o = TransferOptions(mode: TransferMode.move, keepReplaced: true);
      final cmd = rcloneCmdPreview(o, 'a:', 'b:');
      expect(
        cmd,
        contains('--suffix .replaced-DATE-TIME --suffix-keep-extension'),
      );
    });
  });

  test('keepReplaced round-trips through JSON', () {
    const o = TransferOptions(keepReplaced: true);
    expect(TransferOptions.fromJson(o.toJson()).keepReplaced, isTrue);
    expect(const TransferOptions().toJson()['keepReplaced'], isFalse);
  });

  group('performance controls', () {
    test('map to the right _config keys (omitted at default)', () {
      final dflt = buildRcCall(const TransferOptions(), 'a:', 'b:');
      expect(dflt.params.containsKey('_config'), isFalse);

      final call = buildRcCall(
        const TransferOptions(
          transfers: 8,
          checkers: 16,
          orderBy: 'size,descending',
          trackRenames: true,
          immutable: true,
        ),
        'a:',
        'b:',
      );
      final cfg = call.params['_config'] as Map<String, dynamic>;
      expect(cfg['Transfers'], 8);
      expect(cfg['Checkers'], 16);
      expect(cfg['OrderBy'], 'size,descending');
      expect(cfg['TrackRenames'], true);
      expect(cfg['Immutable'], true);
    });

    test('preview shows the flags', () {
      const o = TransferOptions(
        transfers: 8,
        orderBy: 'size',
        trackRenames: true,
      );
      final cmd = rcloneCmdPreview(o, 'a:', 'b:');
      expect(cmd, contains('--transfers 8'));
      expect(cmd, contains('--order-by size'));
      expect(cmd, contains('--track-renames'));
    });

    test('JSON round-trips + omits defaults', () {
      const o = TransferOptions(transfers: 4, orderBy: 'name');
      final j = o.toJson();
      expect(j['transfers'], 4);
      expect(j.containsKey('checkers'), isFalse); // default 0 omitted
      final back = TransferOptions.fromJson(j);
      expect(back.transfers, 4);
      expect(back.orderBy, 'name');
      expect(back.checkers, 0);
    });
  });

  group('the preview describes the run', () {
    // The `rclone cmd` tab is the thing people copy out and run by hand, so a
    // flag it shows that the dispatcher does not send is worse than showing no
    // flags at all. `extraFlags` was exactly that: rendered into the preview,
    // dropped by buildRcCall. Nothing ever wrote to it, so it never lied in
    // practice — it was a trap for whoever wired up the next input. It is gone,
    // and a saved task carrying the old key must not bring it back.
    test('a dropped key in a saved task is ignored, not resurrected', () {
      final o = TransferOptions.fromJson({
        'mode': 'sync',
        'extraFlags': ['--transfers 99', '--delete-during'],
      });
      final cmd = rcloneCmdPreview(o, 'a:', 'b:');
      expect(cmd, isNot(contains('99')));
      expect(cmd, isNot(contains('--delete-during')));
      expect(o.toJson().containsKey('extraFlags'), isFalse);
    });

    test('and the run it describes is the one that is dispatched', () {
      // Spot-check both directions on the flags that do exist: each one the
      // preview prints has a _config counterpart, and vice versa.
      const o = TransferOptions(
        mode: TransferMode.sync,
        transfers: 8,
        maxDeleteFiles: 5,
        compare: CompareMode.checksum,
      );
      final cmd = rcloneCmdPreview(o, 'a:', 'b:');
      final config =
          buildRcCall(o, 'a:', 'b:').params['_config']! as Map<String, dynamic>;
      expect(cmd, contains('--transfers 8'));
      expect(config['Transfers'], 8);
      expect(cmd, contains('--max-delete 5'));
      expect(config['MaxDelete'], 5);
      expect(cmd, contains('--checksum'));
      expect(config['Checksum'], true);
    });
  });

  group('keep file details', () {
    test('JSON round-trips and defaults to false', () {
      expect(const TransferOptions().keepFileDetails, isFalse);
      expect(const TransferOptions().toJson()['keepFileDetails'], isFalse);
      const on = TransferOptions(keepFileDetails: true);
      expect(on.toJson()['keepFileDetails'], isTrue);
      expect(TransferOptions.fromJson(on.toJson()).keepFileDetails, isTrue);
    });

    test('an old saved task without the field reads as false', () {
      final old = {
        'mode': 'copy',
        'skipNewer': false,
        'skipExisting': false,
        'dryRun': false,
        'keepReplaced': false,
        'includes': <String>[],
        'excludes': <String>[],
        'filters': <String>[],
      };
      final o = TransferOptions.fromJson(old);
      expect(o.keepFileDetails, isFalse);
      // And a later save writes the default rather than inventing true.
      expect(o.toJson()['keepFileDetails'], isFalse);
    });

    test('one-way modes send Metadata only when on', () {
      for (final mode in [
        TransferMode.copy,
        TransferMode.move,
        TransferMode.sync,
      ]) {
        final off = buildRcCall(TransferOptions(mode: mode), 'a:', 'b:');
        final offConfig = off.params['_config'];
        expect(
          offConfig == null || !(offConfig as Map).containsKey('Metadata'),
          isTrue,
          reason: '$mode off',
        );

        final on = buildRcCall(
          TransferOptions(mode: mode, keepFileDetails: true),
          'a:',
          'b:',
        );
        final cfg = on.params['_config'] as Map<String, dynamic>;
        expect(cfg['Metadata'], true, reason: '$mode on');
      }
    });

    test('bisync sends Metadata in _config only when on', () {
      final off = buildRcCall(
        const TransferOptions(mode: TransferMode.bisync),
        'a:',
        'b:',
      );
      expect(off.params.containsKey('_config'), isFalse);

      final on = buildRcCall(
        const TransferOptions(mode: TransferMode.bisync, keepFileDetails: true),
        'a:',
        'b:',
        resync: true,
      );
      expect(on.params['_config'], {'Metadata': true});
    });

    test('preview shows --metadata only when on, for every mode', () {
      for (final mode in TransferMode.values) {
        final off = rcloneCmdPreview(TransferOptions(mode: mode), 'a:', 'b:');
        expect(off, isNot(contains('--metadata')), reason: '$mode off');
        final on = rcloneCmdPreview(
          TransferOptions(mode: mode, keepFileDetails: true),
          'a:',
          'b:',
        );
        expect(on, contains('--metadata'), reason: '$mode on');
      }
    });
  });
}
