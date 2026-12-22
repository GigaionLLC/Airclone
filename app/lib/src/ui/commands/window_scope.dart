import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../home_screen.dart';

typedef WindowScope = ({BuildContext context, WidgetRef ref});

/// The whole window around [context], for work that can outlast the region it
/// was started in: a question on screen, a folder being checked, a transfer.
///
/// A pane, a bar or a whole layout can go away at any moment, by a click or a
/// smaller window. Work that holds the context of one of those is given up
/// there without a word, and its `ref` throws. The window stays for as long as
/// the app runs. Outside of [HomeScreen] it is what was passed in.
WindowScope windowOf(BuildContext context, WidgetRef ref) {
  final home = context.findAncestorStateOfType<ConsumerState<HomeScreen>>();
  return home == null
      ? (context: context, ref: ref)
      : (context: home.context, ref: home.ref);
}
