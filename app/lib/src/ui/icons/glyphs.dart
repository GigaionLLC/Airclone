import 'glyph_geometry.dart';

// Shapes that belong to a family, so that its members match.
const _ring = Ring(12, 12, 8.75);
const _folderPoints = <double>[
  3, 19.5, 3, 4.5, 9, 4.5, 12, 7.5, 21, 7.5, 21, 19.5, //
];
const _folder = Line.shape(_folderPoints, radius: 2);
const _page = Line.shape([5, 3, 14, 3, 19, 8, 19, 21, 5, 21], radius: 2);
const _fold = Line([13.5, 3, 13.5, 8.5, 19, 8.5], radius: 1.5);
const _cloudPoints = <double>[
  7, 18.5, 4.5, 18.5, 2.5, 16.6, 2.5, 14.25, 2.5, 12, 4.2, 10.25, 6.4, 10.1, //
  6.4, 7.2, 8.9, 5, 12, 5, 14.9, 5, 17.1, 6.8, 17.7, 9.4, //
  19.9, 9.6, 21.5, 11.5, 21.5, 13.9, 21.5, 16.5, 19.5, 18.5, 17, 18.5, //
];
const _cloud = Curve(_cloudPoints);
const _backSheet = Line([15, 3.5, 4.5, 3.5, 4.5, 16], radius: 2);
const _frontSheet = Box(8.5, 7.5, 19.5, 20.5);
const _board = Line([9, 5, 5, 5, 5, 21, 19, 21, 19, 5, 15, 5], radius: 2);
const _clip = Box(9, 3, 15, 7, 1.5);
const _window = Box(3, 4.5, 21, 19.5);
const _triangle = [12.0, 3.5, 21.5, 20.0, 2.5, 20.0];
const _binLid = Line([4, 6.5, 20, 6.5]);
const _binHandle = Line([9, 6.5, 9, 3.5, 15, 3.5, 15, 6.5], radius: 1.5);
const _binBody = Line([6, 6.5, 6, 20.5, 18, 20.5, 18, 6.5], radius: 2);
const _crateLid = Box(3, 4, 21, 8.5, 1);
const _crateBody = Line([4.5, 8.5, 4.5, 20, 19.5, 20, 19.5, 8.5], radius: 2);
const _dashes = [
  Line([4, 7.5, 4, 4, 7.5, 4], radius: 2),
  Line([16.5, 4, 20, 4, 20, 7.5], radius: 2),
  Line([20, 16.5, 20, 20, 16.5, 20], radius: 2),
  Line([7.5, 20, 4, 20, 4, 16.5], radius: 2),
  Line([10.75, 4, 13.25, 4]),
  Line([10.75, 20, 13.25, 20]),
  Line([4, 10.75, 4, 13.25]),
  Line([20, 10.75, 20, 13.25]),
];

/// Our own icons, each drawn once on a 24 grid for every size, style and
/// platform. Show one with `AppGlyph`.
enum Glyph {
  // ---- Arrows and small signs ----
  add([
    Line([12, 4.5, 12, 19.5]),
    Line([4.5, 12, 19.5, 12]),
  ]),
  close([
    Line([5.5, 5.5, 18.5, 18.5]),
    Line([18.5, 5.5, 5.5, 18.5]),
  ]),
  check([
    Line([4.5, 12.25, 9.5, 17.25, 19.5, 7.25]),
  ]),
  more([Dot(5.5, 12, 1.4), Dot(12, 12, 1.4), Dot(18.5, 12, 1.4)]),
  moreVertical([Dot(12, 5.5, 1.4), Dot(12, 12, 1.4), Dot(12, 18.5, 1.4)]),
  menu([
    Line([4, 6, 20, 6]),
    Line([4, 12, 20, 12]),
    Line([4, 18, 20, 18]),
  ]),
  chevronLeft([
    Line([15, 5, 8, 12, 15, 19]),
  ], mirrors: true),
  chevronRight([
    Line([9, 5, 16, 12, 9, 19]),
  ], mirrors: true),
  chevronUp([
    Line([5, 15, 12, 8, 19, 15]),
  ]),
  chevronDown([
    Line([5, 9, 12, 16, 19, 9]),
  ]),
  triangleRight([
    Line.shape([9, 6, 16, 12, 9, 18], radius: 1, fill: true),
  ], mirrors: true),
  triangleDown([
    Line.shape([6, 9, 18, 9, 12, 16], radius: 1, fill: true),
  ]),
  arrowLeft([
    Line([20, 12, 4, 12]),
    Line([10.75, 5.25, 4, 12, 10.75, 18.75]),
  ], mirrors: true),
  arrowRight([
    Line([4, 12, 20, 12]),
    Line([13.25, 5.25, 20, 12, 13.25, 18.75]),
  ], mirrors: true),
  arrowUp([
    Line([12, 20, 12, 4]),
    Line([5.25, 10.75, 12, 4, 18.75, 10.75]),
  ]),
  arrowDown([
    Line([12, 4, 12, 20]),
    Line([5.25, 13.25, 12, 20, 18.75, 13.25]),
  ]),

