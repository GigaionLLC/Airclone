import '../native/mpv_access.dart';
import '../state/display_name.dart';
import '../state/diagnostics.dart';
import '../state/host_platform.dart';
import '../state/media_formats.dart';
import '../state/open_external.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../state/media_prefs.dart';
import '../state/media_tracks.dart';
import '../state/sidecar_subs.dart';
import 'preview_failure.dart';
import 'theme/tokens.dart';
import 'track_picker.dart';
import 'tv_now_playing.dart';
import 'tv_player_keys.dart';
import 'tv_video_controls.dart';

/// How long a media file may sit without ever reaching "playing" before we stop
/// showing a spinner and offer a way out. Cloud objects come through the local
/// engine and can genuinely take a while to start, so this is deliberately
/// generous — it exists to kill the *infinite* black screen, not to be strict.
const Duration _startTimeout = Duration(seconds: 45);

/// The same deadline for a NETWORK stream, which has further to travel and more
/// to do before a first frame: resolve a manifest, fetch the first segments,
/// and negotiate with a server that may be throttling or still starting a live
/// broadcast. 45 seconds is generous for a cloud object arriving through the
/// local engine and tight for an HLS source on a slow link, so a stream gets
/// its own, longer budget rather than inheriting one tuned for a different job.
const Duration _networkStartTimeout = Duration(seconds: 120);

/// Whether a video in [state] is on screen: its picture has a size, or it plays
/// and has no picture.
@visibleForTesting
bool showsSomething(PlayerState state) =>
    (state.width ?? 0) > 0 ||
    state.position > Duration.zero &&
        state.tracks.audio.any((t) => t.id != 'auto' && t.id != 'no') &&
        state.tracks.video.every((t) => t.id == 'auto' || t.id == 'no');

/// Whether libmpv draws subtitles itself (libass) instead of media_kit's
/// Flutter text overlay. **Off until plan spike A0.2 passes** — see
/// `dev/plans/player-format-support-plan.md` §4.A0 and §4.B.
///
/// It is the only way image subtitles (Blu-ray PGS, DVD VobSub, DVB) appear at
/// all, and the only way ASS keeps its styling: with it off, media_kit hides
/// libmpv's subtitle output (`sub-visibility=no`) and shows only the plain
/// text mpv extracts, which a bitmap does not have. What it costs is unknown
/// until measured on a real Android TV: frame drops with heavy ASS on a TV
/// SoC, and Android needs a bundled font (media_kit's `libassAndroidFont` and
/// `libassAndroidFontName`, plan Q2) or libass finds no glyphs. **Do not flip
/// this without adding that font**, or every subtitle on Android goes blank.
///
/// Spiked on the API 36 TV emulator, 2026-10-05: Noto Sans Regular (OFL) as an
/// asset plus `libassAndroidFont: 'assets/fonts/NotoSans-Regular.ttf'` and
/// `libassAndroidFontName: 'Noto Sans'` loads (media_kit copies it out and
/// sets `sub-fonts-dir`). What libass then draws could not be judged there —
/// it renders into the video frame, which the emulator leaves black — so the
/// real-TV check stands. Flipping this also needs [TvSubtitleLine] (the TV
/// overlay's own text line) to stand down, or the TV shows every line twice.
///
/// While it is false the player follows the plan's fallback: TV-sized text
/// subtitles ([subtitleViewConfigurationFor]), image tracks listed but
/// disabled as "can't be shown here", and an image track libmpv picked on its
/// own switched off rather than left showing nothing (plan Q3).
const bool kLibassSubtitles = false;

/// Whether this player can show an image subtitle. Never on the web, whose
/// `<video>` element has no libmpv renderer to turn on.
bool get _imageSubsRenderable => kLibassSubtitles && !HostPlatform.isWeb;

/// Why a LOCAL playlist so often cannot play, in words the error itself will
/// never say.
///
/// A `.m3u8` is not media. It names other files by a path relative to its own
/// location, so a copy saved on its own has nothing to point at: the player
/// dutifully asks for a sibling that was never downloaded and reports a failure
/// naming a URL the user has never seen. Reported by a user who downloaded one
/// from a site where it played, which is the normal way to arrive here.
///
/// Only for a playlist we are serving OURSELVES. A network stream resolves its
/// children against their own origin, where they actually live, so the same
/// message there means something else entirely and this hint would be a lie.
@visibleForTesting
String? playlistHintFor({required String url, required bool isNetworkStream}) {
  if (isNetworkStream) return null;
  final path = Uri.tryParse(url)?.path ?? url;
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return null;
  if (!kPlaylistExts.contains(name.substring(dot + 1).toLowerCase())) {
    return null;
  }
  return 'A playlist file does not contain any media. It points at other files '
      'next to it, so a copy saved on its own has nothing to play. To play the '
      'original, use Tools > Open network stream and paste the address you '
      'downloaded it from.';
}

