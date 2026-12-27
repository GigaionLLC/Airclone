import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the Web UI is serving pages right now: started from Settings, or
/// this process is the `--webui` host.
///
/// Its pages follow their own RC jobs, so the engine's finished-job expiry
/// sweep stays off while it is on.
final webUiOnProvider = StateProvider<bool>((_) => false);