  // ---- Files and the clipboard ----
  cut([
    Ring(7, 17.5, 3),
    Ring(17, 17.5, 3),
    Line([8.7, 15, 16.75, 3.5]),
    Line([15.3, 15, 7.25, 3.5]),
  ]),
  copy([_backSheet], accent: [_frontSheet]),
  duplicate(
    [_backSheet, _frontSheet],
    accent: [
      Line([14, 11, 14, 17]),
      Line([11, 14, 17, 14]),
    ],
  ),
  findDuplicates(
    [_backSheet, _frontSheet],
    accent: [
      Line([11.5, 12.5, 16.5, 12.5]),
      Line([11.5, 15.5, 16.5, 15.5]),
    ],
  ),
  copyTo(
    [
      Line([
        15.5,
        7.5,
        15.5,
        3.5,
        4.5,
        3.5,
        4.5,
        20.5,
        15.5,
        20.5,
        15.5,
        16.5,
      ], radius: 2),
    ],
    accent: [
      Line([9, 12, 21, 12]),
      Line([17.25, 8.25, 21, 12, 17.25, 15.75]),
    ],
    mirrors: true,
  ),
  paste(
    [_board],
    accent: [
      _clip,
      Line([8.75, 12, 15.25, 12]),
      Line([8.75, 16, 13, 16]),
    ],
  ),
  pasteInto(
    [_board, _clip],
    accent: [
      Line([12, 10, 12, 17.5]),
      Line([9, 14.5, 12, 17.5, 15, 14.5]),
    ],
  ),
  tasks(
    [_board, _clip],
    accent: [
      Line([8.5, 13.75, 10.75, 16, 15.25, 11.5]),
    ],
  ),
  rename(
    [
      Line.shape([3, 4.5, 8, 4.5, 12, 8.5, 12, 19.5, 3, 19.5], radius: 2),
      Line([6, 15, 9, 15]),
    ],
    accent: [
      Line([18, 3.5, 18, 20.5]),
      Line([15.5, 3.5, 20.5, 3.5]),
      Line([15.5, 20.5, 20.5, 20.5]),
    ],
    mirrors: true,
  ),
  edit([
    Line.shape([
      3.5,
      20.5,
      4.75,
      15.25,
      15.75,
      4.25,
      19.75,
      8.25,
      8.75,
      19.25,
    ], radius: 1.2),
    Line([12.75, 7.25, 16.75, 11.25]),
  ]),
  delete([
    _binLid,
    _binHandle,
    _binBody,
    Line([10, 10.5, 10, 16.5]),
    Line([14, 10.5, 14, 16.5]),
  ]),
  emptyTrash(
    [_binLid, _binHandle, _binBody],
    accent: [
      Line([9.25, 10.75, 12, 13.5, 14.75, 16.25]),
      Line([14.75, 10.75, 12, 13.5, 9.25, 16.25]),
    ],
  ),
  share([
    Ring(6, 12, 2.75),
    Ring(17.5, 5.75, 2.75),
    Ring(17.5, 18.25, 2.75),
    Line([8.4, 10.7, 15.1, 7.05]),
    Line([8.4, 13.3, 15.1, 16.95]),
  ], mirrors: true),
  link([
    Line([
      11,
      13.5,
      15,
      13.5,
      15,
      4.5,
      2.5,
      4.5,
      2.5,
      13.5,
      6.75,
      13.5,
    ], radius: 5),
    Line([
      13,
      10.5,
      9,
      10.5,
      9,
      19.5,
      21.5,
      19.5,
      21.5,
      10.5,
      17.25,
      10.5,
    ], radius: 5),
  ]),
  checksum([
    Line([9.5, 4, 7.5, 20]),
    Line([16.5, 4, 14.5, 20]),
    Line([4.5, 9, 20, 9]),
    Line([4, 15, 19.5, 15]),
  ]),
  openExternal(
    [
      Line([11, 5, 4.5, 5, 4.5, 19.5, 19, 19.5, 19, 13], radius: 2),
    ],
    accent: [
      Line([11, 13, 20, 4]),
      Line([14, 4, 20, 4, 20, 10]),
    ],
    mirrors: true,
  ),
  openWith(
    [
      Box(3.5, 3.5, 9.5, 9.5, 1.5),
      Box(3.5, 14.5, 9.5, 20.5, 1.5),
      Box(14.5, 14.5, 20.5, 20.5, 1.5),
    ],
    accent: [
      Line([13.5, 10.5, 20.5, 3.5]),
      Line([15.25, 3.5, 20.5, 3.5, 20.5, 8.75]),
    ],
    mirrors: true,
  ),

  // ---- Selecting ----
  select(
    [Box(4, 4, 20, 20, 3)],
    accent: [
      Line([7.75, 12.25, 10.75, 15.25, 16.25, 9.75]),
    ],
  ),
  selectAll(_dashes, accent: [Box(9, 9, 15, 15, .5, true)]),
  selectNone(_dashes),
  invertSelection(
    [Box(4, 4, 20, 20, 2)],
    accent: [
      Line.shape([16.5, 8, 16.5, 16.5, 8, 16.5], radius: .5, fill: true),
    ],
  ),

