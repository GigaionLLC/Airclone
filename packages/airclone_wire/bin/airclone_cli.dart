import 'dart:io';

import 'package:airclone_wire/airclone_wire.dart';

Future<void> main(List<String> args) async {
  exitCode = await runAircloneCli(args);
}
