import 'package:airclone_ipc/airclone_ipc.dart';

export 'package:airclone_ipc/airclone_ipc.dart'
    show BridgeConnection, BridgeListener;

typedef BridgeListen = Future<BridgeListener> Function();

/// Opens the one way in that this user of the computer has.
BridgeListen? get bridgeListen =>
    () async => BridgeEndpoint.forThisUser().listen();