  // ---- Looking and finding ----
  preview(
    [
      Curve([
        3,
        12,
        5.25,
        7.75,
        8.5,
        5.5,
        12,
        5.5,
        15.5,
        5.5,
        18.75,
        7.75,
        21,
        12,
        18.75,
        16.25,
        15.5,
        18.5,
        12,
        18.5,
        8.5,
        18.5,
        5.25,
        16.25,
        3,
        12,
      ]),
    ],
    accent: [Ring(12, 12, 3)],
  ),
  search([
    Ring(10.5, 10.5, 6.75),
    Line([15.4, 15.4, 20.5, 20.5]),
  ]),
  zoomIn([
    Ring(10.5, 10.5, 6.75),
    Line([15.4, 15.4, 20.5, 20.5]),
    Line([10.5, 7.5, 10.5, 13.5]),
    Line([7.5, 10.5, 13.5, 10.5]),
  ]),
  zoomOut([
    Ring(10.5, 10.5, 6.75),
    Line([15.4, 15.4, 20.5, 20.5]),
    Line([7.5, 10.5, 13.5, 10.5]),
  ]),
  filter([
    Line([3.5, 6.5, 20.5, 6.5]),
    Line([6.75, 12, 17.25, 12]),
    Line([10, 17.5, 14, 17.5]),
  ]),

  /// A closed eye, for what is not shown.
  hidden([
    Curve([
      3,
      7.25,
      5.5,
      11,
      8.5,
      12.75,
      12,
      12.75,
      15.5,
      12.75,
      18.5,
      11,
      21,
      7.25, //
    ]),
    Line([12, 12.75, 12, 16.75]),
    Line([6.75, 11.5, 4.75, 14.5]),
    Line([17.25, 11.5, 19.25, 14.5]),
  ]),
  searchFolder(
    [_folder],
    accent: [
      Ring(16, 15.5, 3.75),
      Line([18.75, 18.25, 21.5, 21]),
    ],
    cleared: [
      Line.shape([10, 9.5, 24, 9.5, 24, 24, 10, 24], radius: 0),
    ],
  ),
  info([
    _ring,
    Dot(12, 7.5, 1.1),
    Line([10, 11.25, 12, 11.25, 12, 16.5]),
    Line([10, 16.5, 14, 16.5]),
  ]),
  target(
    [
      Ring(12, 12, 6.5),
      Line([12, 2.5, 12, 7.5]),
      Line([12, 16.5, 12, 21.5]),
      Line([2.5, 12, 7.5, 12]),
      Line([16.5, 12, 21.5, 12]),
    ],
    accent: [Dot(12, 12, 1.2)],
  ),
  pin([
    Line.shape([9, 3.5, 15, 3.5, 15, 9, 18, 14, 6, 14, 9, 9], radius: 1),
    Line([12, 14, 12, 21]),
  ]),
  unpin(
    [
      Line.shape([9, 3.5, 15, 3.5, 15, 9, 18, 14, 6, 14, 9, 9], radius: 1),
      Line([12, 14, 12, 21]),
    ],
    accent: [
      Line([3.5, 3.5, 20.5, 20.5]),
    ],
    cleared: [
      Line.shape([
        1.5, 4.5, 4.5, 1.5, 22.5, 19.5, 19.5, 22.5, //
      ], radius: 0),
    ],
  ),
  favorite([
    Line.shape([
      12,
      3,
      14.5,
      9.25,
      21.25,
      9.25,
      16,
      13.5,
      18,
      20.25,
      12,
      16.25,
      6,
      20.25,
      8,
      13.5,
      2.75,
      9.25,
      9.5,
      9.25,
    ], radius: 1),
  ]),

  // ---- Folders ----
  folder([_folder]),
  folderFilled([Line.shape(_folderPoints, radius: 2, fill: true)]),
  folderOpen([
    Line([3, 18, 3, 4.5, 8.5, 4.5, 11.5, 7.5, 18, 7.5, 18, 11], radius: 2),
    Line.shape([6.5, 11, 21.75, 11, 18.5, 19.5, 3, 19.5], radius: 1.5),
  ]),
  newFolder(
    [_folder],
    accent: [
      Line([12, 10.25, 12, 16.75]),
      Line([8.75, 13.5, 15.25, 13.5]),
    ],
  ),
  moveTo(
    [_folder],
    accent: [
      Line([7.5, 13.5, 16.5, 13.5]),
      Line([13.5, 10.5, 16.5, 13.5, 13.5, 16.5]),
    ],
    mirrors: true,
  ),
  moveToLeft(
    [_folder],
    accent: [
      Line([16.5, 13.5, 7.5, 13.5]),
      Line([10.5, 10.5, 7.5, 13.5, 10.5, 16.5]),
    ],
    mirrors: true,
  ),
  moveUp(
    [_folder],
    accent: [
      Line([8, 10, 16, 10]),
      Line([12, 17.5, 12, 13]),
      Line([9, 15.75, 12, 12.75, 15, 15.75]),
    ],
  ),
  moveDown(
    [_folder],
    accent: [
      Line([8, 17, 16, 17]),
      Line([12, 9.5, 12, 14]),
      Line([9, 11.25, 12, 14.25, 15, 11.25]),
    ],
  ),
  showInFolder(
    [_folder],
    accent: [
      Line([12, 16.75, 12, 10.25]),
      Line([9, 13.25, 12, 10.25, 15, 13.25]),
    ],
  ),
  folderBlocked(
    [_folder],
    accent: [
      Line([9.25, 10.75, 12, 13.5, 14.75, 16.25]),
      Line([14.75, 10.75, 12, 13.5, 9.25, 16.25]),
    ],
  ),
  folderSync(
    [_folder],
    accent: [
      Line([9, 16.25, 9, 10.75]),
      Line([7, 12.75, 9, 10.75, 11, 12.75]),
      Line([15, 10.75, 15, 16.25]),
      Line([13, 14.25, 15, 16.25, 17, 14.25]),
    ],
  ),
  compress(
    [_crateLid, _crateBody],
    accent: [
      Line([12, 11.5, 12, 17]),
      Line([9.25, 14.25, 14.75, 14.25]),
    ],
  ),

