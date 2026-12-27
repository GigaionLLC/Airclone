/// Everything Settings → Assistant access shows and changes.
///
/// The file belongs to the app that has the engine, and a command in a terminal
/// changes the same file: this keeps no saved copy, reads it again when the
/// page is shown, when the window gets the focus, and whenever the list of what
/// the assistant did changes.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../assistant/activity_log.dart';
import '../assistant/core.dart';
import '../assistant/errors.dart';
import '../assistant/host.dart';
import '../assistant/place_path.dart';
import '../assistant/settings.dart';
import '../rclone/models/remote.dart';
import 'display_name.dart';
import 'entry_details.dart';
import 'places.dart';

const _unset = Object();

/// One row of "Where it may work": a place in the catalogue, or a saved grant
/// for a folder or a place that is gone.
@immutable
class AssistantPlaceRow {
  const AssistantPlaceRow({
    required this.id,
    required this.label,
    required this.kind,
    required this.cloud,
    this.root = '',
    this.place,
    this.grant,
    this.paused = false,
    this.canRetick = false,
    this.isFolder = false,
  });

  final String id;
  final String label;
  final String kind;
  final bool cloud;
  final String root;

  /// The place as it is now; null when it is gone and only the grant is left.
  final SavedPlace? place;
  final PlaceGrant? grant;

  /// It changed since it was allowed, or is gone.
  final bool paused;

  /// The place is there again, so the user can tick it again.
  final bool canRetick;
  final bool isFolder;
}

@immutable
class AssistantSettingsUi {
  const AssistantSettingsUi({
    this.settings = const AssistantSettings(),
    this.rows = const [],
    this.loaded = false,
    this.busy = false,
    this.error,
    this.auditError,
    this.placesWaiting = false,
    this.looks = const [],
    this.changes = const [],
    this.auditLoaded = false,
    this.clearing = false,
  });

  final AssistantSettings settings;
  final List<AssistantPlaceRow> rows;
  final bool loaded;

  /// A change is being written; the controls wait for it.
  final bool busy;

  /// The last change did not work.
  final String? error;

  /// The list of what the assistant did could not be cleared.
  final String? auditError;

  /// The engine was not up when the places were read.
  final bool placesWaiting;
  final List<ActivityEntry> looks;
  final List<ActivityEntry> changes;
  final bool auditLoaded;
  final bool clearing;

  AssistantSettingsUi copyWith({
    AssistantSettings? settings,
    List<AssistantPlaceRow>? rows,
    bool? loaded,
    bool? busy,
    Object? error = _unset,
    Object? auditError = _unset,
    bool? placesWaiting,
    List<ActivityEntry>? looks,
    List<ActivityEntry>? changes,
    bool? auditLoaded,
    bool? clearing,
  }) => AssistantSettingsUi(
    settings: settings ?? this.settings,
    rows: rows ?? this.rows,
    loaded: loaded ?? this.loaded,
    busy: busy ?? this.busy,
    error: identical(error, _unset) ? this.error : error as String?,
    auditError: identical(auditError, _unset)
        ? this.auditError
        : auditError as String?,
    placesWaiting: placesWaiting ?? this.placesWaiting,
    looks: looks ?? this.looks,
    changes: changes ?? this.changes,
    auditLoaded: auditLoaded ?? this.auditLoaded,
    clearing: clearing ?? this.clearing,
  );

  Set<Permission> allowedFor(AssistantPlaceRow row) {
    final grant = row.grant;
    if (grant == null) return const {};
    if (settings.set != AssistantSet.custom) return settings.allowed(grant);
    return grant.allow;
  }

  bool sharedFor(AssistantPlaceRow row) => row.grant?.shared ?? false;

  bool dryRunOnlyFor(AssistantPlaceRow row) => row.grant?.dryRunOnly ?? false;
}

