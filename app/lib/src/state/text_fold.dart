/// Case and accent folding for comparing file names.
///
/// Dart has no Unicode normalisation, and names need it: macOS can hand back
/// "é" as `e` plus a combining mark while a keyboard types the single
/// character. Both must sort and match alike, so everything that compares names
/// loosely goes through [foldName].
library;

/// [name] in lower case, without accents, for loose comparison only. Never show
/// the result or use it as a path.
///
/// Covers Latin, Greek and Cyrillic accents, plus the composed and decomposed
/// spellings of Japanese kana and Korean syllables. In kana the voicing mark is
/// kept, because it makes a different letter. Everything else only changes case.
String foldName(String name) {
  final lower = name.toLowerCase();
  var plain = true;
  for (var i = 0; i < lower.length; i++) {
    if (lower.codeUnitAt(i) >= 0x80) {
      plain = false;
      break;
    }
  }
  if (plain) return lower;

  final out = StringBuffer();
  for (var i = 0; i < lower.length; i++) {
    final unit = lower.codeUnitAt(i);
    if (unit < 0x80) {
      out.writeCharCode(unit);
    } else if (_isAccent(unit)) {
      continue;
    } else if (unit >= _hangulFirst && unit <= _hangulLast) {
      _writeJamo(out, unit - _hangulFirst);
    } else {
      final folded = _folds[unit];
      if (folded != null) {
        out.write(folded);
      } else {
        // One code unit at a time, so surrogate pairs come through whole.
        out.writeCharCode(unit);
      }
    }
  }
  return out.toString();
}

/// Whether [name] starts with [foldedPrefix], which is already folded.
///
/// The same answer as `foldName(name).startsWith(foldedPrefix)`, but it stops at
/// the first letter that differs: type-to-find asks this about every row of a
/// folder on every key.
bool foldedStartsWith(String name, String foldedPrefix) {
  var matched = 0;
  var i = 0;
  while (matched < foldedPrefix.length) {
    if (i >= name.length) return false;
    var unit = name.codeUnitAt(i);
    if (unit < 0x80) {
      if (unit >= 0x41 && unit <= 0x5A) unit += 0x20;
      if (unit != foldedPrefix.codeUnitAt(matched)) return false;
      matched++;
      i++;
      continue;
    }
    // One character can fold to several letters, or to none for an accent mark.
    final next = i + (_isPairAt(name, i) ? 2 : 1);
    final folded = foldName(name.substring(i, next));
    for (var j = 0; j < folded.length && matched < foldedPrefix.length; j++) {
      if (folded.codeUnitAt(j) != foldedPrefix.codeUnitAt(matched)) {
        return false;
      }
      matched++;
    }
    i = next;
  }
  return true;
}

/// Whether the character at [i] takes two code units.
bool _isPairAt(String text, int i) =>
    text.codeUnitAt(i) & 0xFC00 == 0xD800 &&
    i + 1 < text.length &&
    text.codeUnitAt(i + 1) & 0xFC00 == 0xDC00;

/// Combining marks that fold away.
bool _isAccent(int unit) => unit >= 0x0300 && unit <= 0x036F;

const int _hangulFirst = 0xAC00;
const int _hangulLast = 0xD7A3;

/// Splits a Korean syllable into its letters, the form macOS may store.
void _writeJamo(StringBuffer out, int syllable) {
  out.writeCharCode(0x1100 + syllable ~/ 588);
  out.writeCharCode(0x1161 + (syllable % 588) ~/ 28);
  final tail = syllable % 28;
  if (tail > 0) out.writeCharCode(0x11A7 + tail);
}

final Map<int, String> _folds = _buildFolds();

Map<int, String> _buildFolds() {
  final folds = <int, String>{};
  _accented.forEach((plain, accented) {
    for (final unit in accented.codeUnits) {
      folds[unit] = plain;
    }
  });
  void addKana(String pairs, String mark) {
    for (var i = 0; i < pairs.length; i += 2) {
      folds[pairs.codeUnitAt(i)] = '${pairs[i + 1]}$mark';
    }
  }

  addKana(_voicedKana, '\u3099');
  addKana(_semiVoicedKana, '\u309A');
  return folds;
}