  // ---- Kinds of files ----
  file([_page, _fold]),
  document(
    [_page, _fold],
    accent: [
      Line([8.5, 13, 15.5, 13]),
      Line([8.5, 17, 13, 17]),
    ],
  ),
  unknownFile(
    [_page],
    accent: [
      Arc(12, 10, 2.5, 180, 225),
      Line([13.77, 11.77, 12, 13.25, 12, 14.25]),
      Dot(12, 17.5),
    ],
  ),
  image(
    [_window],
    accent: [
      Dot(7.75, 8.5, 1.2),
      Line([5, 17, 9.5, 12.5, 12, 15, 14.75, 12.25, 19.5, 17]),
    ],
  ),
  photos(
    [
      Line([18, 3.5, 3.5, 3.5, 3.5, 15.5], radius: 2),
      Box(6.5, 7, 21, 20),
    ],
    accent: [
      Dot(10.5, 10.75, .8),
      Line([10.5, 17, 14.5, 13, 18.5, 17]),
    ],
  ),
  video(
    [Box(3, 5, 21, 19)],
    accent: [
      Line.shape([10, 9, 15, 12, 10, 15], radius: .5, fill: true),
    ],
  ),
  audio([
    Ring(6.75, 17.5, 3),
    Ring(17, 15.5, 3),
    Line([9.75, 17.5, 9.75, 6, 20, 3.75, 20, 15.5], radius: 1),
  ]),
  archive(
    [_crateLid, _crateBody],
    accent: [
      Line([9.5, 12.5, 14.5, 12.5]),
    ],
  ),
  extractHere(
    [
      _crateLid,
      Line([4.5, 8.5, 4.5, 18.5, 8, 18.5], radius: 2),
      Line([19.5, 8.5, 19.5, 18.5, 16, 18.5], radius: 2),
    ],
    accent: [
      Line([12, 11.5, 12, 21.5]),
      Line([8.25, 17.75, 12, 21.5, 15.75, 17.75]),
    ],
  ),
  extractTo(
    [
      _crateLid,
      Line([4.5, 8.5, 4.5, 20, 11, 20], radius: 2),
      Line([19.5, 8.5, 19.5, 10.5]),
    ],
    accent: [
      Line([9.5, 15, 21, 15]),
      Line([17.25, 11.25, 21, 15, 17.25, 18.75]),
    ],
    mirrors: true,
  ),
  listArchive(
    [_crateLid, _crateBody],
    accent: [
      Dot(8.25, 12.25, 1.1),
      Line([11.25, 12.25, 16, 12.25]),
      Dot(8.25, 16.25, 1.1),
      Line([11.25, 16.25, 16, 16.25]),
    ],
  ),
  code(
    [
      Line([8, 6.5, 2.5, 12, 8, 17.5]),
      Line([16, 6.5, 21.5, 12, 16, 17.5]),
    ],
    accent: [
      Line([13.75, 4.5, 10.25, 19.5]),
    ],
  ),
  app(
    [
      _window,
      Line([3, 9, 21, 9]),
    ],
    accent: [
      Line([6.5, 13, 6.5, 16, 11, 16, 11, 13], radius: .5, closed: true),
      Line([14, 13, 17.5, 13]),
      Line([14, 16, 17.5, 16]),
    ],
  ),

