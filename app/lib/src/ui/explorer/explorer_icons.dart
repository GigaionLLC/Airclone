import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';

import '../../rclone/models/remote.dart';
import '../../state/local_locations.dart';
import '../file_icon.dart';
import '../layout_kit/service_logo.dart';

/// Drawn art for a file or folder, at any size from 16 to 256. Says what kind
/// of file it is; a real picture of the content is the thumbnail's job.
class ExplorerFileIcon extends StatelessWidget {
  const ExplorerFileIcon({
    super.key,
    required RcloneFile this.file,
    required this.size,
  });

  /// A plain folder, for a row that has no listing entry.
  const ExplorerFileIcon.folder({super.key, required this.size}) : file = null;

  final RcloneFile? file;
  final double size;

  @override
  Widget build(BuildContext context) {
    final f = file;
    if (f == null) return _picture(size, const _ArtPainter(_Art.folder));
    final ext = _extensionOf(f.name);
    final kind = kindOf(f);
    final art = switch (kind) {
      FileKind.folder => _Art.folder,
      FileKind.image => _Art.image,
      FileKind.video => _Art.video,
      FileKind.audio => _Art.audio,
      FileKind.archive => _Art.archive,
      // Notes, though the app files them under code.
      FileKind.code when ext == 'md' => _Art.document,
      FileKind.code => _Art.code,
      FileKind.pdf || FileKind.document => _Art.document,
      FileKind.generic when _apps.contains(ext) => _Art.app,
      FileKind.generic => _Art.blank,
    };
    return _picture(
      size,
      _ArtPainter(
        art,
        label: ext,
        fontFamily: DefaultTextStyle.of(context).style.fontFamily,
        tint: switch (ext) {
          _ when art == _Art.code => const Color(0xFF6A5BD0),
          _ when kind == FileKind.pdf => const Color(0xFFD13B36),
          _ when _sheets.contains(ext) => const Color(0xFF1F8A52),
          'pptx' || 'ppt' => const Color(0xFFD0602A),
          'docx' || 'doc' || 'odt' => const Color(0xFF2B6CC4),
          _ => const Color(0xFF66727F),
        },
      ),
    );
  }

  static const _apps = {'exe', 'msi', 'msix', 'appimage', 'dmg', 'apk'};

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? '' : name.substring(dot + 1).toLowerCase();
  }
}

/// A folder with a picture in it: the whole [image], in front of the back of the
/// folder and standing in its front.
class FolderPicture extends StatelessWidget {
  const FolderPicture({super.key, required this.image});
  final Widget image;

  @override
  Widget build(BuildContext context) => Center(
    child: AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(
        painter: const _OpenFolderPainter(),
        // From 12 to 84 across and 28 to 73 down, on the 96 grid.
        child: FractionallySizedBox(
          widthFactor: 72 / 96,
          heightFactor: 45 / 96,
          alignment: const FractionalOffset(.5, 28 / 51),
          child: image,
        ),
      ),
    ),
  );
}

/// The folder of [_ArtPainter], open: only a strip of its front is left.
class _OpenFolderPainter extends CustomPainter {
  const _OpenFolderPainter();

  @override
  bool shouldRepaint(_OpenFolderPainter old) => false;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas
      ..save()
      ..scale(size.width / 96);
    _folderBack(canvas, 80);
    const front = Rect.fromLTRB(4, 73, 92, 84);
    canvas
      ..drawRRect(
        _rr(4, 73, 92, 84, 5),
        _down(front, _ArtPainter._front1, const Color(0xFFF3B63C)),
      )
      ..restore();
  }
}

/// The back of a big folder with its tab, down to [bottom].
void _folderBack(Canvas c, double bottom) => c.drawPath(
  Path()
    ..moveTo(4, 24)
    ..quadraticBezierTo(4, 16, 12, 16)
    ..lineTo(33, 16)
    ..quadraticBezierTo(37, 16, 40, 19)
    ..lineTo(45, 24)
    ..lineTo(84, 24)
    ..quadraticBezierTo(92, 24, 92, 32)
    ..lineTo(92, bottom)
    ..lineTo(4, bottom)
    ..close(),
  _down(
    Rect.fromLTRB(4, 16, 92, bottom),
    const Color(0xFFEDB040),
    const Color(0xFFCF8A1E),
  ),
);

