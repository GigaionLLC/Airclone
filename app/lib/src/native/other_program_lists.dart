/// The lists of servers that FileZilla, WinSCP and Cyberduck keep on this
/// computer. A browser build cannot read them; see `native_probes.dart`.
library;

export 'other_program_lists_io.dart'
    if (dart.library.js_interop) 'other_program_lists_web.dart';