  // ---- Places ----
  home(
    [
      Line([2.75, 12.25, 12, 3, 21.25, 12.25], radius: 1),
      Line([5.5, 9.5, 5.5, 20.5, 9.5, 20.5], radius: 2),
      Line([18.5, 9.5, 18.5, 20.5, 14.5, 20.5], radius: 2),
    ],
    accent: [
      Line([9.5, 20.5, 9.5, 14, 14.5, 14, 14.5, 20.5], radius: 1),
    ],
  ),
  computer([
    Box(3, 4, 21, 16),
    Line([12, 16, 12, 20.5]),
    Line([8, 20.5, 16, 20.5]),
  ]),
  desktop(
    [_window],
    accent: [Dot(7.25, 8.75, 1.25), Dot(7.25, 14.5, 1.25), Dot(13, 8.75, 1.25)],
  ),
  drive(
    [Box(3, 7, 21, 17, 2.5)],
    accent: [
      Line([6.5, 12, 11.5, 12]),
      Dot(17, 12, 1.2),
    ],
  ),
  mount(
    [Box(3, 13, 21, 20.5), Dot(17.25, 16.75, 1.1)],
    accent: [
      Line([12, 3, 12, 9.75]),
      Line([8.75, 6.5, 12, 9.75, 15.25, 6.5]),
    ],
  ),
  removableDrive(
    [
      Box(5.5, 9.5, 18.5, 21.5, 2.5),
      Line([8, 9.5, 8, 2.5, 16, 2.5, 16, 9.5], radius: .75),
    ],
    accent: [
      Dot(10.5, 6, .7),
      Dot(13.5, 6, .7),
      Line([10, 17.5, 14, 17.5]),
    ],
  ),
  eject([
    Line.shape([12, 5, 20.5, 13.5, 3.5, 13.5], radius: 1.5),
    Line([4, 18.5, 20, 18.5]),
  ]),
  server(
    [Box(4, 4, 20, 10.5), Box(4, 13.5, 20, 20)],
    accent: [
      Dot(7.75, 7.25),
      Dot(7.75, 16.75),
      Line([12, 7.25, 16.5, 7.25]),
      Line([12, 16.75, 16.5, 16.75]),
    ],
  ),
  network([
    Box(8.5, 3, 15.5, 8.5, 1.5),
    Box(2.5, 15.5, 9, 21, 1.5),
    Box(15, 15.5, 21.5, 21, 1.5),
    Line([5.75, 15.5, 5.75, 12, 18.25, 12, 18.25, 15.5], radius: 1),
    Line([12, 8.5, 12, 12]),
  ]),
  phone(
    [Box(6.5, 2.5, 17.5, 21.5, 2.5)],
    accent: [
      Line([10.5, 18, 13.5, 18]),
    ],
  ),
  globe([
    _ring,
    Oval(8, 3.25, 16, 20.75),
    Line([3.25, 12, 20.75, 12]),
  ]),

  // ---- Clouds ----
  cloud([_cloud]),
  cloudFilled([Curve(_cloudPoints, fill: true)]),
  addRemote(
    [_cloud],
    accent: [
      Line([12, 9.5, 12, 15.5]),
      Line([9, 12.5, 15, 12.5]),
    ],
  ),
  cloudUpload(
    [_cloud],
    accent: [
      Line([12, 15.75, 12, 9.25]),
      Line([9, 12.25, 12, 9.25, 15, 12.25]),
    ],
  ),
  cloudDownload(
    [_cloud],
    accent: [
      Line([12, 9.25, 12, 15.75]),
      Line([9, 12.75, 12, 15.75, 15, 12.75]),
    ],
  ),
  cloudOff(
    [_cloud],
    accent: [
      Line([9.25, 9.75, 12, 12.5, 14.75, 15.25]),
      Line([14.75, 9.75, 12, 12.5, 9.25, 15.25]),
    ],
  ),
  cloudSync(
    [_cloud],
    accent: [
      Line([9, 16, 9, 11]),
      Line([7, 13, 9, 11, 11, 13]),
      Line([15, 11, 15, 16]),
      Line([13, 14, 15, 16, 17, 14]),
    ],
  ),
  backup(
    [
      Line([8.5, 3, 15.5, 3]),
      Line([6, 6.25, 18, 6.25]),
      Box(3.5, 9.5, 20.5, 21),
    ],
    accent: [
      Line([12, 18, 12, 12.5]),
      Line([9.5, 15, 12, 12.5, 14.5, 15]),
    ],
  ),

