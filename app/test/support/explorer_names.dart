/// The parts of `ui/layout_kit` under the names the Explorer tests have always
/// used for them, so that those tests show the move changed nothing.
library;

import 'package:airclone/src/ui/layout_kit/address.dart';
import 'package:airclone/src/ui/layout_kit/back.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/facts.dart';
import 'package:airclone/src/ui/layout_kit/folder_failed.dart';
import 'package:airclone/src/ui/layout_kit/home_pick.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/layout_kit/places.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/layout_kit/service_name.dart';
import 'package:airclone/src/ui/layout_kit/storage.dart';
import 'package:airclone/src/ui/layout_kit/transfers.dart';

typedef ExplorerMenuEntry = KitMenuEntry;
typedef ExplorerMenuItem = KitMenuItem;
typedef ExplorerMenuSeparator = KitMenuSeparator;
typedef ExplorerMenuPanel = KitMenuPanel;
typedef ExplorerPlace = KitPlace;
typedef ExplorerPlaceKind = KitPlaceKind;
typedef ExplorerPlaceMenu = KitPlaceMenu;
typedef ExplorerPlaceDrop = KitPlaceDrop;
typedef ExplorerPlaceDropAreaState = KitPlaceDropAreaState;
typedef ExplorerDropMonitor = KitDropMonitor;
typedef ExplorerDropMonitorState = KitDropMonitorState;
typedef ExplorerRenameField = KitRenameField;
typedef ExplorerTransfer = KitTransfer;
typedef ExplorerTarget = TypedAddress;
typedef ExplorerTurns = KitTurns;
typedef ExplorerFloats = KitFloats;

const explorerCanDrop = canDropOn;
const explorerDropMoves = dropMoves;
const explorerFailureReason = folderFailureReason;
const explorerServiceName = serviceName;
const explorerSpaceFacts = spaceFacts;
const readExplorerAddress = readAddress;

final explorerNowProvider = transferClockProvider;
final explorerTransfersProvider = transfersProvider;
final explorerTransferSummaryProvider = transferSummaryProvider;
final explorerPcSelectedProvider = homeSelectedProvider;
final explorerPcPickedProvider = homePickedProvider;
