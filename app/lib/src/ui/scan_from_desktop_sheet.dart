import 'dart:async';

import '../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zxing/scanner.dart'
    show
        BarcodeCapture,
        BarcodeFormat,
        BarcodeScanner,
        CameraPermissionException,
        CameraResolution,
        ScanWindow,
        ScannerController,
        ScannerException,
        ScannerStatus;

import '../state/android_native.dart';
import '../state/build_flavor.dart';
import '../state/config_io.dart';
import '../state/config_transfer_controller.dart';
import '../state/device_form.dart';
import '../state/host_platform.dart';
import '../state/offline_qr.dart';
import '../state/remote_summary.dart';
import '../state/service_id.dart';
import 'layout_kit/service_logo.dart';
import 'dialog_body.dart';
import 'layout_kit/service_name.dart';
import 'theme/tokens.dart';
import 'overflow_name.dart';

/// "Import QR Config": the scanner, or why there is none here.
///
/// For every way in that a computer has. Without this check the scanner opens
/// also where nothing can drive a camera, and in the Mac App Store app, which
/// has no permission for one: macOS ends an app that asks without it.
Future<void> importConfigByQr(BuildContext context) =>
    qrCameraScanAvailableFor(
      isAndroid: HostPlatform.isAndroid,
      isIOS: HostPlatform.isIOS,
      isMacOS: HostPlatform.isMacOS,
      isAndroidTv: androidIsTelevision,
      macAppStore: kMacAppStoreBuild,
    )
    ? showScanFromDesktopSheet(context)
    : showQrCameraUnavailableDialog(context);

/// Opens the phone-side "Import QR Config" flow (reworked 2026-07):
///  1. This phone GENERATES a one-time unlock code and shows it.
///  2. You enter that code on the computer's "Export QR Config" screen and make
///     the QR (the code is typed there privately — it never appears on the
///     computer's screen, so a screen-grab of the QR alone can't open it).
///  3. You scan the QR here. Because this phone already knows the code, it
///     decrypts AUTOMATICALLY — no code to retype on the phone.
///
/// The whole config travels inside the QR; there is NO network. The import lands
/// in the MANDATORY preview/merge review before anything is written.
Future<void> showScanFromDesktopSheet(BuildContext context) => Navigator.of(
  context,
).push<void>(MaterialPageRoute(builder: (_) => const _ScanFromDesktopScreen()));

/// What to do instead, where "Import QR Config" has no scanner: Windows, Linux,
/// the Mac App Store app, Android TV and the Web UI. A QR is only ever scanned
/// live; no picture of one is read.
///
/// The Web UI has its own words: a browser cannot import a config file (the
/// import first saves a backup on the computer that has the config).
String qrCameraUnavailableText({required bool web, required bool tv}) {
  if (web) {
    return 'The Web UI can\'t scan a QR or import a config file. Add your '
        'remotes here one at a time, or use "Import File Config" in the '
        'Airclone app on the computer that runs this Web UI (with Docker, see '
        'the Docker page of the guide). To send this config to a phone, use '
        '"Export QR Config" and scan it with the phone\'s camera (its "Import '
        'QR Config").';
  }
  return 'Airclone can\'t reach a camera on this device, so it can\'t scan a '
      'QR. Use "Export File Config" on the other device, bring the file here '
      'and use "Import File Config".'
      '${tv ? ' A TV needs a file manager app for that, and many have none.' : ''}'
      ' To send THIS device\'s config the other way, use "Export QR Config" '
      'and scan it with a phone\'s camera (its "Import QR Config").';
}

