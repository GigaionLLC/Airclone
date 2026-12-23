/// Files with something to look at, for pictures of the macOS Style layout.
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mac_files.dart';

/// A drive as somebody might have it.
FilesClient pictureClient() => FilesClient()
  ..folders = {
    '': [
      for (final d in ['Documents', 'Music', 'Photos', 'Projects', 'Videos'])
        file(d, dir: true),
      file('Budget 2026.xlsx', size: 48200, time: '2026-12-20T09:12:00Z'),
      file('Invoice 9.pdf', size: 182000, time: '2026-11-02T14:30:00Z'),
      file('Invoice 10.pdf', size: 190400, time: '2026-12-01T08:05:00Z'),
      file('Notes from the meeting about the new office.docx', size: 32500),
      file('song.mp3', size: 5240000, time: '2025-06-14T20:00:00Z'),
      file('backup.zip', size: 128400000, time: '2026-10-28T03:00:00Z'),
    ],
    'Documents': [file('Documents/letter.txt')],
    'Music': [],
    'Videos': [file('Videos/clip.mp4', size: 91000000)],
    'Projects': [file('Projects/site', dir: true)],
    'Projects/site': [file('Projects/site/index.html')],
    'Photos': [
      file('Photos/2025', dir: true),
      file('Photos/2026', dir: true),
      file('Photos/readme.txt', size: 410),
    ],
    'Photos/2025': [file('Photos/2025/snow.jpg', size: 2900000)],
    'Photos/2026': [
      for (final (n, name) in [
        'beach.jpg',
        'dune.jpg',
        'garden.jpg',
        'harbor at dawn.jpg',
        'lake.jpg',
        'mountain.jpg',
        'old town.jpg',
        'train station.jpg',
      ].indexed)
        file(
          'Photos/2026/$name',
          size: 2100000 + 370000 * n,
          time: '2026-0${n + 1}-1${n}T12:20:00Z',
        ),
    ],
  };

/// Transfers of every kind.
class PictureJobs extends JobsController {
  @override
  List<Job> build() => [
    for (final (id, status, name, to, error) in [
      (1, JobStatus.success, 'Documents', 'box:Backup', null),
      (2, JobStatus.failed, 'clip.mp4', 'box:Videos', 'permission denied'),
      (3, JobStatus.running, 'backup.zip', 'work:Archive', null),
    ])
      Job(
        id: id,
        type: id.isEven ? JobType.move : JobType.copy,
        source: 'work:$name',
        dest: '$to/$name',
        status: status,
        bytes: 78 << 20,
        total: 122 << 20,
        speedBps: status == JobStatus.running ? 5.2e6 : 0,
        error: error,
        rcMethod: 'operations/copyfile',
        rcParams: const {},
      ),
  ];
}

/// Runs [body] where every image that is asked for is a landscape of our own.
Future<void> withPictures(WidgetTester t, Future<void> Function() body) async {
  final png = await t.runAsync(_landscape);
  final before = debugNetworkImageHttpClientProvider;
  debugNetworkImageHttpClientProvider = () => _Pictures(png!);
  // Shadows are black bars otherwise.
  debugDisableShadows = false;
  try {
    await body();
  } finally {
    debugDisableShadows = true;
    debugNetworkImageHttpClientProvider = before;
  }
}

/// Lets images arrive, whose decoding is not on the clock of a test.
Future<void> picturesArrive(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump(const Duration(milliseconds: 80));
  }
}

Future<Uint8List> _landscape() async {
  const size = ui.Size(600, 400);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas
    ..drawRect(
      ui.Offset.zero & size,
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset.zero,
          const ui.Offset(0, 300),
          const [ui.Color(0xFF5B8DD9), ui.Color(0xFFF6C48A)],
        ),
    )
    ..drawCircle(
      const ui.Offset(430, 210),
      36,
      ui.Paint()..color = const ui.Color(0xFFFFF1C9),
    )
    ..drawPath(
      ui.Path()
        ..moveTo(0, 290)
        ..quadraticBezierTo(170, 170, 330, 280)
        ..quadraticBezierTo(470, 220, 600, 300)
        ..lineTo(600, 400)
        ..lineTo(0, 400),
      ui.Paint()..color = const ui.Color(0xFF3F6B5C),
    );
  final image = await recorder.endRecording().toImage(600, 400);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

class _Pictures implements HttpClient, HttpClientRequest {
  _Pictures(this.png);
  final Uint8List png;

  @override
  bool autoUncompress = false;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => this;
  @override
  final HttpHeaders headers = _Headers();
  @override
  Future<HttpClientResponse> close({bool force = false}) async => _Picture(png);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Headers implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Picture extends Stream<List<int>> implements HttpClientResponse {
  _Picture(this.png);
  final Uint8List png;

  @override
  int get statusCode => HttpStatus.ok;
  @override
  int get contentLength => png.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(png).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