  // ---- Remotes and the app ----
  settings(
    [
      Line.shape([
        9.46, 5.37, 9.68, 2.69, 14.32, 2.69, 14.54, 5.37, //
        16.47, 6.48, 18.91, 5.33, 21.23, 9.35, 19.01, 10.89, //
        19.01, 13.11, 21.23, 14.65, 18.91, 18.67, 16.47, 17.52, //
        14.54, 18.63, 14.32, 21.31, 9.68, 21.31, 9.46, 18.63, //
        7.53, 17.52, 5.09, 18.67, 2.77, 14.65, 4.99, 13.11, //
        4.99, 10.89, 2.77, 9.35, 5.09, 5.33, 7.53, 6.48,
      ], radius: 1),
    ],
    accent: [Ring(12, 12, 3)],
  ),
  options(
    [
      Line([3.5, 7, 12.5, 7]),
      Line([18.5, 7, 20.5, 7]),
      Line([3.5, 17, 5.5, 17]),
      Line([11.5, 17, 20.5, 17]),
    ],
    accent: [Ring(15.5, 7, 3), Ring(8.5, 17, 3)],
  ),
  testConnection([
    Line([9, 3, 9, 7.5]),
    Line([15, 3, 15, 7.5]),
    Line([4.5, 7.5, 19.5, 7.5]),
    Line([6.5, 7.5, 6.5, 16.5, 17.5, 16.5, 17.5, 7.5], round: true),
    Line([12, 16.5, 12, 21]),
  ]),
  bolt([
    Line.shape([
      13.5,
      2.75,
      5,
      13.75,
      11.25,
      13.75,
      10.5,
      21.25,
      19,
      10.25,
      12.75,
      10.25,
    ]),
  ]),
  signIn([
    Ring(7.75, 16.25, 4.25),
    Line([10.75, 13.25, 20, 4]),
    Line([14.25, 9.75, 17, 12.5]),
    Line([17.75, 6.25, 20.5, 9]),
  ]),
  encrypt(
    [
      Box(4.5, 10.5, 19.5, 20.5),
      Line([8, 10.5, 8, 3.5, 16, 3.5, 16, 10.5], round: true),
    ],
    accent: [Dot(12, 15.5, 1.3)],
  ),
  removeCircle([
    _ring,
    Line([7.75, 12, 16.25, 12]),
  ]),
  addCircle([
    _ring,
    Line([12, 7.75, 12, 16.25]),
    Line([7.75, 12, 16.25, 12]),
  ]),
  console(
    [_window],
    accent: [
      Line([6.75, 9, 10, 12, 6.75, 15]),
      Line([12.5, 15, 17, 15]),
    ],
  ),
  keyboard(
    [Box(2.5, 5.5, 21.5, 18.5)],
    accent: [
      Dot(6, 9.5, .7),
      Dot(9, 9.5, .7),
      Dot(12, 9.5, .7),
      Dot(15, 9.5, .7),
      Dot(18, 9.5, .7),
      Dot(6, 14.5, .7),
      Line([9, 14.5, 15, 14.5]),
      Dot(18, 14.5, .7),
    ],
  ),
  palette(
    [
      Line([3.5, 5, 20.5, 5]),
      Line([3.5, 11, 8.5, 11]),
      Line([3.5, 17, 8.5, 17]),
    ],
    accent: [
      Ring(15, 13.5, 4),
      Line([17.9, 16.4, 21.5, 20]),
    ],
  ),
  serve(
    [Box(3.5, 14.5, 20.5, 21), Dot(16.75, 17.75, 1.1)],
    accent: [
      Dot(12, 11.25, 1.1),
      Arc(12, 11.25, 4.5, 220, 100),
      Arc(12, 11.25, 8.5, 220, 100),
    ],
  ),
  stream([
    Dot(12, 12, 1.25),
    Arc(12, 12, 4.75, -50, 100),
    Arc(12, 12, 4.75, 130, 100),
    Arc(12, 12, 8.75, -50, 100),
    Arc(12, 12, 8.75, 130, 100),
  ]),
  bandwidth(
    [Arc(12, 13.25, 9, 145, 250)],
    accent: [
      Line([12, 13.25, 16.5, 8.75]),
      Dot(12, 13.25, 1.5),
    ],
  ),
  cleanUp([
    Line([12, 2.5, 12, 9.5]),
    Line.shape([8.5, 9.5, 15.5, 9.5, 19, 21, 5, 21], radius: 1),
    Line([9.75, 17, 9.75, 21]),
    Line([14.25, 17, 14.25, 21]),
  ]),

  // ---- Transfers ----
  download(
    [
      Line([4.5, 20, 19.5, 20]),
    ],
    accent: [
      Line([12, 3.5, 12, 15.5]),
      Line([6.25, 9.75, 12, 15.5, 17.75, 9.75]),
    ],
  ),
  upload(
    [
      Line([4.5, 20, 19.5, 20]),
    ],
    accent: [
      Line([12, 15.5, 12, 3.5]),
      Line([6.25, 9.25, 12, 3.5, 17.75, 9.25]),
    ],
  ),
  undo([
    Line([9, 4.5, 4.5, 9, 9, 13.5]),
    Line([4.5, 9, 14.5, 9, 19, 12, 19, 16, 14.5, 19.5, 10, 19.5]),
  ]),
  refresh([
    Arc(12, 12, 8.08, 25, 313.2),
    Line([19.5, 3.5, 19.5, 9, 14, 9]),
  ]),
  sync(
    [
      Arc(12, 12, 8.08, 190, 148.2),
      Line([19.5, 4, 19.5, 9, 14.5, 9]),
    ],
    accent: [
      Arc(12, 12, 8.08, 10, 148.2),
      Line([4.5, 20, 4.5, 15, 9.5, 15]),
    ],
  ),
  transfer(
    [
      Line([4, 8, 20, 8]),
      Line([15.5, 3.5, 20, 8, 15.5, 12.5]),
    ],
    accent: [
      Line([20, 16, 4, 16]),
      Line([8.5, 11.5, 4, 16, 8.5, 20.5]),
    ],
  ),
  transfers(
    [
      Line([8, 20, 8, 4]),
      Line([3.5, 8.5, 8, 4, 12.5, 8.5]),
    ],
    accent: [
      Line([16, 4, 16, 20]),
      Line([11.5, 15.5, 16, 20, 20.5, 15.5]),
    ],
  ),
  compare(
    [Box(5, 3, 19, 21)],
    accent: [
      Line([12, 6.75, 12, 12.75]),
      Line([9, 9.75, 15, 9.75]),
      Line([9, 16.5, 15, 16.5]),
    ],
  ),
  play([
    Line.shape([7, 4.25, 19.5, 12, 7, 19.75], radius: 1.5),
  ]),
  pause([Box(5.5, 4.5, 9.5, 19.5, 1.25), Box(14.5, 4.5, 18.5, 19.5, 1.25)]),
  folderSize([
    Box(2.5, 7.5, 21.5, 16.5),
    Line([7, 7.5, 7, 11]),
    Line([12, 7.5, 12, 12.5]),
    Line([17, 7.5, 17, 11]),
  ]),
  storage(
    [
      Line([10.5, 5.5, 10.5, 13.5, 18.5, 13.5]),
      Arc(10.5, 13.5, 8, 0, 270),
    ],
    accent: [
      Line([14, 10, 14, 3]),
      Line([14, 10, 21, 10]),
      Arc(14, 10, 7, 270, 90),
    ],
  ),