/// Art for a place: a disk, one of the user's folders, or a remote.
class ExplorerPlaceIcon extends StatelessWidget {
  const ExplorerPlaceIcon({
    super.key,
    required this.remote,
    this.kind,
    required this.size,
  });

  final Remote remote;

  /// What a local place is. Null for a remote.
  final LocalKind? kind;
  final double size;

  static const _blue = Color(0xFF3B8FE0);
  static const _orange = Color(0xFFE08A2E);
  static const _grey = Color(0xFF7D8A97);

  @override
  Widget build(BuildContext context) {
    final (art, tint) = switch (kind) {
      LocalKind.home => (_Art.home, _blue),
      LocalKind.desktop => (_Art.desktop, _blue),
      LocalKind.documents => (_Art.document, const Color(0xFF3D7FB8)),
      LocalKind.downloads => (_Art.downloads, _blue),
      LocalKind.pictures => (_Art.image, _blue),
      LocalKind.videos => (_Art.video, _blue),
      LocalKind.music => (_Art.audio, _blue),
      LocalKind.drive || LocalKind.root => (_Art.drive, _blue),
      LocalKind.folder => (_Art.folder, _blue),
      LocalKind.device => (_Art.device, _blue),
      null when remote.isLocal || remote.type == 'local' => (
        _Art.folder,
        _blue,
      ),
      null when _servers.contains(remote.type) => (_Art.server, _grey),
      null when _buckets.contains(remote.type) => (_Art.cloud, _orange),
      null when _wrappers.contains(remote.type) => (_Art.cloud, _grey),
      null => (_Art.cloud, _blue),
    };
    final own = _picture(
      size,
      _ArtPainter(
        art,
        tint: tint,
        system: kind == LocalKind.root || remote.fs.toUpperCase() == 'C:/',
      ),
    );
    return kind == null ? ServiceLogo(remote, child: own) : own;
  }

  /// A machine someone runs, rather than a service.
  static const _servers = {'sftp', 'ftp', 'smb', 'webdav', 'http', 'hdfs'};

  /// Storage sold by the bucket.
  static const _buckets = {
    's3',
    'b2',
    'google cloud storage',
    'azureblob',
    'azurefiles',
    'swift',
    'oracleobjectstorage',
    'qingstor',
  };

  /// Remotes that show another remote's files.
  static const _wrappers = {
    'alias',
    'cache',
    'chunker',
    'combine',
    'compress',
    'crypt',
    'hasher',
    'union',
  };
}

const _sheets = {'xlsx', 'xls', 'ods', 'csv', 'gsheet'};

// The boundary keeps hover and selection repaints from redrawing the art.
Widget _picture(double size, CustomPainter painter) => RepaintBoundary(
  child: CustomPaint(size: Size.square(size), painter: painter),
);

enum _Art {
  folder,
  image,
  video,
  audio,
  archive,
  code,
  document,
  app,
  blank,
  drive,
  cloud,
  server,
  downloads,
  home,
  desktop,

  /// A phone or a tablet.
  device,
}

Paint _fill(Color c) => Paint()..color = c;

Paint _line(Color c, double width) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Paint _down(Rect r, Color a, Color b) => Paint()
  ..shader = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [a, b],
  ).createShader(r);

RRect _rr(double l, double t, double r, double b, double radius) =>
    RRect.fromLTRBR(l, t, r, b, Radius.circular(radius));

Color _shade(Color c, double by) =>
    Color.lerp(c, by < 0 ? Colors.black : Colors.white, by.abs())!;

class _ArtPainter extends CustomPainter {
  const _ArtPainter(
    this.art, {
    this.label = '',
    this.system = false,
    this.fontFamily,
    this.tint = const Color(0xFF66727F),
  });

  final _Art art;
  final String label;
  final bool system;
  final Color tint;

  /// For the extension written on a big document.
  final String? fontFamily;

  bool get _isSheet => _sheets.contains(label);