class AssistantSettingsController
    extends AutoDisposeNotifier<AssistantSettingsUi> {
  AssistantCore? _core;
  ValueNotifier<int>? _revision;
  PlaceCatalog? _catalog;
  var _disposed = false;
  Future<void> _queue = Future.value();

  @override
  AssistantSettingsUi build() {
    ref.onDispose(() {
      _disposed = true;
      _revision?.removeListener(_onRevision);
    });
    unawaited(reload());
    return const AssistantSettingsUi();
  }

  void _onRevision() {
    if (_disposed) return;
    unawaited(reload(readCatalog: false));
  }

  /// Reads the settings, the places and the lists again. Changes made elsewhere
  /// show up with this.
  Future<void> reload({bool readCatalog = true}) {
    final done = _queue.then((_) => _load(readCatalog: readCatalog));
    _queue = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  Future<void> _load({required bool readCatalog}) async {
    if (_disposed) return;
    try {
      final core = await ref.read(assistantCoreProvider.future);
      if (_disposed) return;
      _core = core;
      if (!identical(_revision, core.log.revision)) {
        _revision?.removeListener(_onRevision);
        _revision = core.log.revision;
        _revision!.addListener(_onRevision);
      }
      final settings = await core.settings.load();
      var placesWaiting = state.placesWaiting;
      if (readCatalog || _catalog == null) {
        // Nothing here starts the engine: if it is not up the places can wait.
        if (core.engineIsUp()) {
          try {
            final client = await core.engine();
            _catalog = await core.places(client);
            placesWaiting = false;
          } catch (_) {
            placesWaiting = _catalog == null;
          }
        } else {
          placesWaiting = _catalog == null;
        }
      }
      if (_disposed) return;
      final looks = await core.log.looks();
      final changes = await core.log.changes();
      final rows = await _buildRows(settings, _catalog);
      if (_disposed) return;
      state = state.copyWith(
        settings: settings,
        rows: rows,
        loaded: true,
        placesWaiting: placesWaiting,
        looks: looks,
        changes: changes,
        auditLoaded: true,
      );
    } catch (_) {
      if (_disposed) return;
      state = state.copyWith(
        settings: const AssistantSettings(),
        loaded: true,
        error: 'Assistant settings could not be read.',
      );
    }
  }

  Future<List<AssistantPlaceRow>> _buildRows(
    AssistantSettings settings,
    PlaceCatalog? catalog,
  ) async {
    final grants = {for (final g in settings.places) g.id: g};
    final rows = <AssistantPlaceRow>[];
    final seen = <String>{};
    final bases = catalog?.all ?? const <SavedPlace>[];
    for (final place in bases) {
      final grant = grants[place.id];
      final paused = grant != null && await grant.placeIn(catalog!) == null;
      seen.add(place.id);
      rows.add(
        AssistantPlaceRow(
          id: place.id,
          label: place.label,
          kind: _kindFor(place),
          cloud: !place.remote.isLocal,
          root: place.root,
          place: place,
          grant: grant,
          paused: paused,
          canRetick: paused,
        ),
      );
      // The folders the user added inside this place.
      for (final g in settings.places) {
        if (seen.contains(g.id) || g.root.isEmpty) continue;
        if (!_isInside(g, place)) continue;
        final now = await g.placeIn(catalog!);
        seen.add(g.id);
        rows.add(
          AssistantPlaceRow(
            id: g.id,
            label: g.label,
            kind: 'Folder in ${displayName(place.label)}',
            cloud: !place.remote.isLocal,
            root: g.root,
            place:
                now ??
                SavedPlace(remote: place.remote, root: g.root, label: g.label),
            grant: g,
            paused: now == null,
            canRetick: now == null,
            isFolder: true,
          ),
        );
      }
    }
    // Grants whose place is gone, or whose catalogue was not read.
    for (final g in settings.places) {
      if (!seen.add(g.id)) continue;
      final paused = catalog != null;
      rows.add(
        AssistantPlaceRow(
          id: g.id,
          label: g.label,
          kind: g.remote != null
              ? 'Cloud'
              : (RegExp(r'^([A-Za-z]:)?/$').hasMatch(g.disk ?? '')
                    ? 'Drive'
                    : 'Folder of this computer'),
          cloud: g.remote != null,
          root: g.root,
          place: null,
          grant: g,
          paused: paused,
          canRetick: false,
          isFolder: g.root.isNotEmpty,
        ),
      );
    }
    return rows;
  }

  static bool _isInside(PlaceGrant grant, SavedPlace base) =>
      grant.remote != null
      ? grant.remote == base.remote.name
      : grant.disk == base.remote.fs;

  static String _kindFor(SavedPlace place) {
    if (!place.remote.isLocal) return 'Cloud';
    if (RegExp(r'^([A-Za-z]:)?/$').hasMatch(place.remote.fs)) return 'Drive';
    return 'Folder of this computer';
  }

  Future<void> _change(
    Future<Object?> Function(AssistantCore core) work,
  ) async {
    if (state.busy) return;
    state = state.copyWith(busy: true, error: null);
    try {
      final AssistantCore core;
      final known = _core;
      if (known != null) {
        core = known;
      } else {
        core = await ref.read(assistantCoreProvider.future);
      }
      await work(core);
      core.approvals.mayAskAgain();
      if (_disposed) return;
      final settings = await core.settings.load();
      final rows = await _buildRows(settings, _catalog);
      if (_disposed) return;
      state = state.copyWith(
        settings: settings,
        rows: rows,
        busy: false,
        error: null,
        loaded: true,
      );
    } catch (_) {
      if (_disposed) return;
      AssistantSettings now = state.settings;
      final core = _core;
      if (core != null) {
        try {
          now = await core.settings.load();
        } catch (_) {
          // Keep what was shown before.
        }
      }
      final rows = await _buildRows(now, _catalog);
      if (_disposed) return;
      state = state.copyWith(
        settings: now,
        rows: rows,
        busy: false,
        error: 'The change could not be saved. Nothing was changed.',
      );
    }
  }

  Future<void> setEnabled(bool on) => _change(
    (core) => core.settings.change((now) async => now.copyWith(enabled: on)),
  );

  Future<void> setCliEnabled(bool on) async {
    await _change(
      (core) =>
          core.settings.change((now) async => now.copyWith(cliEnabled: on)),
    );
    if (!on) await _core?.stopConsoleRuns();
  }

  Future<void> setConsoleEnabled(bool on) async {
    await _change(
      (core) =>
          core.settings.change((now) async => now.copyWith(consoleEnabled: on)),
    );
    if (!on) await _core?.stopConsoleRuns();
  }

  Future<void> chooseSet(AssistantSet choice) {
    if (state.settings.set == choice) return Future.value();
    return _change((core) {
      return core.settings.change((now) async {
        if (choice == AssistantSet.custom) return now.asCustom;
        return now.copyWith(set: choice);
      });
    });
  }

  /// Paused places cannot be ticked by anything else: the user does it here,
  /// and that writes a grant with the binding the place has now.
  Future<void> togglePlace(String id) async {
    if (state.busy) return;
    final row = state.rows.where((r) => r.id == id).firstOrNull;
    if (row == null) return;
    final old = row.grant;
    // An active grant is taken away by unticking.
    if (old != null && !row.paused) {
      await _change((core) {
        return core.settings.change((now) async {
          return now.copyWith(
            places: [
              for (final g in now.places)
                if (g.id != id) g,
            ],
          );
        });
      });
      return;
    }
    final place = row.place;
    final catalog = _catalog;
    if (place == null || catalog == null) {
      state = state.copyWith(
        error: 'This place can only be ticked again when it is there.',
      );
      return;
    }
    final binding = await catalog.binding(place);
    if (binding == null) {
      state = state.copyWith(error: 'This place cannot be used now.');
      return;
    }
    await _change((core) {
      return core.settings.change((now) async {
        // A paused place that is ticked again starts its permissions over, like
        // a new grant; "others can add files or see them" stays as it was.
        final before = now.places.where((g) => g.id == id).firstOrNull;
        final grant = PlaceGrant.of(
          place,
          binding: binding,
          allow: now.set == AssistantSet.custom
              ? const {Permission.look}
              : const <Permission>{},
          shared: before?.shared ?? false,
          dryRunOnly: before?.dryRunOnly ?? false,
        );
        return now.copyWith(
          places: [
            for (final g in now.places)
              if (g.id != grant.id) g,
            grant,
          ],
        );
      });
    });
  }

  Future<void> togglePermission(
    String id,
    Permission permission,
    bool on,
  ) async {
    if (state.busy) return;
    final row = state.rows.where((r) => r.id == id).firstOrNull;
    if (row == null) return;
    if (row.grant == null || row.paused) return;
    await _change((core) {
      return core.settings.change((now) async {
        return now.copyWith(
          places: [
            for (final g in now.places)
              if (g.id == id) _withPermission(g, permission, on) else g,
          ],
        );
      });
    });
  }

  static PlaceGrant _withPermission(
    PlaceGrant grant,
    Permission permission,
    bool on,
  ) {
    final allow = {...grant.allow};
    if (on) {
      allow.add(permission);
    } else {
      allow.remove(permission);
    }
    return grant.allowing(allow);
  }

  Future<void> setShared(String id, bool on) async {
    if (state.busy) return;
    final row = state.rows.where((r) => r.id == id).firstOrNull;
    if (row == null) return;
    if (row.grant == null || row.paused) return;
    await _change((core) {
      return core.settings.change((now) async {
        return now.copyWith(
          places: [
            for (final g in now.places)
              if (g.id != id)
                g
              else
                PlaceGrant(
                  label: g.label,
                  remote: g.remote,
                  disk: g.disk,
                  root: g.root,
                  binding: g.binding,
                  allow: g.allow,
                  shared: on,
                  dryRunOnly: g.dryRunOnly,
                ),
          ],
        );
      });
    });
  }

  Future<void> setDryRunOnly(String id, bool on) async {
    if (state.busy) return;
    final row = state.rows.where((r) => r.id == id).firstOrNull;
    if (row == null) return;
    if (row.grant == null || row.paused) return;
    await _change((core) {
      return core.settings.change((now) async {
        return now.copyWith(
          places: [
            for (final g in now.places)
              if (g.id != id)
                g
              else
                PlaceGrant(
                  label: g.label,
                  remote: g.remote,
                  disk: g.disk,
                  root: g.root,
                  binding: g.binding,
                  allow: g.allow,
                  shared: g.shared,
                  dryRunOnly: on,
                ),
          ],
        );
      });
    });
  }

  /// Checks that [path] is a folder inside [base] that [resolveInPlace] accepts.
  Future<({String? error, SavedPlace? place, String? binding})> checkFolder(
    SavedPlace base,
    String path,
  ) async {
    final core = _core;
    final catalog = _catalog;
    if (core == null || catalog == null) {
      return (error: 'Places are not ready yet.', place: null, binding: null);
    }
    try {
      final client = await core.engine();
      final at = await resolveInPlace(
        client,
        catalog,
        base,
        path,
        followsLinks: core.followsLinks(),
      );
      final found = await detailsOf(client, at.fs, at.path);
      if (found == null || !found.entry.isDir) {
        return (error: 'There is no folder there.', place: null, binding: null);
      }
      final place = SavedPlace(
        remote: base.remote,
        root: at.path,
        label: '${base.label}:${at.path}',
      );
      final binding = await catalog.binding(place);
      if (binding == null) {
        return (
          error: 'That folder cannot be used.',
          place: null,
          binding: null,
        );
      }
      return (error: null, place: place, binding: binding);
    } on AssistantError catch (e) {
      return (error: e.message, place: null, binding: null);
    } catch (_) {
      return (error: 'That folder cannot be used.', place: null, binding: null);
    }
  }

  /// Adds the folder [path] inside [base] and ticks it.
  Future<String?> addFolder(SavedPlace base, String path) async {
    if (state.busy) return null;
    final checked = await checkFolder(base, path);
    if (checked.error != null) return checked.error;
    final place = checked.place!;
    final binding = checked.binding!;
    await _change((core) {
      return core.settings.change((now) async {
        final old = now.places.where((g) => g.id == place.id).firstOrNull;
        final sameBinding = old != null && old.binding == binding;
        final grant = PlaceGrant.of(
          place,
          binding: binding,
          allow: sameBinding
              ? old.allow
              : (now.set == AssistantSet.custom
                    ? const {Permission.look}
                    : const <Permission>{}),
          shared: sameBinding ? old.shared : false,
          dryRunOnly: sameBinding ? old.dryRunOnly : false,
        );
        return now.copyWith(
          places: [
            for (final g in now.places)
              if (g.id != grant.id) g,
            grant,
          ],
        );
      });
    });
    return null;
  }

  /// Adds the folder the app's chooser picked from [base], still checked by
  /// [checkFolder] in the folder's own place.
  Future<String?> addPickedFolder(
    SavedPlace base, {
    required Remote remote,
    required String path,
  }) async {
    if (remote.fs != base.remote.fs) {
      return 'Choose a folder inside ${displayName(base.label)}.';
    }
    final String relative;
    if (base.root.isEmpty) {
      relative = path;
    } else if (path == base.root) {
      return 'Choose a folder inside this place.';
    } else if (path.startsWith('${base.root}/')) {
      relative = path.substring(base.root.length + 1);
    } else {
      return 'Choose a folder inside ${displayName(base.label)}.';
    }
    if (relative.isEmpty) return 'Choose a folder inside this place.';
    return addFolder(base, relative);
  }

  Future<void> startAnew() => _change((core) async {
    await core.settings.startAnew();
    return core.settings.load();
  });

  Future<void> clearLog() async {
    if (state.clearing) return;
    state = state.copyWith(clearing: true, auditError: null);
    try {
      final AssistantCore core;
      final known = _core;
      if (known != null) {
        core = known;
      } else {
        core = await ref.read(assistantCoreProvider.future);
      }
      await core.log.clear();
      final looks = await core.log.looks();
      final changes = await core.log.changes();
      if (_disposed) return;
      state = state.copyWith(
        looks: looks,
        changes: changes,
        clearing: false,
        auditError: null,
      );
    } catch (_) {
      if (_disposed) return;
      state = state.copyWith(
        clearing: false,
        auditError: 'The list could not be cleared.',
      );
    }
  }
}

final assistantSettingsProvider =
    NotifierProvider.autoDispose<
      AssistantSettingsController,
      AssistantSettingsUi
    >(AssistantSettingsController.new);
