/// The limits of the bridge on their own, without the endpoint behind them.
///
/// Code that is also built for the browser imports this library: the full one
/// brings `dart:ffi` along, which does not compile there.
library;

export 'src/frames.dart' show BridgeLimits;
