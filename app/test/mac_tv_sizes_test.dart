/// Every page of macOS Style on a television; see `support/tv_pages.dart`.
library;

import 'package:airclone/src/state/app_layout.dart';

import 'support/tv_pages.dart';

void main() => testTvPages(
  AppLayout.mac,
  thisFolder: 'This Folder',
  rows: 'as List',
  pictures: 'as Icons',
  info: 'Get Info',
);
