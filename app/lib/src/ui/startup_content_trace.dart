import 'dart:ui' show FramePhase, FrameTiming;

import 'package:airclone_rc/startup_trace.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';

bool _watching = false;
int? _contentAt;

/// For the widget that holds the files, when it builds them. Marks "content
/// frame" for the first frame that has Home or rows of the open folder in it. A
/// pane that is still empty does not count.
void traceStartupContent(WidgetRef ref) {
  if (!startupTracing || _watching) return;
  _watching = true;
  final content = ref.context as Element;
  void look(Duration _) {
    if (!content.mounted) {
      _watching = false;
    } else if (startupContentIn(
      content,
      ref.read(paneProvider(ref.read(activePaneProvider))),
    )) {
      _contentAt = startupNow();
      startupMark('content frame');
    } else {
      WidgetsBinding.instance.addPostFrameCallback(look);
    }
  }

  WidgetsBinding.instance.addPostFrameCallback(look);
}

/// Whether [content] shows Home, or a row of the folder that [pane] has open.
/// A folder without files counts once it is listed.
@visibleForTesting
bool startupContentIn(Element content, BrowserState pane) {
  final home = pane.remote == null;
  final names = [for (final f in pane.visibleEntries) f.name];
  if (!home && names.isEmpty) return !pane.loading && pane.error == null;
  // The end of a name can be on its own, or not shown at all.
  bool isRow(String text) =>
      text.length > 2 && names.any((n) => n.startsWith(text));
  var found = false;
  void visit(Element e) {
    if (found) return;
    if (e is RenderObjectElement) {
      if (e.renderObject case final RenderParagraph p
          when p.hasSize && !p.size.isEmpty) {
        found = home || isRow(p.text.toPlainText());
      }
    }
    if (!found) e.visitChildren(visit);
  }

  visit(content);
  return found;
}

/// How long the first frames took to build and to draw, and when the one with
/// the content was on the screen. With a software renderer the drawing can take
/// far longer than the building.
void traceStartupFrames() {
  if (!startupTracing) return;
  var number = 0;
  var shown = false;
  void report(List<FrameTiming> timings) {
    for (final t in timings) {
      number++;
      final drawn = t.timestampInMicroseconds(FramePhase.rasterFinish);
      if (number <= 20) {
        startupMark(
          'frame $number from ${t.timestampInMicroseconds(FramePhase.buildStart)} '
          'build ${t.buildDuration.inMilliseconds} ms '
          'raster ${t.rasterDuration.inMilliseconds} ms done at $drawn',
        );
      }
      // The mark was made while this frame, or one after it, was built.
      final built = t.timestampInMicroseconds(FramePhase.buildFinish);
      if (_contentAt case final at? when !shown && built >= at) {
        shown = true;
        startupMark('content shown', at: drawn);
      }
    }
    if (shown && number > 20) {
      WidgetsBinding.instance.removeTimingsCallback(report);
    }
  }

  WidgetsBinding.instance.addTimingsCallback(report);
}