/// Plain letter to the lower-case letters that fold to it. Besides accents this
/// holds the letters people type without their stroke or as two letters.
const Map<String, String> _accented = {
  'a': 'àáâãäåāăąǎǟǡǻȁȃȧḁạảấầẩẫậắằẳẵặ',
  'b': 'ḃḅḇ',
  'c': 'çćĉċčḉ',
  'd': 'ďḋḍḏḑḓđ',
  'e': 'èéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ',
  'f': 'ḟ',
  'g': 'ĝğġģǧǵḡ',
  'h': 'ĥȟḣḥḧḩḫẖħ',
  'i': 'ìíîïĩīĭįǐȉȋḭḯỉịı',
  'j': 'ĵǰ',
  'k': 'ķǩḱḳḵ',
  'l': 'ĺļľḷḹḻḽł',
  'm': 'ḿṁṃ',
  'n': 'ñńņňǹṅṇṉṋ',
  'o': 'òóôõöōŏőơǒǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợøǿ',
  'p': 'ṕṗ',
  'r': 'ŕŗřȑȓṙṛṝṟ',
  's': 'śŝşšșṡṣṥṧṩſẛ',
  't': 'ţťțṫṭṯṱẗŧ',
  'u': 'ùúûüũūŭůűųưǔǖǘǚǜȕȗṳṵṷṹṻụủứừửữự',
  'v': 'ṽṿ',
  'w': 'ŵẁẃẅẇẉẘ',
  'x': 'ẋẍ',
  'y': 'ýÿŷȳẏẙỳỵỷỹ',
  'z': 'źżžẑẓẕ',
  'ʒ': 'ǯ',
  'α': 'άἀἁἂἃἄἅἆἇὰάᾀᾁᾂᾃᾄᾅᾆᾇᾰᾱᾲᾳᾴᾶᾷ',
  'ε': 'έἐἑἒἓἔἕὲέ',
  'η': 'ήἠἡἢἣἤἥἦἧὴήᾐᾑᾒᾓᾔᾕᾖᾗῂῃῄῆῇ',
  'ι': 'ΐίϊἰἱἲἳἴἵἶἷὶίῐῑῒΐῖῗ',
  'ο': 'όὀὁὂὃὄὅὸό',
  'ρ': 'ῤῥ',
  'υ': 'ΰϋύὐὑὒὓὔὕὖὗὺύῠῡῢΰῦῧ',
  'ω': 'ώὠὡὢὣὤὥὦὧὼώᾠᾡᾢᾣᾤᾥᾦᾧῲῳῴῶῷ',
  'а': 'ӑӓ',
  'г': 'ѓ',
  'е': 'ѐёӗ',
  'ж': 'ӂӝ',
  'з': 'ӟ',
  'и': 'йѝӣӥ',
  'к': 'ќ',
  'о': 'ӧ',
  'у': 'ўӯӱӳ',
  'ч': 'ӵ',
  'ы': 'ӹ',
  'э': 'ӭ',
  'і': 'ї',
  'ѵ': 'ѷ',
  'ә': 'ӛ',
  'ө': 'ӫ',
  'σ': 'ς',
  'ss': 'ß',
  'ae': 'æǣǽ',
  'oe': 'œ',
};

/// Pairs of a voiced kana and its plain letter.
const String _voicedKana =
    'がかぎきぐくげけごこざさじしずすぜせぞそだたぢちづつでてどとばはびひぶふべへぼほゔうゞゝ'
    'ガカギキグクゲケゴコザサジシズスゼセゾソダタヂチヅツデテドトバハビヒブフベヘボホヴウヷワヸヰヹヱヺヲヾヽ';

const String _semiVoicedKana = 'ぱはぴひぷふぺへぽほパハピヒプフペヘポホ';
