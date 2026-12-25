import 'package:flutter/material.dart';

import '../state/console/console_folder.dart';

/// The folder a console works in, in its title: `in photos-cloud:Trips/2026`.
///
/// Where that does not fit on one line the folders in the middle go first,
/// because the remote and the open folder say the most. Those two are never cut:
/// a longer name takes another line.
class ConsoleFolderName extends StatelessWidget {
  const ConsoleFolderName(this.folder, {super.key, this.style});

  /// Null when no folder is open.
  final ConsoleFolder? folder;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final at = folder;
    if (at == null) return Text('no folder is open', style: style);
    return Tooltip(
      message: at.address,
      excludeFromSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) => Text(
          _fitting(context, at, box.maxWidth),
          semanticsLabel: 'in ${at.address}',
          style: style,
        ),
      ),
    );
  }

  String _fitting(BuildContext context, ConsoleFolder at, double room) {
    final names = at.path.split('/').where((n) => n.isNotEmpty).toList();
    final root = ConsoleFolder(at.remote, '').address;
    var shown = 'in ${at.address}';
    for (var gone = 1; gone < names.length; gone++) {
      if (_width(context, shown) <= room) return shown;
      shown = 'in $root…/${names.skip(gone).join('/')}';
    }
    return shown;
  }

  double _width(BuildContext context, String text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}