/// Embeddable video / audio player powered by media_kit.
///
/// Designed to live inside the preview surface (the dialog, or Quick Look's
/// fullscreen page). It owns a single [Player] for its lifetime and tears it
/// down in [dispose]. For video it renders a [Video] surface on a black
/// backdrop; for [audioOnly] it shows a themed audio card with transport
/// controls.
///
/// FAILURE HANDLING is the point of most of this class. libmpv reports almost
/// nothing by throwing: [Player.open] resolves a Future that rejects
/// asynchronously, and decode/transport problems arrive later on
/// [PlayerStream.error]. Anything not observed shows up to the user as a black
/// rectangle that never plays, which is indistinguishable from a hang. So we
///
///  * await [Player.open] and catch its async rejection,
///  * subscribe to [PlayerStream.error],
///  * track [PlayerStream.buffering] so a slow start looks like loading, and
///  * arm a [_startTimeout] watchdog for the case where libmpv reports nothing
///    at all.
///
/// Every one of those paths lands on the same error card, which offers Retry
/// and — when the host supplies [onOpenExternally] — a hand-off to another app.
///
/// REPEAT: the player honours [repeatPlaybackProvider] — a persisted toggle,
/// exposed as a button in the video controls and on the audio card — by setting
/// libmpv's playlist mode to [PlaylistMode.single]. Toggling it takes effect on
/// the playing file immediately, not just the next one.
///
/// NOTE: `MediaKit.ensureInitialized()` is expected to be called once in
/// `main()` by the integrator — this widget does not initialize the library.
class MediaPreviewBody extends ConsumerStatefulWidget {
  const MediaPreviewBody({
    super.key,
    required this.url,
    this.headers = const {},
    this.audioOnly = false,
    this.isNetworkStream = false,
    this.onOpenExternally,
    this.onPrevious,
    this.onNext,
    this.title = '',
    this.loadSidecars,
    this.onControls,
  });

  /// Direct/streamable URL of the media to play.
  final String url;

  /// Optional HTTP headers (e.g. auth) forwarded to the media source.
  final Map<String, String> headers;

  /// When true, render the compact audio card instead of a video surface.
  final bool audioOnly;

  /// True when [url] names a host outside this machine, rather than an object
  /// served by the local engine. Buys a longer start deadline, and nothing else
  /// — credentials are withheld by [ObjectRef.sendableHeaders] on the URL's own
  /// merits, never on the strength of this flag.
  final bool isNetworkStream;

  /// Hands this file to another app. When non-null the error card offers it as
  /// a fallback — the codec libmpv can't handle is often one the phone's own
  /// video player can.
  final VoidCallback? onOpenExternally;

  /// Move to the sibling before / after this one, or null at the ends (and when
  /// the host has no sibling list at all).
  ///
  /// A television reported the absence of these: on a remote there is no swipe
  /// and no click target, so an audio player with only play/pause is a player
  /// you cannot get out of without leaving the screen. They render as skip
  /// buttons either side of play/pause, disabled at the ends rather than hidden,
  /// so the control row does not reflow as you move through an album.
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// What to call this media on a surface that has no header of its own — the
  /// television now-playing screen. The pointer card and the video frame both
  /// sit under a host that already shows the name, so they ignore it.
  final String title;

  /// Finds the subtitle files next to this video, with an object reference for
  /// each (see `state/sidecar_subs.dart`). Called once per preview — a Retry
  /// re-ADDS what it found to the new player but does not look again. Null when
  /// the host has no folder to look in, and for audio.
  final Future<List<SidecarSource>> Function()? loadSidecars;

  /// Told when the controls over a video come and go on a television, so that
  /// the host's own title bar can go with them: a remote has no tap to hide it.
  /// Until the film plays, and when it cannot, they count as shown.
  final ValueChanged<bool>? onControls;

  @override
  ConsumerState<MediaPreviewBody> createState() => _MediaPreviewBodyState();
}

class _MediaPreviewBodyState extends ConsumerState<MediaPreviewBody> {
  Player? _player;
  VideoController? _controller;

  /// The remote's transport controls. Created with the player and torn down
  /// with it, so a Retry gets a controller bound to the new player rather than
  /// one still holding the old one.
  ///
  /// Non-null on every platform, not only a television: the D-pad half is gated
  /// inside it, while the MEDIA keys are honoured everywhere, because a
  /// keyboard's transport keys and a Bluetooth remote paired to a phone are the
  /// same keys and ignoring them buys nothing.
  TvPlaybackController? _tv;

  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _bufferingSub;
  StreamSubscription<bool>? _playingSub;
  List<StreamSubscription<Object?>> _pictureSubs = const [];
  Timer? _watchdog;

  /// Non-null once anything has gone wrong; drives the error card.
  String? _error;

  /// True from open until the first frame actually plays.
  bool _loading = true;

  /// Set once playback has genuinely started. After that we STOP treating
  /// [PlayerStream.error] as fatal: libmpv also reports non-fatal problems
  /// there, and tearing a playing video down for one of those would be a worse
  /// bug than the black screen this class exists to fix.
  bool _started = false;

  /// The tracks the person picked in THIS preview, by kind. They outlive a
  /// Retry on purpose: Retry builds a new player, which would otherwise come
  /// back on libmpv's default tracks, and someone who switched a film to
  /// German before it stalled should not have to do it again. A new preview —
  /// the next file in Quick Look — is a new State and starts clean.
  final Map<TrackKind, TrackChoice> _sessionPicks = {};

  /// The sidecar lookup, started once per preview (see
  /// [MediaPreviewBody.loadSidecars]). Never fails: a lookup that throws is
  /// simply no sidecars.
  Future<List<SidecarSource>>? _sidecars;