  // ---- How things went ----
  success([
    _ring,
    Line([7.75, 12.25, 10.75, 15.25, 16.25, 9.75]),
  ]),

  /// The other half of [successFilled]: a circle to tick.
  unticked([_ring]),
  successFilled(
    [Ring(12, 12, 8.75, fill: true)],
    holes: [
      Line([7.75, 12.25, 10.75, 15.25, 16.25, 9.75]),
    ],
  ),
  error([
    _ring,
    Line([12, 7, 12, 13]),
    Dot(12, 16.5, 1.1),
  ]),
  canceled([
    _ring,
    Line([9, 9, 12, 12, 15, 15]),
    Line([15, 9, 12, 12, 9, 15]),
  ]),
  warning([
    Line.shape(_triangle, radius: 2),
    Line([12, 9.25, 12, 14]),
    Dot(12, 17, 1.1),
  ]),
  warningFilled(
    [Line.shape(_triangle, radius: 2, fill: true)],
    holes: [
      Line([12, 9.25, 12, 14]),
      Dot(12, 17, 1.25),
    ],
  ),
  clock([
    _ring,
    Line([12, 6.75, 12, 12, 15.75, 14.25]),
  ]),
  history([
    Arc(12, 12, 8.08, 201.8, 313.2),
    Line([4.5, 3.5, 4.5, 9, 10, 9]),
    Line([12, 7.5, 12, 12, 15.25, 14]),
  ]),

  // ---- Sorting and views ----
  sort(
    [
      Line([3.5, 6, 13, 6]),
      Line([3.5, 12, 10, 12]),
      Line([3.5, 18, 7, 18]),
    ],
    accent: [
      Line([17, 4.5, 17, 19.5]),
      Line([13.25, 15.75, 17, 19.5, 20.75, 15.75]),
    ],
    mirrors: true,
  ),
  viewHuge([
    Box(4.5, 3, 19.5, 16),
    Line([4.5, 20.5, 19.5, 20.5]),
  ]),
  viewLarge([
    Box(3, 5, 10.5, 13.5),
    Box(13.5, 5, 21, 13.5),
    Line([4.5, 18, 9, 18]),
    Line([15, 18, 19.5, 18]),
  ]),
  viewIcons([
    Box(4, 4, 10, 10, 1.5),
    Box(14, 4, 20, 10, 1.5),
    Box(4, 14, 10, 20, 1.5),
    Box(14, 14, 20, 20, 1.5),
  ]),
  viewSmall([
    Dot(5.5, 5.5, 1.4),
    Dot(12, 5.5, 1.4),
    Dot(18.5, 5.5, 1.4),
    Dot(5.5, 12, 1.4),
    Dot(12, 12, 1.4),
    Dot(18.5, 12, 1.4),
    Dot(5.5, 18.5, 1.4),
    Dot(12, 18.5, 1.4),
    Dot(18.5, 18.5, 1.4),
  ]),
  viewList([
    Dot(4.5, 6, 1.25),
    Dot(4.5, 12, 1.25),
    Dot(4.5, 18, 1.25),
    Line([9, 6, 20.5, 6]),
    Line([9, 12, 20.5, 12]),
    Line([9, 18, 20.5, 18]),
  ], mirrors: true),
  viewShortList([
    Line([3.5, 6, 10, 6]),
    Line([3.5, 12, 10, 12]),
    Line([3.5, 18, 10, 18]),
    Line([14, 6, 20.5, 6]),
    Line([14, 12, 20.5, 12]),
    Line([14, 18, 20.5, 18]),
  ]),
  viewDetails([
    _window,
    Line([3, 9.5, 21, 9.5]),
    Line([3, 14.5, 21, 14.5]),
    Line([10, 9.5, 10, 19.5]),
  ], mirrors: true),
  viewTiles([
    Box(3.5, 4, 9.5, 10, 1.5),
    Box(3.5, 14, 9.5, 20, 1.5),
    Line([13, 5.5, 20.5, 5.5]),
    Line([13, 8.5, 17.5, 8.5]),
    Line([13, 15.5, 20.5, 15.5]),
    Line([13, 18.5, 17.5, 18.5]),
  ], mirrors: true),
  viewTree([
    Box(3.5, 3, 10, 7.5, 1.25),
    Line([6.5, 7.5, 6.5, 18.75, 13.5, 18.75], radius: 1),
    Line([6.5, 11.25, 13.5, 11.25]),
    Box(13.5, 9, 20.5, 13.5, 1.25),
    Box(13.5, 16.5, 20.5, 21, 1.25),
  ], mirrors: true),
  viewColumns([
    _window,
    Line([9, 4.5, 9, 19.5]),
    Line([15, 4.5, 15, 19.5]),
  ]),
  viewGallery(
    [Box(3, 4, 21, 15)],
    accent: [
      Line([3.5, 19.5, 7, 19.5]),
      Line([10.25, 19.5, 13.75, 19.5]),
      Line([17, 19.5, 20.5, 19.5]),
    ],
  ),
  group(
    [
      Line([9.5, 4.5, 20.5, 4.5]),
      Line([9.5, 9.5, 17, 9.5]),
      Line([9.5, 14.5, 20.5, 14.5]),
      Line([9.5, 19.5, 17, 19.5]),
    ],
    accent: [
      Line([6, 4.5, 3.5, 4.5, 3.5, 9.5, 6, 9.5], radius: 1),
      Line([6, 14.5, 3.5, 14.5, 3.5, 19.5, 6, 19.5], radius: 1),
    ],
    mirrors: true,
  ),

