import 'package:flutter/material.dart';

import '../settings_screen.dart' show SettingsContent;
import '../theme/tokens.dart';

/// The settings on a page of their own, for a window too narrow for the dialog.
Future<void> showSettingsPage(
  BuildContext context, {
  required Color background,
  required Color bar,
  required Color text,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        // What is below has the title.
        backgroundColor: bar,
        foregroundColor: text,
        scrolledUnderElevation: 0,
      ),
      body: const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(Space.x4),
          child: SettingsContent(embedded: true),
        ),
      ),
    ),
  ),
);