  /// Bumped by [_teardown] so a callback from a REPLACED player (a
  /// `waitUntilFirstFrameRendered` future that resolves after Retry swapped the
  /// player out) can't clear the new attempt's loading/watchdog state.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(MediaPreviewBody old) {
    super.didUpdateWidget(old);
    // The host rebuilds with fresh closures as the sibling list moves under it,
    // and hands a NULL one at either end. Re-pointing them here is what keeps
    // the remote's ⏭/⏮ keys honest without rebuilding the player.
    _tv
      ?..onPrevious = widget.onPrevious
      ..onNext = widget.onNext;
  }

  @override
  void dispose() {
    _teardown();
    super.dispose();
  }

  /// Builds a fresh player and starts playback. Safe to call again after
  /// [_teardown] (that is exactly what Retry does).
  Future<void> _start() async {
    final generation = _generation;
    final Player player;
    VideoController? controller;
    try {
      // Explicit configuration, NOT Player(). The default whitelist includes
      // `file`, and media_kit hardcodes allowed_extensions=ALL alongside it, which
      // between them let a crafted manifest open a local path. See
      // kPreviewProtocols.
      player = Player(
        configuration: PlayerConfiguration(
          protocolWhitelist: widget.isNetworkStream
              ? kNetworkStreamProtocols
              : kPreviewProtocols,
          libass: kLibassSubtitles,
        ),
      );
      _player = player;
      _tv =
          TvPlaybackController(
              target: MediaKitPlaybackTarget(player),
              onPrevious: widget.onPrevious,
              onNext: widget.onNext,
              // The audio screen's controls ARE the screen, so they never hide and
              // the arrows belong to focus traversal. A video overlay hides, and its
              // arrows scrub.
              alwaysVisible: widget.audioOnly,
              tvKeysEnabled: tvPlayerEnabled,
              imageSubsRenderable: _imageSubsRenderable,
            )
            ..onTrackPicked = _onTrackPicked
            ..addListener(_reportControls);
      if (!widget.audioOnly) {
        controller = VideoController(player);
        _controller = controller;
      }
    } catch (e) {
      if (mounted) setState(() => _fail('$e'));
      return;
    }

    // libmpv surfaces decode/transport failures here, NOT by throwing.
    _errorSub = player.stream.error.listen((message) {
      if (_started) return; // see [_started] — non-fatal once it's playing
      if (_recoverFromAudioDecoder(player, message)) return;
      if (mounted) setState(() => _fail(message));
    });
    _bufferingSub = player.stream.buffering.listen((buffering) {
      // `|| !_started` matters: libmpv stops "buffering" as soon as it has
      // demuxed enough, which for a video is well BEFORE (and sometimes
      // instead of) a frame reaching the screen. Clearing the spinner then
      // would leave a bare black rectangle with no sign anything is happening.
      if (mounted && _error == null) {
        setState(() => _loading = buffering || !_started);
      }
    });
    if (controller != null) {
      // VIDEO: the success signal is a rendered FRAME, not `playing`. libmpv
      // happily reports playing while its video output never comes up (the
      // Android emulator does exactly this — `eglCreateContext` fails with
      // EGL_BAD_ATTRIBUTE and every frame is dropped), and trusting `playing`
      // there would cancel the watchdog and hand the user the very black
      // rectangle this class exists to eliminate.
      //
      // On Linux the empty surface that is there before the file is read counts
      // as one, and what libmpv says about a damaged file would be ignored. So
      // the picture must have a size as well.
      var frame = false;
      void look() {
        if (frame && showsSomething(player.state)) _markStarted(generation);
      }

      controller.waitUntilFirstFrameRendered
          .then((_) {
            frame = true;
            look();
          })
          // Swallowed on purpose: if the first frame never arrives, the
          // watchdog is what surfaces it, with Retry + the app hand-off.
          .catchError((_) {});
      _pictureSubs = [
        player.stream.width.listen((_) => look()),
        player.stream.position.listen((_) => look()),
      ];
    } else {
      // AUDIO: there is no frame to wait for, so `playing` IS the signal.
      _playingSub = player.stream.playing.listen((playing) {
        if (playing) _markStarted(generation);
      });
    }
    _watchdog = Timer(
      widget.isNetworkStream ? _networkStartTimeout : _startTimeout,
      () {
        if (mounted && _error == null && !_started) {
          setState(
            () => _fail(
              "This media didn't start playing. It may use a format Airclone "
              "can't decode, or the connection may be too slow to stream it.",
            ),
          );
        }
      },
    );

    _watchSidecars(generation);

    // Before open, so libmpv's own track selection honours them.
    await _applyLanguagePrefs(player);
    if (generation != _generation || !mounted) return;

    final credentialledUrl = loopbackUrlWithCredentials(
      widget.url,
      widget.headers,
    );
    try {
      // Awaited: open() rejects ASYNCHRONOUSLY, so a bare call would leave the
      // failure unobserved and the user staring at black forever.
      await player.open(
        // Credentials go in the URL when they can, and only then fall back to
        // headers. mpv's http-header-fields is GLOBAL: every header given here
        // is replayed on every request mpv makes for this stream, including the
        // segments an HLS manifest names — so a manifest on the user's own
        // remote could point a segment at someone else's host and be handed the
        // engine's credential. A URL userinfo is scoped by whoever makes the
        // request instead. See loopbackUrlWithCredentials.
        Media(
          credentialledUrl ?? widget.url,
          httpHeaders: credentialledUrl != null
              ? const {}
              : ObjectRef(widget.url, widget.headers).sendableHeaders,
        ),
        play: true,
      );
    } catch (e) {
      if (mounted) setState(() => _fail('$e'));
      return;
    }
    // After open, so the playlist exists to apply the mode to. Never fatal:
    // failing to set repeat is not a reason to kill a playing file.
    if (mounted) _applyRepeat(player, ref.read(repeatPlaybackProvider));
  }

  /// Push the repeat preference into [player]. [PlaylistMode.single] loops the
  /// current file, which is the whole playlist here — the preview opens exactly
  /// one [Media].
  void _applyRepeat(Player player, bool repeat) {
    unawaited(
      player
          .setPlaylistMode(repeat ? PlaylistMode.single : PlaylistMode.none)
          .catchError((_) {}),
    );
  }

  /// Sets mpv `alang` / `slang` (or `sid=no`) from the remembered languages
  /// (plan Q4). Best-effort: a player that refuses an option still plays.
  Future<void> _applyLanguagePrefs(Player player) async {
    if (!hasMpv(player)) return;
    final options = languageOptions(
      audio: ref.read(preferredAudioLanguageProvider),
      subtitle: ref.read(preferredSubtitleLanguageProvider),
    );
    for (final e in options.entries) {
      try {
        await mpvSetProperty(player, e.key, e.value);
      } catch (_) {
        // Not fatal; libmpv's default selection stands.
      }
    }
  }

  /// Starts the sidecar lookup if this preview has not yet, and tells the
  /// current controller how many are coming, so the subtitle button is there
  /// before they are.
  void _watchSidecars(int generation) {
    final load = widget.loadSidecars;
    if (load == null || widget.audioOnly) return;
    _sidecars ??= () async {
      try {
        return await load();
      } catch (_) {
        return const <SidecarSource>[];
      }
    }();
    _sidecars!.then((found) {
      if (generation == _generation) _tv?.expectedSidecars = found.length;
    });
  }

  /// Adds the sidecars to the player with mpv `sub-add`, after the file has
  /// loaded (it fails before) — `auto`, so they appear in the picker and the
  /// file's own choice stands, except the one [sidecarToSelect] picks when the
  /// file has no subtitles of its own.
  ///
  /// The title is the sidecar's file name and the language is the one its
  /// name declares; neither is ever the URL, which carries the engine's
  /// credential. A failure is logged without either and skipped: playback
  /// never fails because a subtitle file did.
  Future<void> _addSidecars(int generation) async {
    final pending = _sidecars;
    final player = _player;
    final tv = _tv;
    if (pending == null || player == null || tv == null) return;
    final sources = await pending;
    if (sources.isEmpty || generation != _generation) return;
    if (!hasMpv(player)) return;
    final select = sidecarToSelect(
      [for (final s in sources) s.sidecar],
      fileHasSubtitles: tv.target.tracks.subtitle.any(
        (t) => t.id != 'auto' && t.id != 'no',
      ),
      preferred: ref.read(preferredSubtitleLanguageProvider),
    );
    for (var i = 0; i < sources.length; i++) {
      if (generation != _generation) return;
      final source = sources[i];
      final url = sidecarUrl(source.object);
      if (url == null) continue;
      final title = source.sidecar.title;
      final language = canonicalLanguage(source.sidecar.language);
      tv.externalSubtitleTitles.add(title);
      try {
        await mpvCommand(player, [
          'sub-add',
          url,
          i == select ? 'select' : 'auto',
          title,
          ?language,
        ]);
      } catch (e) {
        logDiagnostic(
          DiagLevel.warning,
          'player',
          'A subtitle file next to a video could not be loaded.',
          detail: e,
        );
      }
    }
  }

  /// A pick in any picker: remembered for this preview (re-applied after a
  /// Retry) and, when the track says what language it is, for the next file.
  void _onTrackPicked(TrackChoice choice) {
    _sessionPicks[choice.kind] = choice;
    final pref = preferenceFor(choice);
    if (pref == null) return;
    if (choice.kind == TrackKind.audio) {
      ref.read(preferredAudioLanguageProvider.notifier).set(pref);
    } else {
      ref.read(preferredSubtitleLanguageProvider.notifier).set(pref);
    }
  }

  /// Everything that needs a file actually loaded: the picks this preview
  /// already made, re-applied to a player a Retry rebuilt, and the image
  /// subtitle rule. Never fatal.
  Future<void> _afterStart(int generation) async {
    if (generation != _generation) return;
    await _addSidecars(generation);
    final tv = _tv;
    if (tv == null || generation != _generation) return;
    for (final pick in _sessionPicks.values) {
      if (generation != _generation) return;
      if (pick.kind == TrackKind.audio) {
        await tv.target.setAudio(AudioTrack(pick.id, null, null));
      } else {
        await tv.target.setSubtitle(
          pick.isOff ? SubtitleTrack.no() : SubtitleTrack(pick.id, null, null),
        );
      }
    }
    // Plan Q3: libmpv picks the file's default subtitle on its own. If that is
    // an image track this player cannot draw, the person sees nothing and is
    // told nothing — so switch subtitles off, and let the picker say why. A
    // pick the person made wins; this only corrects libmpv's.
    if (_sessionPicks.containsKey(TrackKind.subtitle) ||
        tv.imageSubsRenderable) {
      return;
    }
    final selected = await tv.target.selection();
    if (generation != _generation) return;
    if (shouldDropAutoSubtitle(
      tracks: tv.target.tracks,
      selectedId: selected.subtitle,
      imageSubsRenderable: tv.imageSubsRenderable,
    )) {
      await tv.target.setSubtitle(SubtitleTrack.no());
    }
  }

  /// Playback is genuinely up: disarm the watchdog, drop the spinner, and stop
  /// treating [PlayerStream.error] as fatal. Ignored if [generation] is stale.
  void _markStarted(int generation) {
    if (generation != _generation) return;
    if (!_started) unawaited(_afterStart(generation));
    _started = true;
    _watchdog?.cancel();
    if (mounted && _loading) setState(() => _loading = false);
  }

  /// Records a failure. Call inside setState — it only mutates fields.
  ///
  /// The message is REDACTED first. libmpv reports the URL it could not open,
  /// and for an object served by the local engine that URL carries the engine's
  /// own password in its userinfo — so the raw text puts a live credential on
  /// screen, where the first thing anybody does with a playback error is
  /// screenshot it and send it to us. That is exactly how this was found.
  /// [redactSensitive] is the same pass the diagnostics ring applies at ingest;
  /// it also replaces the user's name in a path, which costs nothing here and
  /// makes any screenshot of this card safe to share.
  void _fail(String message) {
    _watchdog?.cancel();
    final clean = redactSensitive(message).trim();
    final hint = playlistHintFor(
      url: widget.url,
      isNetworkStream: widget.isNetworkStream,
    );
    final body = clean.isEmpty
        ? 'Playback failed.'
        : previewFailure(clean).detail;
    _error = hint == null ? body : [body, hint].join('\n\n');
    _loading = false;
  }

  /// Cancels every subscription and disposes the player. Awaited by [_retry] so
  /// a second libmpv instance never overlaps the first.
  Future<void> _teardown() async {
    // Invalidate any in-flight first-frame callback from the player we're
    // about to drop.
    _generation++;
    _watchdog?.cancel();
    _watchdog = null;
    for (final sub in _pictureSubs) {
      unawaited(sub.cancel());
    }
    _pictureSubs = const [];
    await _errorSub?.cancel();
    await _bufferingSub?.cancel();
    await _playingSub?.cancel();
    _errorSub = null;
    _bufferingSub = null;
    _playingSub = null;
    final player = _player;
    _player = null;
    _controller = null;
    _tv?.dispose();
    _tv = null;
    try {
      await player?.dispose();
    } catch (_) {
      // Already disposed, or never fully constructed.
    }
  }

  /// Audio codecs this build failed to decode in the current file.
  final Set<String> _undecodableAudio = {};

  /// A decoder that cannot start for ONE audio track is not a reason to lose
  /// the film: switch to another audio track (or to none) and keep playing,
  /// and say so. Returns false when [message] is anything else, which stays a
  /// failure. See [fallbackAudioTrack].
  bool _recoverFromAudioDecoder(Player player, String message) {
    final codec = undecodableCodecIn(message);
    if (codec == null) return false;
    final next = fallbackAudioTrack(
      player.state.tracks.audio,
      codec,
      bad: _undecodableAudio,
    );
    if (next == null) return false;
    _undecodableAudio.add(codec);
    unawaited(player.setAudioTrack(next));
    final name = codecLabel(codec) ?? codec;
    final note = next.id == 'no'
        ? "This device can't play the $name sound in this file, so it plays "
              'without sound.'
        : "This device can't play the $name sound track, so another track "
              'was chosen. Pick one with the audio button.';
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(displayText(note))));
    return true;
  }

  bool? _reported;

  void _reportControls() {
    if (!mounted || widget.onControls == null) return;
    if (!tvPlayerEnabled || widget.audioOnly) return;
    final shown = _error != null || !_started || (_tv?.controlsVisible ?? true);
    if (shown == _reported) return;
    _reported = shown;
    // It can come from a build, and the host builds anew because of it.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) widget.onControls?.call(shown);
      })
      ..scheduleFrame();
  }

  Future<void> _retry() async {
    setState(() {
      _error = null;
      _loading = true;
      _started = false;
    });
    await _teardown();
    if (!mounted) return;
    await _start();
  }

  @override
  Widget build(BuildContext context) {
    // Toggling repeat mid-playback must take effect now, not on the next file.
    ref.listen<bool>(repeatPlaybackProvider, (_, repeat) {
      final player = _player;
      if (player != null) _applyRepeat(player, repeat);
    });
    _reportControls();
    final colors = AircloneTheme.of(context);
    if (_error != null) return _errorCard(colors, _error!);
    try {
      final body = widget.audioOnly ? _audio(colors) : _video(colors);
      final tv = _tv;
      // No controller yet means no player yet, and there is nothing for a
      // transport key to act on — so the spinner is left exactly as it was.
      if (tv == null) return body;
      return TvPlaybackKeys(controller: tv, child: body);
    } catch (e) {
      // Defensive: a render-time failure must not take the preview down.
      return _errorCard(colors, '$e');
    }
  }

  /// Black-backed video surface filling the available space, with a loading
  /// overlay until playback actually starts. The frame itself is
  /// [VideoSurfaceFrame], which owns the one layout rule that matters here.
  ///
  /// The control bars are media_kit's own (they adapt to touch vs desktop);
  /// they are re-declared here only to append the repeat button, which is why
  /// each list starts from the package default rather than being written out.
  Widget _video(AircloneColors colors) {
    final controller = _controller;
    return VideoSurfaceFrame(
      loading: _loading,
      surface: controller == null ? null : _surface(controller),
    );
  }

  /// media_kit's [Video] with the repeat button added to whichever control set
  /// it picks (touch or desktop). Both bars start from the package defaults —
  /// only the extra button is ours.
  Widget _surface(VideoController controller) {
    final repeat = ref.watch(repeatPlaybackProvider);
    void toggle() => ref.read(repeatPlaybackProvider.notifier).toggle();

    // A television gets OUR controls, and none of media_kit's theming below
    // applies to them: those themes exist to append a repeat button to
    // media_kit's own bars, and on a TV there are no such bars to append to.
    //
    // Both of media_kit's sets are unusable with a remote — the touch one has
    // no key handling and appears only from onTap, the desktop one reveals
    // itself on mouse hover — which is why this branch exists at all rather
    // than a themed variant of one of them.
    final tv = _tv;
    if (tvPlayerEnabled && tv != null) {
      return Video(
        controller: controller,
        controls: (_) => TvVideoControls(controller: tv),
        subtitleViewConfiguration: subtitleViewConfigurationFor(tv: true),
      );
    }

    final touch = _MaterialRepeatButton(repeat: repeat, onPressed: toggle);
    // The track pickers sit just before repeat in both bars. Each hides itself
    // when there is no choice to make, and on the web, where media_kit lists
    // no tracks at all (see track_picker.dart).
    final touchTracks = [
      if (tv != null)
        for (final kind in TrackKind.values)
          TrackPickerButton(controller: tv, kind: kind),
    ];
    final desktopTracks = [
      if (tv != null)
        for (final kind in TrackKind.values)
          TrackPickerButton(controller: tv, kind: kind, desktop: true),
    ];

    // Touch bar is [position, Spacer, fullscreen], so appending puts the
    // buttons to the right of fullscreen; the desktop bar gets them just before
    // the trailing fullscreen button instead (see [_withDesktopRepeat]).
    return MaterialDesktopVideoControlsTheme(
      normal: kDefaultMaterialDesktopVideoControlsThemeData.copyWith(
        bottomButtonBar: _withDesktopRepeat(
          kDefaultMaterialDesktopVideoControlsThemeData.bottomButtonBar,
          repeat,
          toggle,
          desktopTracks,
        ),
      ),
      fullscreen: kDefaultMaterialDesktopVideoControlsThemeDataFullscreen
          .copyWith(
            bottomButtonBar: _withDesktopRepeat(
              kDefaultMaterialDesktopVideoControlsThemeDataFullscreen
                  .bottomButtonBar,
              repeat,
              toggle,
              desktopTracks,
            ),
          ),
      child: MaterialVideoControlsTheme(
        normal: kDefaultMaterialVideoControlsThemeData.copyWith(
          bottomButtonBar: [
            ...kDefaultMaterialVideoControlsThemeData.bottomButtonBar,
            ...touchTracks,
            touch,
          ],
        ),
        fullscreen: kDefaultMaterialVideoControlsThemeDataFullscreen.copyWith(
          bottomButtonBar: [
            ...kDefaultMaterialVideoControlsThemeDataFullscreen.bottomButtonBar,
            ...touchTracks,
            touch,
          ],
        ),
        child: Video(
          controller: controller,
          controls: AdaptiveVideoControls,
          subtitleViewConfiguration: subtitleViewConfigurationFor(tv: false),
        ),
      ),
    );
  }

  /// The desktop bottom bar with [tracks] and a repeat button added before the
  /// trailing fullscreen button (identified by the [Spacer] that pushes it
  /// right). Falls back to appending, so a package update that drops the
  /// Spacer still gets usable buttons instead of a crash.
  List<Widget> _withDesktopRepeat(
    List<Widget> bar,
    bool repeat,
    VoidCallback onPressed,
    List<Widget> tracks,
  ) {
    final buttons = [
      ...tracks,
      _MaterialDesktopRepeatButton(repeat: repeat, onPressed: onPressed),
    ];
    final spacer = bar.indexWhere((w) => w is Spacer);
    if (spacer < 0) return [...bar, ...buttons];
    return [...bar.take(spacer), ...buttons, ...bar.skip(spacer)];
  }

  /// Centered audio card: art, previous/play/next, and a seek slider.
  ///
  /// A television takes [TvNowPlaying] instead — same actions, at a scale that
  /// can be read and aimed at from a sofa. See that file for why the card was
  /// not merely a smaller version of the right answer.
  Widget _audio(AircloneColors colors) {
    final player = _player;
    final tv = _tv;
    if (tvPlayerEnabled && tv != null && player != null) {
      return TvNowPlaying(
        controller: tv,
        title: widget.title,
        // Built here rather than inside the TV screen: repeat is a preference
        // that file has no business reading, and passing it keeps that screen
        // renderable in a test with no ProviderScope.
        trailing: _RepeatToggle(
          repeat: ref.watch(repeatPlaybackProvider),
          color: colors.textMuted,
          activeColor: colors.primary,
          onPressed: () => ref.read(repeatPlaybackProvider.notifier).toggle(),
          iconSize: 40,
          minTarget: 64,
        ),
      );
    }
    return Container(
      color: colors.surfaceSunken,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(Space.x6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceRaised,
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(color: colors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(Space.x6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: colors.surfaceSunken,
                    borderRadius: BorderRadius.circular(Radii.full),
                  ),
                  child: Icon(
                    Icons.music_note_rounded,
                    size: 48,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: Space.x5),
                if (player == null)
                  const _Spinner()
                else ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AudioSkipButton(
                        direction: SkipDirection.previous,
                        onPrevious: widget.onPrevious,
                        onNext: widget.onNext,
                      ),
                      _PlayPauseButton(player: player, colors: colors),
                      AudioSkipButton(
                        direction: SkipDirection.next,
                        onPrevious: widget.onPrevious,
                        onNext: widget.onNext,
                      ),
                      const SizedBox(width: Space.x3),
                      _RepeatToggle(
                        repeat: ref.watch(repeatPlaybackProvider),
                        color: colors.textMuted,
                        activeColor: colors.primary,
                        onPressed: () =>
                            ref.read(repeatPlaybackProvider.notifier).toggle(),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.x4),
                  _SeekBar(player: player, colors: colors),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Shared fallback when playback can't be set up, rendered, or sustained.
  /// Always actionable: Retry, plus the hand-off when the host offers one.
  Widget _errorCard(AircloneColors colors, String message) {
    return Container(
      color: colors.surfaceSunken,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(Space.x6),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 40,
              color: colors.textFaint,
            ),
            const SizedBox(height: Space.x3),
            Text(
              "Couldn't play this media",
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.text,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: Space.x2),
            Text(
              message,
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textMuted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: Space.x4),
            Wrap(
              spacing: Space.x2,
              runSpacing: Space.x2,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Try again'),
                ),
                if (widget.onOpenExternally != null)
                  FilledButton.icon(
                    onPressed: widget.onOpenExternally,
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(openExternallyLabel),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The icon + wording shared by every repeat control, so the three surfaces
/// (touch controls, desktop controls, audio card) can never drift apart.
IconData _repeatIcon(bool repeat) =>
    repeat ? Icons.repeat_one_rounded : Icons.repeat_rounded;
String _repeatTooltip(bool repeat) =>
    repeat ? 'Repeat is on — playing on a loop' : 'Repeat';

/// Repeat toggle for media_kit's TOUCH control bar. White like its siblings,
/// dimmed when off so the on-state reads at a glance on a video frame.
class _MaterialRepeatButton extends StatelessWidget {
  const _MaterialRepeatButton({required this.repeat, required this.onPressed});

  final bool repeat;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MaterialCustomButton(
    onPressed: onPressed,
    icon: Tooltip(
      message: _repeatTooltip(repeat),
      child: Icon(
        _repeatIcon(repeat),
        color: repeat
            ? const Color(0xFFFFFFFF)
            : const Color(0xFFFFFFFF).withValues(alpha: 0.60),
      ),
    ),
  );
}

/// Repeat toggle for media_kit's DESKTOP control bar.
class _MaterialDesktopRepeatButton extends StatelessWidget {
  const _MaterialDesktopRepeatButton({
    required this.repeat,
    required this.onPressed,
  });

  final bool repeat;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MaterialDesktopCustomButton(
    onPressed: onPressed,
    icon: Tooltip(
      message: _repeatTooltip(repeat),
      child: Icon(
        _repeatIcon(repeat),
        color: repeat
            ? const Color(0xFFFFFFFF)
            : const Color(0xFFFFFFFF).withValues(alpha: 0.60),
      ),
    ),
  );
}

/// Repeat toggle for the themed audio card (no video frame behind it, so it
/// uses the app's own muted/primary colours rather than white).
/// Which end of the pair a given [AudioSkipButton] is.
enum SkipDirection { previous, next }

/// One previous/next control on the audio card.
///
/// A television user reported that they could not move between songs: on a
/// remote there is no swipe and no click target, so an audio player with only
/// play/pause is a player you cannot get out of without leaving the screen.
///
/// It takes BOTH callbacks rather than just its own so it can tell two states
/// apart that a single nullable cannot:
///
/// * **both null** — the host passed no sibling list at all, so a skip control
///   would be permanently dead. Renders nothing, and the row keeps its old
///   shape for every caller that does not opt in.
/// * **one null** — a real list, at one of its ends. Renders DISABLED rather
///   than disappearing, because a control row that changes shape as you move
///   through an album is harder to aim at with a D-pad than one that stays put.
class AudioSkipButton extends StatelessWidget {
  const AudioSkipButton({
    super.key,
    required this.direction,
    required this.onPrevious,
    required this.onNext,
  });

  final SkipDirection direction;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// True when this player sits in a list at all.
  bool get inAList => onPrevious != null || onNext != null;

  @override
  Widget build(BuildContext context) {
    if (!inAList) return const SizedBox.shrink();
    final colors = AircloneTheme.of(context);
    final previous = direction == SkipDirection.previous;
    final onPressed = previous ? onPrevious : onNext;
    return Padding(
      padding: EdgeInsets.only(
        left: previous ? 0 : Space.x2,
        right: previous ? Space.x2 : 0,
      ),
      child: IconButton(
        onPressed: onPressed,
        tooltip: previous ? 'Previous' : 'Next',
        icon: Icon(
          previous ? Icons.skip_previous_rounded : Icons.skip_next_rounded,
          size: 28,
          color: onPressed == null ? colors.textFaint : colors.text,
        ),
      ),
    );
  }
}

class _RepeatToggle extends StatelessWidget {
  const _RepeatToggle({
    required this.repeat,
    required this.color,
    required this.activeColor,
    required this.onPressed,
    this.iconSize,
    this.minTarget,
  });

  final bool repeat;
  final Color color;
  final Color activeColor;
  final VoidCallback onPressed;

  /// Overridden by the television screen, where every other control in the row
  /// is a 40px glyph in a 64px target and a default-sized one beside them is
  /// both hard to see and hard to aim at.
  final double? iconSize;
  final double? minTarget;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: _repeatTooltip(repeat),
    color: repeat ? activeColor : color,
    iconSize: iconSize,
    constraints: minTarget == null
        ? null
        : BoxConstraints(minWidth: minTarget!, minHeight: minTarget!),
    icon: Icon(_repeatIcon(repeat)),
  );
}

/// The black frame a video plays in, with the loading spinner over it.
///
/// `StackFit.expand` is the whole point of this widget, and the reason it is a
/// widget rather than three lines inside [MediaPreviewBody]: it is the layout
/// rule a Google TV user's report came down to, and it needs a test that a
/// libmpv-backed body cannot host.
///
/// With the default loose fit a Stack takes the size of its largest
/// NON-positioned child, and while the spinner is up that child is the
/// spinner: 36 by 36. The `Positioned.fill` surface — media_kit's `Video`, and
/// the `Focus(autofocus: true)` its controls wrap it in — was laid out to those
/// 36 pixels at the centre of the screen and only grew to the full frame when
/// the first frame arrived. No phone user could see that: the surface is black
/// until that frame anyway. A television could. `TvFocusOverlay` measures the
/// focused widget when focus lands, which over a cloud stream is well inside
/// the loading window, so it ringed a 36-pixel box at dead centre — and kept
/// it there for the whole film, because a widget growing is not a focus change.
/// That ring is the *"small blue rectangle on the middle of the screen [that]
/// does not disappear when we watch any movie."*
///
/// The same collapse would have shrunk a PLAYING video to 36 pixels for the
/// length of any mid-film buffering stall, on every platform.
class VideoSurfaceFrame extends StatelessWidget {
  const VideoSurfaceFrame({
    super.key,
    required this.surface,
    required this.loading,
  });

  /// The video surface, or null before a player exists (the frame stays
  /// black and, while [loading], shows only the spinner).
  final Widget? surface;

  /// Whether to show the spinner over the surface.
  final bool loading;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF000000),
    child: Stack(
      fit: StackFit.expand,
      children: [
        ?surface,
        if (loading) const Center(child: _Spinner()),
      ],
    ),
  );
}

/// Loading indicator sized to read clearly on the black video backdrop.
class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 36,
    height: 36,
    child: CircularProgressIndicator(strokeWidth: 3),
  );
}

/// Round play/pause control bound to [Player.stream.playing].
class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({required this.player, required this.colors});

  final Player player;
  final AircloneColors colors;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: player.stream.playing,
      initialData: player.state.playing,
      builder: (context, snapshot) {
        final playing = snapshot.data ?? false;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: BorderRadius.circular(Radii.full),
          ),
          child: IconButton(
            iconSize: 32,
            color: colors.onPrimary,
            tooltip: playing ? 'Pause' : 'Play',
            icon: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
            onPressed: () {
              try {
                player.playOrPause();
              } catch (_) {
                // Ignore transient control errors.
              }
            },
          ),
        );
      },
    );
  }
}