  // ---- Panes, bars and tabs ----
  sidebar(
    [
      _window,
      Line([9.5, 4.5, 9.5, 19.5]),
    ],
    accent: [Box(3, 4.5, 9.5, 19.5, 2, true)],
    mirrors: true,
  ),
  addToSidebar(
    [
      _window,
      Line([9.5, 4.5, 9.5, 19.5]),
    ],
    accent: [
      Line([15.25, 9, 15.25, 15]),
      Line([12.25, 12, 18.25, 12]),
    ],
    mirrors: true,
  ),
  detailsPane(
    [
      _window,
      Line([14.5, 4.5, 14.5, 19.5]),
    ],
    accent: [Box(14.5, 4.5, 21, 19.5, 2, true)],
    mirrors: true,
  ),
  splitOrientation(
    [
      _window,
      Line([12, 4.5, 12, 10.5]),
      Line([12, 13.5, 12, 19.5]),
    ],
    accent: [
      Line([6.5, 12, 17.5, 12]),
      Line([9.25, 9.25, 6.5, 12, 9.25, 14.75]),
      Line([14.75, 9.25, 17.5, 12, 14.75, 14.75]),
    ],
  ),
  splitAdaptive([
    _window,
    Line([12, 4.5, 12, 19.5]),
    Line([3, 12, 21, 12]),
  ]),
  splitSideBySide([
    _window,
    Line([12, 4.5, 12, 19.5]),
  ]),
  splitStacked([
    _window,
    Line([3, 12, 21, 12]),
  ]),
  splitView([Box(3, 4.5, 10.5, 19.5), Box(13.5, 4.5, 21, 19.5)]),
  openInOtherPane(
    [
      Line([8, 4.5, 3, 4.5, 3, 19.5, 8, 19.5], radius: 2),
      Box(11.5, 4.5, 21, 19.5),
    ],
    accent: [
      Line([5.5, 12, 17.75, 12]),
      Line([15, 9.25, 17.75, 12, 15, 14.75]),
    ],
    cleared: [Box(10, 9.5, 13, 14.5, 0)],
    mirrors: true,
  ),
  pathBar(
    [Box(2.5, 9.5, 7.5, 14.5, 1.25), Box(16.5, 9.5, 21.5, 14.5, 1.25)],
    accent: [
      Line([10.5, 9, 13.5, 12, 10.5, 15]),
    ],
    mirrors: true,
  ),
  statusBar([_window], accent: [Box(3, 15.5, 21, 19.5, 1.5, true)]),

  /// The frame around the number of open tabs, which stands in it as text.
  tabCount([Box(3.5, 3.5, 20.5, 20.5, 3)]),
  newTab(
    [
      Box(3, 10, 21, 20.5),
      Line([4.5, 10, 4.5, 5, 13, 5, 13, 10], radius: 1.5),
    ],
    accent: [
      Line([17.75, 3, 17.75, 8]),
      Line([15.25, 5.5, 20.25, 5.5]),
    ],
    mirrors: true,
  ),
  duplicateTab([
    Box(3, 8.5, 16.5, 20),
    Line([3, 12.5, 16.5, 12.5]),
    Line([7.5, 4, 21, 4, 21, 16], radius: 2),
  ]),

  // ---- The window ----
  windowMinimize([
    Line([5, 12, 19, 12]),
  ]),
  windowMaximize([Box(5, 5, 19, 19, 1)]),
  windowRestore([
    Box(4.5, 8.5, 15.5, 19.5, 1),
    Line([8.5, 4.5, 19.5, 4.5, 19.5, 15.5], radius: 1),
  ]);

  const Glyph(
    this.marks, {
    this.accent = const [],
    this.cleared = const [],
    this.holes = const [],
    this.mirrors = false,
  });

  final List<Mark> marks;

  /// The part that takes the accent colour when there is one.
  final List<Mark> accent;

  /// Where [marks] are left out, to make room for the accent.
  final List<Mark> cleared;

  /// What is cut out of the filled marks.
  final List<Mark> holes;

  /// Points the other way in a right-to-left language.
  final bool mirrors;
}
