import 'package:airclone_rc/startup_trace.dart';
import 'package:flutter/widgets.dart';

bool _scheduled = false;

/// Record the first frame that built the browse surface.
void traceStartupContent() {
  if (!startupTracing || _scheduled) return;
  _scheduled = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    startupMark('content frame');
  });
}