/// Position/duration slider with elapsed/total labels.
class _SeekBar extends StatelessWidget {
  const _SeekBar({required this.player, required this.colors});

  final Player player;
  final AircloneColors colors;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: player.stream.duration,
      initialData: player.state.duration,
      builder: (context, durationSnap) {
        final duration = durationSnap.data ?? Duration.zero;
        return StreamBuilder<Duration>(
          stream: player.stream.position,
          initialData: player.state.position,
          builder: (context, positionSnap) {
            var position = positionSnap.data ?? Duration.zero;
            final totalMs = duration.inMilliseconds;
            // Clamp position into [0, duration] to keep the slider valid.
            if (totalMs <= 0) {
              position = Duration.zero;
            } else if (position > duration) {
              position = duration;
            }
            final maxValue = totalMs <= 0 ? 1.0 : totalMs.toDouble();
            final value = position.inMilliseconds
                .clamp(0, maxValue.toInt())
                .toDouble();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SliderTheme(
                  data: SliderThemeData(
                    activeTrackColor: colors.primary,
                    inactiveTrackColor: colors.surfaceSunken,
                    thumbColor: colors.primary,
                    overlayColor: colors.primary.withValues(alpha: 0.15),
                    trackHeight: 3,
                  ),
                  child: Slider(
                    value: value,
                    min: 0,
                    max: maxValue,
                    onChanged: totalMs <= 0
                        ? null
                        : (v) {
                            try {
                              player.seek(Duration(milliseconds: v.round()));
                            } catch (_) {
                              // Ignore seek failures.
                            }
                          },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        formatMediaClock(position),
                        style: TextStyle(color: colors.textMuted, fontSize: 12),
                      ),
                      Text(
                        formatMediaClock(duration),
                        style: TextStyle(color: colors.textFaint, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
