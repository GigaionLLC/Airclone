/// A browser opens no terminal, and nothing asks for one there.
library;

import '../state/open_terminal.dart';

TerminalSystem systemTerminal() =>
    throw UnsupportedError('A browser opens no terminal.');