Future<void> showQrCameraUnavailableDialog(BuildContext context) {
  final c = AircloneTheme.of(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      title: Row(
        children: [
          Icon(Icons.no_photography_outlined, size: 20, color: c.primary),
          const SizedBox(width: Space.x2),
          Text(
            'QR import needs a camera',
            style: TextStyle(
              color: c.text,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      content: DialogBody(
        width: 420,
        child: Text(
          qrCameraUnavailableText(
            web: HostPlatform.isWeb,
            tv: androidIsTelevision,
          ),
          style: TextStyle(color: c.textMuted, fontSize: 13, height: 1.4),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        Space.x4,
        0,
        Space.x4,
        Space.x4,
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Got it'),
        ),
      ],
    ),
  );
}

/// The flow's steps. [showCode] displays this phone's generated unlock code;
/// [scanning] is the live camera; [unlocking] decrypts the scanned QR with that
/// code; [preview] is the MANDATORY review (type + endpoint per remote, collision
/// renames); [applying]/[report] run and summarise the merge; [error] is a
/// terminal dead-end with a retry.
enum _Step { showCode, scanning, unlocking, preview, applying, report, error }

class _ScanFromDesktopScreen extends ConsumerStatefulWidget {
  const _ScanFromDesktopScreen();

  @override
  ConsumerState<_ScanFromDesktopScreen> createState() =>
      _ScanFromDesktopScreenState();
}

class _ScanFromDesktopScreenState
    extends ConsumerState<_ScanFromDesktopScreen> {
  /// rclone's remote-name charset (letters/digits/`_`/`-`/`.`) — validate a
  /// collision rename before apply, exactly as the file-import wizard does.
  static final RegExp _validRemoteName = RegExp(r'^[A-Za-z0-9_.-]+$');

  /// QR codes only, anywhere in the picture (the default is a window in the
  /// middle), each code reported once while it stays in view. The camera runs
  /// at full HD: a large config is a dense code. autoStart:false — we drive
  /// start()/stop() ourselves so the camera is off on the code screen and the
  /// permission prompt only appears when the user taps "Scan the QR". Nothing
  /// here takes or keeps a picture.
  final ScannerController _scanner = ScannerController(
    formats: const {BarcodeFormat.qrCode},
    scanWindow: const ScanWindow.full(),
    resolution: CameraResolution.fullHd,
    autoStart: false,
  );

  _Step _step = _Step.showCode;
  bool _handledScan = false; // guard: process the first valid QR exactly once

  /// This phone's one-time unlock code, generated once for the session and shown
  /// on the code screen. The user enters it on the computer's Export QR Config;
  /// we decrypt the scanned QR with it automatically. Lives only here — never in
  /// provider state, never logged, never in the QR.
  final String _code = newPairingCode();
  String?
  _codeError; // "that didn't match" note carried back to the code screen

  // Multi-QR accumulation: a big config split across several chunk-QRs. We keep
  // scanning until all `_chunkTotal` (identified by `_chunkId`) are collected,
  // then reassemble into a single offline payload.
  final Map<int, String> _chunks = {};
  String? _chunkId;
  int _chunkTotal = 0;

  // Import review state (mirrors the file-import wizard's preview).
  ConfigModel? _incoming;
  ConfigModel? _existing;
  List<ImportDecision>? _plan;
  final _renames = <String, TextEditingController>{};

  /// Colliding remotes the user has chosen to OVERWRITE rather than rename.
  ///
  /// Per remote, not one switch for the whole import: a config being carried
  /// between two machines is usually a mix — a few remotes that genuinely
  /// changed and should land on top, and others that must not. Making it
  /// all-or-nothing forces the user to hand-edit a `-imported` suffix off every
  /// name they wanted replaced, which is the complaint this answers.
  final _replace = <String>{};

  String? _previewError;

  MergeReport? _report;
  String? _errorMessage;

  bool _disposed = false;

  /// Android's screen turned: see [_reopenCamera].
  StreamSubscription<Object?>? _rotations;
  Timer? _reopen;
  AppLifecycleListener? _lifecycle;

  /// Whether Android would ask for the camera again, asked once per refusal.
  Future<bool>? _canAskAgain;

  ConfigTransferController get _ctrl =>
      ref.read(configTransferControllerProvider);

  @override
  void initState() {
    super.initState();
    _rotations = androidDisplayRotations().listen((_) => _reopenSoon());
    _lifecycle = AppLifecycleListener(onResume: _resumeCamera);
    // However the camera is opened again (also by the scanner itself, on the
    // way back from Settings), what Android would ask is asked anew.
    _scanner.addListener(() {
      if (_scanner.value.status == ScannerStatus.starting) _canAskAgain = null;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _lifecycle?.dispose();
    _rotations?.cancel();
    _reopen?.cancel();
    _scanner.dispose();
    _disposeRenames();
    super.dispose();
  }

  void _disposeRenames() {
    for (final c in _renames.values) {
      c.dispose();
    }
    _renames.clear();
  }

  // --- Scan -----------------------------------------------------------------

  /// The scanner closes its camera when the app is hidden and opens it again
  /// when the app is shown. When Android replaces the Activity under a kept
  /// engine, the app goes from "detached" straight to "resumed", "shown" is
  /// never said and the preview stays black. So look again on "resumed".
  void _resumeCamera() {
    if (_disposed || _step != _Step.scanning) return;
    if (_scanner.value.status == ScannerStatus.idle) {
      unawaited(_scanner.start());
    }
  }

  /// Several turns in a row open the camera once, after the last one.
  void _reopenSoon() {
    _reopen?.cancel();
    _reopen = Timer(const Duration(milliseconds: 350), _reopenCamera);
  }

  /// Closes and opens the camera after the screen has turned: the Android camera
  /// plugin can keep the rotation from before the turn, and then shows the
  /// picture sideways or upside down until the camera is opened anew. What is
  /// collected of a several-code set stays.
  void _reopenCamera() {
    if (_disposed || _step != _Step.scanning) return;
    switch (_scanner.value.status) {
      case ScannerStatus.running:
        // Both at once: the scanner opens only after it has closed, and no
        // moment is left in which the app could go to the background between.
        unawaited(_scanner.stop());
        unawaited(_scanner.start());
      case ScannerStatus.starting:
        // Opening, perhaps with the rotation from before: look again.
        _reopenSoon();
      default:
        // Closed (in the background) or failed: nothing to turn.
        break;
    }
  }

  /// Arm and open the camera: clear any partial chunk collection, re-arm the
  /// one-shot guard, and start the scanner. The permission prompt (Android
  /// CAMERA / iOS NSCameraUsageDescription) surfaces here, in-flow, not at launch.
  void _beginScan() {
    _handledScan = false;
    setState(() {
      _codeError = null;
      _chunks.clear();
      _chunkId = null;
      _chunkTotal = 0;
      _step = _Step.scanning;
    });
    unawaited(_scanner.start());
  }

  /// Handles a camera detection: take the first non-empty raw QR value and route
  /// it. A self-contained Offline QR decrypts immediately; a multi-QR chunk is
  /// accumulated (camera stays live) until every chunk is in; anything else is a
  /// clear terminal error — NEVER a network fetch.
  void _onDetect(BarcodeCapture capture) {
    if (_handledScan) return;
    String? raw;
    for (final b in capture.barcodes) {
      if (b.text.isNotEmpty) {
        raw = b.text;
        break;
      }
    }
    if (raw == null) return;
    // A MULTI-QR chunk (a config too big for one QR): accumulate and KEEP the
    // camera running until every chunk is in — only then handle it.
    if (isOfflineQrChunk(raw)) {
      _collectChunk(raw);
      return;
    }
    _handledScan = true;
    unawaited(_scanner.stop());
    // A self-contained OFFLINE QR carries the whole encrypted config — decrypt it
    // with the code this phone generated. Anything else isn't an Airclone config QR.
    if (isOfflineQrPayload(raw)) {
      _decrypt(raw);
      return;
    }
    _toError(
      "That QR isn't an Airclone config QR. On your computer, open Airclone → "
      'Settings → "Export QR Config", enter the code shown on '
      '${ref.read(deviceFormProvider).thisOne}, then scan the QR it makes.',
    );
  }

  /// Collects one multi-QR chunk. A chunk whose [OfflineQrChunk.id] differs from
  /// the current batch starts a fresh collection (you scanned a different export).
  /// Once every chunk is present, reassemble and decrypt.
  void _collectChunk(String raw) {
    final chunk = parseOfflineQrChunk(raw);
    if (chunk == null) return; // malformed frame — ignore, keep scanning
    setState(() {
      if (_chunkId != chunk.id) {
        _chunkId = chunk.id;
        _chunkTotal = chunk.total;
        _chunks.clear();
      }
      _chunks[chunk.index] = chunk.body;
    });
    if (_chunks.length < _chunkTotal) return;
    _handledScan = true;
    unawaited(_scanner.stop());
    final assembled = assembleOfflineQrPayload(_chunks, _chunkTotal);
    if (assembled == null) {
      _toError('Some codes were missed. Scan again and capture every QR.');
      return;
    }
    _decrypt(assembled);
  }

  // --- Decrypt (with this phone's own code) + preview -----------------------

  /// Decrypts the scanned payload with the code this phone generated, parses the
  /// config, and lands in the MANDATORY preview. A wrong code (the computer typed
  /// it differently) returns to the code screen so the user can re-check + re-make
  /// the QR; a malformed or foreign QR is a terminal error.
  Future<void> _decrypt(String payload) async {
    setState(() => _step = _Step.unlocking);
    try {
      final text = await openOfflineQrPayload(payload, _code);
      if (_disposed) return;
      _incoming = parseIni(text);
      await _enterPreview();
    } on WrongPassphrase {
      if (_disposed) return;
      setState(() {
        _codeError =
            "That QR was made with a different code. On your computer, enter the "
            'code below EXACTLY, make the QR again, then scan it.';
        _step = _Step.showCode;
      });
    } on NotAnOfflineQr {
      _toError("That QR isn't an Airclone offline transfer.");
    } on CorruptEnvelope catch (e) {
      _toError(
        "That offline QR couldn't be read (${e.message}). Generate a fresh one.",
      );
    } on FormatException {
      _toError('That offline QR is malformed. Generate a fresh one.');
    } catch (_) {
      _toError("Couldn't open that QR. Try again.");
    }
  }

  /// Reads the live config, plans the merge, seeds collision-rename fields, and
  /// shows the review. Nothing is written until the user confirms the merge.
  Future<void> _enterPreview() async {
    try {
      final existing = await _ctrl.activeConfigModel();
      if (_disposed) return;
      final plan = planImport(existing, _incoming!);
      _disposeRenames();
      for (final d in plan) {
        if (d.collision) {
          _renames[d.name] = TextEditingController(
            text: d.renamedTo ?? '${d.name}-imported',
          );
        }
      }
      setState(() {
        _existing = existing;
        _plan = plan;
        _step = _Step.preview;
      });
    } catch (_) {
      _toError(
        "Received the config, but couldn't read your current remotes to "
        'preview the merge. Is the engine running?',
      );
    }
  }

  /// Builds and validates the final decision list from the rename fields — the
  /// same rules as the file-import wizard (non-empty, valid charset, no two
  /// remotes on one name, no silent overwrite of an existing remote).
  List<ImportDecision>? _editedPlan() {
    final plan = _plan!;
    final existing = _existing ?? const {};
    final edited = <ImportDecision>[];
    final finals = <String>[];
    for (final d in plan) {
      var renamedTo = d.renamedTo;
      // Replace short-circuits the rename entirely: the decision keeps its own
      // name and the create lands on the remote already using it. The rename
      // field is deliberately not validated — nothing will be written under it.
      if (d.collision && _replace.contains(d.name)) {
        finals.add(d.name);
        edited.add(
          ImportDecision(
            name: d.name,
            type: d.type,
            collision: true,
            replaceExisting: true,
          ),
        );
        continue;
      }
      if (d.collision) {
        final v = _renames[d.name]!.text.trim();
        if (v.isEmpty) {
          setState(
            () => _previewError = 'Give "${displayName(d.name)}" a new name.',
          );
          return null;
        }
        if (!_validRemoteName.hasMatch(v)) {
          setState(
            () => _previewError =
                '"$v" isn\'t a valid remote name — use letters, numbers, '
                '"_", "-" or ".".',
          );
          return null;
        }
        renamedTo = v;
      }
      final finalName = renamedTo ?? d.name;
      finals.add(finalName);
      edited.add(
        ImportDecision(
          name: d.name,
          type: d.type,
          collision: d.collision,
          renamedTo: renamedTo,
        ),
      );
    }
    if (finals.toSet().length != finals.length) {
      setState(
        () => _previewError = 'Two remotes would land on the same name.',
      );
      return null;
    }
    for (final d in edited) {
      // A replace is MEANT to land on an existing remote — it is the one case
      // where "that name is taken" is the intention rather than the error.
      if (d.replaceExisting) continue;
      if (d.collision && existing.containsKey(d.renamedTo)) {
        setState(
          () => _previewError =
              '"${d.renamedTo}" already exists — pick another name.',
        );
        return null;
      }
    }
    return edited;
  }

  Future<void> _applyMerge() async {
    final edited = _editedPlan();
    if (edited == null) return;
    setState(() {
      _previewError = null;
      _step = _Step.applying;
    });
    try {
      // applyMerge backs up, config/creates each remote through the RC seam, and
      // invalidates remotesProvider itself — so the list refreshes without us
      // touching ref after the await.
      final report = await _ctrl.applyMerge(_incoming!, edited);
      if (_disposed) return;
      setState(() {
        _report = report;
        _step = _Step.report;
      });
    } catch (e) {
      if (_disposed) return;
      _toError(e is ConfigTransferError ? e.message : 'Import failed.');
    }
  }

  void _toError(String message) {
    if (_disposed) return;
    setState(() {
      _errorMessage = message;
      _step = _Step.error;
    });
  }

  /// Full reset back to the code screen (fresh scan session, same code so the
  /// computer's already-typed code still matches).
  void _restart() {
    _disposeRenames();
    setState(() {
      _handledScan = false;
      _codeError = null;
      _chunks.clear();
      _chunkId = null;
      _chunkTotal = 0;
      _incoming = null;
      _existing = null;
      _plan = null;
      _report = null;
      _errorMessage = null;
      _previewError = null;
      _step = _Step.showCode;
    });
  }

  // --- Views ----------------------------------------------------------------

  Widget _showCodeView(AircloneColors c) => SingleChildScrollView(
    padding: const EdgeInsets.all(Space.x5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.x3),
        Icon(Icons.key_outlined, size: 40, color: c.primary),
        const SizedBox(height: Space.x3),
        Text(
          'Your one-time code',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: c.text,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: Space.x2),
        Text(
          'On your computer, open Airclone → Settings → "Export QR Config", '
          'enter this code, and make the QR. Then scan it below.',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.textMuted, fontSize: 13),
        ),
        const SizedBox(height: Space.x5),
        // The code itself — big, monospaced, with a copy affordance.
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.x4,
            vertical: Space.x4,
          ),
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: BorderRadius.circular(Radii.md),
            border: Border.all(color: c.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  _code,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.text,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: Space.x2),
              IconButton(
                tooltip: 'Copy code',
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: _code));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Code copied'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
                icon: Icon(Icons.copy_outlined, size: 18, color: c.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.x3),
        Text(
          "The code is case-insensitive to type — your computer uppercases it. "
          "It never travels in the QR, so a photo of the QR alone can't open "
          'your remotes.',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.textFaint, fontSize: 11),
        ),
        if (_codeError != null) ...[
          const SizedBox(height: Space.x3),
          Container(
            padding: const EdgeInsets.all(Space.x3),
            decoration: BoxDecoration(
              color: c.errorBg,
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline, size: 16, color: c.error),
                const SizedBox(width: Space.x2),
                Expanded(
                  child: Text(
                    _codeError!,
                    style: TextStyle(color: c.error, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.x5),
        FilledButton.icon(
          onPressed: _beginScan,
          icon: const Icon(Icons.qr_code_scanner, size: 18),
          label: const Text('Scan the QR'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        title: const Text('Import QR Config'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: switch (_step) {
          _Step.showCode => _showCodeView(c),
          _Step.scanning => _scanView(c),
          _Step.unlocking => _busyView(c, 'Unlocking…'),
          _Step.preview => _previewView(c),
          _Step.applying => _busyView(c, 'Importing…'),
          _Step.report => _reportView(c),
          _Step.error => _errorView(c),
        },
      ),
    );
  }

  Widget _scanView(AircloneColors c) => Column(
    children: [
      Expanded(
        // No template, so only the preview: none of the package's own buttons,
        // result sheet or "read a picture".
        child: BarcodeScanner(
          controller: _scanner,
          onDetect: _onDetect,
          // Black while the camera opens.
          placeholderBuilder: (context) =>
              const ColoredBox(color: Colors.black),
          // Camera unavailable / permission denied: a clear message, never a
          // crash. The permission is requested in-flow by the camera plugin
          // the first time the camera starts (never at launch).
          errorBuilder: (context, error) => _cameraError(c, error),
        ),
      ),
      // Not under a camera error: there is nothing to point then.
      ValueListenableBuilder(
        valueListenable: _scanner,
        builder: (context, state, _) => state.status == ScannerStatus.error
            ? const SizedBox.shrink()
            : _scanHint(c),
      ),
    ],
  );

  Widget _scanHint(AircloneColors c) => Padding(
    padding: const EdgeInsets.all(Space.x4),
    child: _chunkTotal > 0
        // Multi-QR in progress: show how many chunks are still to scan.
        ? Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.sm),
                child: LinearProgressIndicator(
                  value: _chunks.length / _chunkTotal,
                  minHeight: 4,
                  backgroundColor: c.surfaceSunken,
                ),
              ),
              const SizedBox(height: Space.x2),
              Text(
                'Scanned ${_chunks.length} of $_chunkTotal codes — keep '
                'pointing at the rest (any order).',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.text, fontSize: 13),
              ),
            ],
          )
        : Column(
            children: [
              Icon(Icons.qr_code_scanner, size: 24, color: c.primary),
              const SizedBox(height: Space.x2),
              Text(
                'Point the camera at the QR your computer is showing '
                '(Export QR Config). It opens automatically.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textMuted, fontSize: 13),
              ),
            ],
          ),
  );

  Widget _cameraError(AircloneColors c, ScannerException error) {
    final denied = error is CameraPermissionException;
    if (!denied) return _cameraErrorText(c, denied: false, canAsk: false);
    return FutureBuilder<bool>(
      future: _canAskAgain ??= androidCanAskForCamera(),
      builder: (context, asked) =>
          _cameraErrorText(c, denied: true, canAsk: asked.data ?? false),
    );
  }

  Widget _cameraErrorText(
    AircloneColors c, {
    required bool denied,
    required bool canAsk,
  }) {
    return Center(
      // Scrolls: a phone held sideways leaves little height.
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.x5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.no_photography_outlined, size: 40, color: c.error),
            const SizedBox(height: Space.x3),
            Text(
              denied ? 'Camera access is off' : "Couldn't start the camera",
              style: TextStyle(
                color: c.text,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: Space.x2),
            Text(
              canAsk
                  ? 'Airclone needs the camera to scan the QR code. Try again '
                        'and allow it, or use "Import File Config" instead.'
                  : denied
                  ? 'Airclone needs the camera to scan the QR code. Turn it on '
                        'in the device Settings → Apps → Airclone → Permissions, '
                        'then come back — or use "Import File Config" instead.'
                  : "This device can't scan a QR. Use \"Import File Config\" / "
                        '"Export File Config" to move your config instead.',
              textAlign: TextAlign.center,
              style: TextStyle(color: c.textMuted, fontSize: 13),
            ),
            if (canAsk) ...[
              const SizedBox(height: Space.x4),
              FilledButton.icon(
                onPressed: () => unawaited(_scanner.start()),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _previewView(AircloneColors c) {
    final plan = _plan ?? const [];
    final collisions = plan.where((d) => d.collision).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.fact_check_outlined, size: 20, color: c.primary),
                  const SizedBox(width: Space.x2),
                  Text(
                    'Review before importing',
                    style: TextStyle(
                      color: c.text,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.x2),
              Text(
                plan.isEmpty
                    ? 'The computer sent no remotes to import.'
                    : '${plan.length} remote${plan.length == 1 ? '' : 's'} from '
                          'your computer'
                          '${collisions > 0 ? '  ·  $collisions name${collisions == 1 ? '' : 's'} already in use' : ''}. '
                          'Check each one below before merging.',
                style: TextStyle(color: c.textFaint, fontSize: 12),
              ),
              if (collisions > 0) _replaceAllRow(c, plan, collisions),
            ],
          ),
        ),
        const SizedBox(height: Space.x3),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: Space.x4),
            children: [for (final d in plan) _decisionRow(c, d)],
          ),
        ),
        if (_previewError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x4),
            child: Text(
              _previewError!,
              style: TextStyle(color: c.error, fontSize: 12),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(Space.x4),
          child: Row(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text('Cancel', style: TextStyle(color: c.textMuted)),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: plan.isEmpty ? null : _applyMerge,
                icon: const Icon(Icons.merge_type, size: 16),
                label: const Text('Merge'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// One incoming remote: name, TYPE, and its ENDPOINT (host/url/base) — showing
  /// the endpoint is a plan §5 requirement so a swapped/overlay QR can't silently
  /// re-point a remote at an attacker's target without the user seeing it.
  Widget _decisionRow(AircloneColors c, ImportDecision d) {
    final section = _incoming?[d.name] ?? const <String, String>{};
    final endpoint = remoteEndpointSummary(section);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ServiceLogoOf(
            d.collision
                ? null
                : serviceIdOf(d.type, _incoming?[d.name] ?? const {}),
            child: Icon(
              d.collision ? Icons.sync_problem_outlined : Icons.cloud_outlined,
              size: 18,
              color: d.collision ? c.warning : c.textMuted,
            ),
          ),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: OverflowName(
                        d.name,
                        style: TextStyle(
                          color: c.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.x2),
                    Text(
                      d.type.isEmpty ? 'unknown type' : serviceName(d.type),
                      style: TextStyle(color: c.textFaint, fontSize: 11),
                    ),
                  ],
                ),
                if (endpoint.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      endpoint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.textMuted, fontSize: 11),
                    ),
                  ),
                if (d.collision) ...[
                  const SizedBox(height: Space.x2),
                  // Replace, or rename — never both, so the name field goes away
                  // when Replace is ticked. Leaving a field that will be ignored
                  // is what makes a form feel like it is lying to you.
                  Row(
                    children: [
                      SizedBox(
                        height: 22,
                        width: 22,
                        child: Checkbox(
                          value: _replace.contains(d.name),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: (v) => setState(() {
                            if (v ?? false) {
                              _replace.add(d.name);
                            } else {
                              _replace.remove(d.name);
                            }
                            _previewError = null;
                          }),
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                      Expanded(
                        child: Text(
                          'Replace the existing "${displayName(d.name)}"',
                          style: TextStyle(
                            color: _replace.contains(d.name)
                                ? c.error
                                : c.textMuted,
                            fontSize: 11,
                            fontWeight: _replace.contains(d.name)
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!_replace.contains(d.name)) ...[
                    const SizedBox(height: Space.x2),
                    Row(
                      children: [
                        Text(
                          'Import as',
                          style: TextStyle(color: c.textFaint, fontSize: 11),
                        ),
                        const SizedBox(width: Space.x2),
                        Expanded(
                          child: SizedBox(
                            height: 34,
                            child: TextField(
                              controller: _renames[d.name],
                              decoration: InputDecoration(
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: Space.x2,
                                  vertical: Space.x2,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(Radii.sm),
                                ),
                              ),
                              style: TextStyle(color: c.text, fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "Replace all" — ticks every colliding remote at once.
  ///
  /// Tristate on purpose: with some ticked it shows the dash rather than a lie
  /// in either direction, and pressing it from there selects all (the reading of
  /// a half-filled box that matches what someone reaching for it wants).
  Widget _replaceAllRow(
    AircloneColors c,
    List<ImportDecision> plan,
    int collisions,
  ) {
    final colliding = [
      for (final d in plan)
        if (d.collision) d.name,
    ];
    final all = colliding.every(_replace.contains);
    final none = !colliding.any(_replace.contains);
    void toggle() => setState(() {
      if (all) {
        _replace.clear();
      } else {
        _replace.addAll(colliding);
      }
      _previewError = null;
    });
    return Padding(
      padding: const EdgeInsets.only(top: Space.x2),
      child: InkWell(
        onTap: toggle,
        borderRadius: BorderRadius.circular(Radii.sm),
        child: Padding(
          padding: const EdgeInsets.all(Space.x1),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 22,
                width: 22,
                child: Checkbox(
                  value: all ? true : (none ? false : null),
                  tristate: true,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (_) => toggle(),
                ),
              ),
              const SizedBox(width: Space.x2),
              Text(
                all
                    ? 'Replacing all $collisions'
                    : 'Replace all $collisions with the incoming ones',
                style: TextStyle(
                  color: all ? c.error : c.textMuted,
                  fontSize: 12,
                  fontWeight: all ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _busyView(AircloneColors c, String label) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(strokeWidth: 2),
        const SizedBox(height: Space.x3),
        Text(label, style: TextStyle(color: c.textMuted, fontSize: 13)),
      ],
    ),
  );

  Widget _reportView(AircloneColors c) {
    final report = _report;
    final ok = report?.allOk ?? true;
    // Scrolls: a large import has more rows than a phone is high.
    return SingleChildScrollView(
      padding: const EdgeInsets.all(Space.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                ok ? Icons.check_circle_outline : Icons.report_problem_outlined,
                size: 22,
                color: ok ? c.success : c.warning,
              ),
              const SizedBox(width: Space.x2),
              Expanded(
                child: Text(
                  ok
                      ? 'Imported ${report?.created.length ?? 0} remote(s)'
                      : 'Imported with problems',
                  style: TextStyle(
                    color: c.text,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.x3),
          if ((report?.created ?? const []).isNotEmpty) ...[
            Text(
              'Merged',
              style: TextStyle(
                color: c.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: Space.x1),
            for (final name in report!.created)
              _outcomeRow(c, Icons.check, c.success, name, null),
          ],
          if ((report?.failed ?? const []).isNotEmpty) ...[
            const SizedBox(height: Space.x3),
            Text(
              "Didn't import",
              style: TextStyle(
                color: c.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: Space.x1),
            for (final f in report!.failed)
              _outcomeRow(c, Icons.close, c.error, f.name, f.error),
          ],
          const SizedBox(height: Space.x5),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _outcomeRow(
    AircloneColors c,
    IconData icon,
    Color tint,
    String name,
    String? detail,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: tint),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                displayName(name),
                style: TextStyle(color: c.text, fontSize: 12),
              ),
              if (detail != null)
                Text(
                  detail,
                  style: TextStyle(color: c.textFaint, fontSize: 11),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _errorView(AircloneColors c) => Padding(
    padding: const EdgeInsets.all(Space.x5),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.error_outline, size: 40, color: c.error),
        const SizedBox(height: Space.x3),
        Text(
          "Couldn't import",
          style: TextStyle(
            color: c.text,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: Space.x2),
        Text(
          _errorMessage ?? 'Unknown error',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.textMuted, fontSize: 13),
        ),
        const SizedBox(height: Space.x4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text('Close', style: TextStyle(color: c.textMuted)),
            ),
            const SizedBox(width: Space.x2),
            FilledButton(onPressed: _restart, child: const Text('Start over')),
          ],
        ),
      ],
    ),
  );
}