  static const _edge = Color(0xFF8C96A1);
  static const _paper = Color(0xFFFDFDFE);
  static const _ink = Color(0xFFB4BCC5);
  static const _front1 = Color(0xFFFFE08C);
  static const _front2 = Color(0xFFF7C04A);
  static const _back = Color(0xFFDD9C2B);

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.art != art ||
      old.label != label ||
      old.system != system ||
      old.tint != tint ||
      old.fontFamily != fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    // Two drawings: whole-pixel shapes on a 16 grid for small icons, and a
    // detailed one on a 96 grid.
    if (size.width < 28) {
      canvas.scale(size.width / 16);
      _small(canvas);
    } else {
      canvas.scale(size.width / 96);
      _large(canvas, size.width);
    }
    canvas.restore();
  }

  // ---- 16 grid ----

  void _small(Canvas c) {
    switch (art) {
      case _Art.folder:
        _smallFolder(c);
      case _Art.archive:
        _smallFolder(c);
        for (var y = 4.0; y < 14; y += 2) {
          c.drawRect(
            Rect.fromLTWH(y % 4 == 0 ? 10 : 11, y, 1, 1),
            _fill(const Color(0xFF6B4E10)),
          );
          c.drawRect(
            Rect.fromLTWH(y % 4 == 0 ? 11 : 10, y + 1, 1, 1),
            _fill(const Color(0xFF6B4E10)),
          );
        }
      case _Art.image:
        c.drawRRect(_rr(1, 2, 15, 14, 2), _fill(const Color(0xFF2F7CC7)));
        c.save();
        c.clipRRect(_rr(2, 3, 14, 13, 1));
        c.drawRect(
          const Rect.fromLTRB(2, 3, 14, 13),
          _fill(const Color(0xFFD3ECFC)),
        );
        c.drawCircle(const Offset(11, 6), 1.5, _fill(const Color(0xFFF5B63C)));
        c.drawPath(
          _poly(const [2, 11, 6, 6.5, 12, 13, 2, 13]),
          _fill(const Color(0xFF3F97D9)),
        );
        c.drawPath(
          _poly(const [7, 13, 11, 9, 14, 12, 14, 13]),
          _fill(const Color(0xFF2A6DB0)),
        );
        c.restore();
      case _Art.video:
        c.drawRRect(_rr(1, 2, 15, 14, 2), _fill(const Color(0xFF4A4392)));
        c.drawRRect(_rr(4, 3, 12, 13, .5), _fill(const Color(0xFF8E86E0)));
        for (var y = 4.0; y < 13; y += 3) {
          c.drawRect(Rect.fromLTWH(2, y, 1, 2), _fill(_paper));
          c.drawRect(Rect.fromLTWH(13, y, 1, 2), _fill(_paper));
        }
        c.drawPath(_poly(const [6.5, 5, 11, 8, 6.5, 11]), _fill(_paper));
      case _Art.audio:
        c.drawRRect(_rr(1, 1, 15, 15, 3), _fill(const Color(0xFFC94F7C)));
        final p = _fill(_paper);
        c.drawRect(const Rect.fromLTRB(6, 4, 7, 11), p);
        c.drawRect(const Rect.fromLTRB(11, 3, 12, 10), p);
        c.drawPath(_poly(const [6, 4, 12, 3, 12, 5, 6, 6]), p);
        c.drawOval(const Rect.fromLTRB(3.5, 9.5, 7, 12.5), p);
        c.drawOval(const Rect.fromLTRB(8.5, 8.5, 12, 11.5), p);
      case _Art.code:
        _smallPage(c);
        final p = _line(tint, 1.2);
        c.drawPath(_open(const [6.5, 7, 4.8, 9, 6.5, 11]), p);
        c.drawPath(_open(const [9.5, 7, 11.2, 9, 9.5, 11]), p);
      case _Art.document:
        _smallPage(c);
        if (_isSheet) {
          c.drawRect(const Rect.fromLTRB(5, 6, 11, 13), _fill(tint));
          for (final r in const [
            Rect.fromLTRB(6, 8, 8, 9),
            Rect.fromLTRB(9, 8, 10, 9),
            Rect.fromLTRB(6, 10, 8, 12),
            Rect.fromLTRB(9, 10, 10, 12),
          ]) {
            c.drawRect(r, _fill(_paper));
          }
        } else {
          c.drawRect(const Rect.fromLTRB(5, 4, 8, 5), _fill(_ink));
          c.drawRect(const Rect.fromLTRB(5, 6, 11, 7), _fill(_ink));
          c.drawRect(const Rect.fromLTRB(4, 9, 12, 13), _fill(tint));
          c.drawRect(
            const Rect.fromLTRB(5, 11, 9, 12),
            _fill(_paper.withValues(alpha: .85)),
          );
        }
      case _Art.blank:
        _smallPage(c);
      case _Art.app:
        c.drawRRect(_rr(1, 2, 15, 14, 1.5), _fill(_edge));
        c.drawRect(const Rect.fromLTRB(2, 5, 14, 13), _fill(_paper));
        c.drawRect(
          const Rect.fromLTRB(2, 3, 14, 5),
          _fill(const Color(0xFF3B8FE0)),
        );
        c.drawRect(
          const Rect.fromLTRB(4, 7, 7, 11),
          _fill(const Color(0xFF9CC7EE)),
        );
        c.drawRect(const Rect.fromLTRB(8, 7, 12, 8), _fill(_ink));
        c.drawRect(const Rect.fromLTRB(8, 9, 12, 10), _fill(_ink));
      case _Art.drive:
        c.drawRRect(_rr(1, 5, 15, 12, 1.5), _fill(const Color(0xFF7C858F)));
        c.drawRRect(_rr(2, 6, 14, 8, .5), _fill(const Color(0xFFDDE2E7)));
        c.drawRect(
          const Rect.fromLTRB(11, 9, 13, 10),
          _fill(const Color(0xFF6FE08A)),
        );
        if (system) {
          c.drawRect(
            const Rect.fromLTRB(3, 9, 6, 11),
            _fill(const Color(0xFF66B4F5)),
          );
        }
      case _Art.cloud:
        c.save();
        c.scale(1 / 6);
        c.drawPath(_cloud, _fill(tint));
        c.restore();
      case _Art.server:
        for (final y in const [2.0, 6.0, 10.0]) {
          c.drawRRect(_rr(2, y, 14, y + 3, 1), _fill(tint));
          c.drawRect(Rect.fromLTWH(4, y + 1, 1, 1), _fill(_paper));
          c.drawRect(
            Rect.fromLTWH(8, y + 1, 4, 1),
            _fill(_paper.withValues(alpha: .6)),
          );
        }
      case _Art.downloads:
        final p = _fill(const Color(0xFF1F9A6D));
        c.drawRect(const Rect.fromLTRB(7, 1, 9, 8), p);
        c.drawPath(_poly(const [3.5, 6, 12.5, 6, 8, 11]), p);
        c.drawRRect(_rr(2, 13, 14, 15, 1), p);
      case _Art.home:
        final p = _fill(tint);
        c.drawPath(
          _poly(const [8, 1, 15.5, 8, 13, 8, 13, 15, 3, 15, 3, 8, .5, 8]),
          p,
        );
        c.drawRRect(_rr(6, 9, 10, 15, .5), _fill(_paper));
      case _Art.desktop:
        c.drawRRect(_rr(1, 2, 15, 12, 1.5), _fill(tint));
        c.drawRect(
          const Rect.fromLTRB(2, 3, 14, 11),
          _fill(const Color(0xFFBFE0FA)),
        );
        c.drawRect(const Rect.fromLTRB(7, 12, 9, 14), _fill(_edge));
        c.drawRect(const Rect.fromLTRB(4, 14, 12, 15), _fill(_edge));
      case _Art.device:
        c.drawRRect(_rr(3, 1, 13, 15, 2), _fill(tint));
        c.drawRect(
          const Rect.fromLTRB(4, 3, 12, 12),
          _fill(const Color(0xFFBFE0FA)),
        );
        c.drawRect(const Rect.fromLTRB(7, 13, 9, 14), _fill(_paper));
    }
  }

  void _smallFolder(Canvas c) {
    c.drawRRect(_rr(1, 2, 7, 8, 1.5), _fill(_back));
    c.drawRRect(_rr(1, 4, 15, 13, 1.5), _fill(_back));
    c.drawRRect(
      _rr(1, 6, 15, 14, 1.5),
      _down(const Rect.fromLTRB(1, 6, 15, 14), _front1, _front2),
    );
  }

  void _smallPage(Canvas c) {
    c.drawPath(_page(3, 1, 13, 15, 3, 1), _fill(_edge));
    c.drawPath(_page(4, 2, 12, 14, 2.4, .2), _fill(_paper));
    c.drawPath(_poly(const [10, 1, 13, 4, 10, 4]), _fill(_edge));
  }

  // ---- 96 grid ----

  void _large(Canvas c, double px) {
    switch (art) {
      case _Art.folder:
        _folder(c);
      case _Art.archive:
        _folder(c);
        final r = const Rect.fromLTRB(60, 26, 72, 84);
        c.drawRect(r, _fill(const Color(0xFFB97D1C)));
        for (var i = 0; i < 9; i++) {
          c.drawRect(
            Rect.fromLTWH(i.isEven ? 61 : 66, 28 + i * 4.0, 5, 3),
            _fill(const Color(0xFFFFF0C4)),
          );
        }
        c.drawRRect(_rr(59, 62, 73, 78, 4), _fill(const Color(0xFF7A5A1C)));
        c.drawRRect(_rr(63, 69, 69, 75, 2), _fill(const Color(0xFFFFE08C)));
      case _Art.image:
        c.drawRRect(_rr(6, 14, 90, 82, 8), _fill(const Color(0xFF2F7CC7)));
        c.save();
        c.clipRRect(_rr(10, 18, 86, 78, 5));
        const r = Rect.fromLTRB(10, 18, 86, 78);
        c.drawRect(r, _down(r, const Color(0xFFBFE3FA), _paper));
        c.drawCircle(const Offset(66, 34), 8, _fill(const Color(0xFFF5B63C)));
        c.drawPath(
          _poly(const [10, 66, 34, 38, 72, 78, 10, 78]),
          _fill(const Color(0xFF4AA0E0)),
        );
        c.drawPath(
          _poly(const [40, 78, 64, 54, 86, 74, 86, 78]),
          _fill(const Color(0xFF2A6DB0)),
        );
        c.restore();
      case _Art.video:
        _film(c);
      case _Art.audio:
        const r = Rect.fromLTRB(10, 10, 86, 86);
        c.drawRRect(
          _rr(10, 10, 86, 86, 14),
          _down(r, const Color(0xFFE5749B), const Color(0xFFB53C6E)),
        );
        final p = _fill(_paper);
        c.drawPath(_poly(const [38, 30, 70, 24, 70, 34, 38, 40]), p);
        c.drawRect(const Rect.fromLTRB(38, 34, 43, 66), p);
        c.drawRect(const Rect.fromLTRB(65, 28, 70, 60), p);
        c.drawOval(const Rect.fromLTRB(25, 58, 43, 73), p);
        c.drawOval(const Rect.fromLTRB(52, 52, 70, 67), p);
      case _Art.code:
        _largePage(c);
        final p = _line(tint, 5);
        c.drawPath(_open(const [37, 38, 28, 48, 37, 58]), p);
        c.drawPath(_open(const [59, 38, 68, 48, 59, 58]), p);
        c.drawLine(const Offset(52, 35), const Offset(44, 61), p);
        c.drawLine(const Offset(28, 74), const Offset(56, 74), _line(_ink, 4));
      case _Art.document:
        _document(c, px);
      case _Art.blank:
        _largePage(c);
      case _Art.app:
        c.drawRRect(_rr(8, 14, 88, 82, 7), _fill(_edge));
        c.drawRRect(_rr(10, 16, 86, 80, 5), _fill(_paper));
        c.drawRRect(
          RRect.fromLTRBAndCorners(
            10,
            16,
            86,
            30,
            topLeft: const Radius.circular(5),
            topRight: const Radius.circular(5),
          ),
          _fill(const Color(0xFF3B8FE0)),
        );
        for (final x in const [64.0, 71.0, 78.0]) {
          c.drawCircle(Offset(x, 23), 2, _fill(_paper));
        }
        c.drawRRect(_rr(18, 40, 42, 64, 4), _fill(const Color(0xFF9CC7EE)));
        for (final y in const [43.0, 52.0, 61.0]) {
          c.drawLine(Offset(51, y), Offset(76, y), _line(_ink, 3.5));
        }
      case _Art.drive:
        c.drawPath(
          _poly(const [20, 30, 76, 30, 90, 50, 6, 50]),
          _down(
            const Rect.fromLTRB(6, 30, 90, 50),
            const Color(0xFFE9EDF1),
            const Color(0xFFC3CAD2),
          ),
        );
        c.drawRRect(
          _rr(6, 48, 90, 72, 5),
          _down(
            const Rect.fromLTRB(6, 48, 90, 72),
            const Color(0xFF98A2AD),
            const Color(0xFF727C87),
          ),
        );
        c.drawCircle(const Offset(78, 60), 3, _fill(const Color(0xFF6FE08A)));
        c.drawRRect(
          _rr(14, 57, 44, 63, 3),
          _fill(system ? const Color(0xFF66B4F5) : const Color(0xFF59636D)),
        );
      case _Art.cloud:
        c.drawPath(
          _cloud,
          _down(
            const Rect.fromLTRB(4, 18, 92, 80),
            _shade(tint, .35),
            _shade(tint, -.08),
          ),
        );
      case _Art.server:
        for (final y in const [14.0, 38.0, 62.0]) {
          c.drawRRect(
            _rr(14, y, 82, y + 20, 5),
            _down(
              Rect.fromLTRB(14, y, 82, y + 20),
              _shade(tint, .25),
              _shade(tint, -.1),
            ),
          );
          c.drawCircle(Offset(25, y + 10), 3, _fill(_paper));
          c.drawLine(
            Offset(48, y + 10),
            Offset(70, y + 10),
            _line(_paper.withValues(alpha: .6), 4),
          );
        }
      case _Art.downloads:
        final p = _down(
          const Rect.fromLTRB(12, 8, 84, 88),
          const Color(0xFF38BE8C),
          const Color(0xFF15835A),
        );
        c.drawRRect(_rr(41, 8, 55, 44, 3), p);
        c.drawPath(_poly(const [20, 38, 76, 38, 48, 68]), p);
        c.drawRRect(_rr(12, 78, 84, 88, 5), p);
      case _Art.home:
        final p = _down(
          const Rect.fromLTRB(6, 10, 90, 86),
          _shade(tint, .3),
          _shade(tint, -.08),
        );
        c.drawPath(
          _poly(const [48, 10, 92, 50, 80, 50, 80, 86, 16, 86, 16, 50, 4, 50]),
          p,
        );
        c.drawRRect(_rr(39, 56, 57, 86, 3), _fill(_paper));
      case _Art.desktop:
        const screen = Rect.fromLTRB(12, 20, 84, 62);
        c.drawRRect(_rr(6, 14, 90, 68, 6), _fill(_shade(tint, -.15)));
        c.drawRect(
          screen,
          _down(screen, const Color(0xFFD3ECFC), const Color(0xFF8CC5F2)),
        );
        c.drawRect(const Rect.fromLTRB(41, 68, 55, 80), _fill(_edge));
        c.drawRRect(_rr(26, 79, 70, 85, 3), _fill(_edge));
      case _Art.device:
        const screen = Rect.fromLTRB(26, 16, 70, 76);
        c.drawRRect(_rr(20, 6, 76, 90, 9), _fill(_shade(tint, -.15)));
        c.drawRect(
          screen,
          _down(screen, const Color(0xFFD3ECFC), const Color(0xFF8CC5F2)),
        );
        c.drawCircle(const Offset(48, 83), 3.5, _fill(_paper));
    }
  }

  void _folder(Canvas c) {
    _folderBack(c, 70);
    const top = 34.0;
    const front = Rect.fromLTRB(4, top, 92, 84);
    c.drawRRect(
      _rr(4, top, 92, 84, 7),
      _down(front, _front1, const Color(0xFFF3B63C)),
    );
    c.drawLine(
      const Offset(11, top + .8),
      const Offset(85, top + .8),
      _line(Colors.white.withValues(alpha: .7), 1.4),
    );
  }

  void _largePage(Canvas c) {
    final page = _page(17, 5, 79, 91, 20, 5);
    c.drawPath(page, _fill(_paper));
    c.drawPath(page, _line(_edge, 2));
    final fold = _poly(const [59, 5, 79, 25, 59, 25]);
    c.drawPath(fold, _fill(const Color(0xFFDFE4E9)));
    c.drawPath(fold, _line(_edge, 2));
  }

  void _document(Canvas c, double px) {
    _largePage(c);
    if (_isSheet) {
      final p = _line(_ink, 2);
      for (final y in const [34.0, 43.0, 52.0]) {
        c.drawLine(Offset(27, y), Offset(69, y), p);
      }
      for (final x in const [27.0, 41.0, 55.0, 69.0]) {
        c.drawLine(Offset(x, 34), Offset(x, 52), p);
      }
    } else {
      c.drawLine(const Offset(28, 22), const Offset(48, 22), _line(_ink, 4));
      for (final y in const [35.0, 46.0]) {
        c.drawLine(Offset(28, y), Offset(68, y), _line(_ink, 4));
      }
    }
    c.drawRRect(_rr(8, 58, 66, 80, 4), _fill(tint));
    if (label.isEmpty || px < 40) {
      c.drawLine(
        const Offset(18, 69),
        const Offset(44, 69),
        _line(_paper.withValues(alpha: .8), 4),
      );
      return;
    }
    final text = TextPainter(
      text: TextSpan(
        text: label.toUpperCase(),
        style: TextStyle(
          fontFamily: fontFamily,
          color: Colors.white,
          fontSize: 17,
          height: 1,
          fontWeight: FontWeight.w700,
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    final fit = math.min(1.0, 50 / text.width);
    c.save();
    c.translate(37, 69);
    c.scale(fit);
    text.paint(c, Offset(-text.width / 2, -text.height / 2));
    c.restore();
    text.dispose();
  }

  void _film(Canvas c) {
    const frame = Rect.fromLTRB(4, 18, 92, 78);
    c.drawRRect(
      RRect.fromRectAndRadius(frame, const Radius.circular(4)),
      _fill(const Color(0xFF23232B)),
    );
    const inner = Rect.fromLTRB(14, 21, 82, 75);
    c.drawRect(inner, _fill(const Color(0xFF8E86E0)));
    for (var y = 22.0; y < 74; y += 9) {
      c.drawRRect(_rr(7, y, 11, y + 5, 1), _fill(const Color(0xFFD9DCE3)));
      c.drawRRect(_rr(85, y, 89, y + 5, 1), _fill(const Color(0xFFD9DCE3)));
    }
    c.drawCircle(const Offset(48, 48), 13, _fill(const Color(0x99000000)));
    c.drawPath(_poly(const [44, 41, 55, 48, 44, 55]), _fill(Colors.white));
  }

  // ---- shapes ----

  static final Path _cloud = Path()
    ..moveTo(24, 78)
    ..cubicTo(11, 78, 3, 69, 3, 58)
    ..cubicTo(3, 47, 11, 39, 22, 38)
    ..cubicTo(25, 26, 35, 18, 48, 18)
    ..cubicTo(61, 18, 71, 26, 74, 38)
    ..cubicTo(85, 39, 93, 47, 93, 58)
    ..cubicTo(93, 69, 85, 78, 73, 78)
    ..close();

  static Path _open(List<double> xy) {
    final p = Path()..moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      p.lineTo(xy[i], xy[i + 1]);
    }
    return p;
  }

  static Path _poly(List<double> xy) => _open(xy)..close();

  /// A sheet with its top right corner cut for the fold.
  static Path _page(
    double l,
    double t,
    double r,
    double b,
    double fold,
    double radius,
  ) {
    final corner = Radius.circular(radius);
    return Path()
      ..moveTo(l + radius, t)
      ..lineTo(r - fold, t)
      ..lineTo(r, t + fold)
      ..lineTo(r, b - radius)
      ..arcToPoint(Offset(r - radius, b), radius: corner)
      ..lineTo(l + radius, b)
      ..arcToPoint(Offset(l, b - radius), radius: corner)
      ..lineTo(l, t + radius)
      ..arcToPoint(Offset(l + radius, t), radius: corner)
      ..close();
  }
}
