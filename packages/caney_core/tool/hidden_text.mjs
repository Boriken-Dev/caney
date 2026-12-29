// Writes lib/src/hidden_ranges.dart, the ranges `showHidden` and `oneLine` judge a character by, from the Unicode properties of
// this Node: `node tool/hidden_text.mjs`. test/hidden_text.json names the same ranges one by one, each with its reason, and the
// tests hold the two to each other.
import { writeFileSync } from 'node:fs';

const version = '17.0';
if (process.versions.unicode !== version) {
  throw new Error(`Unicode ${version} is wanted, this Node has ${process.versions.unicode}`);
}

// The scripts whose letters a joiner (U+200C, U+200D) shapes: the cursive ones, and those that write conjuncts with a virama.
const joining = [
  'Adlam', 'Ahom', 'Arabic', 'Balinese', 'Batak', 'Bengali', 'Bhaiksuki', 'Brahmi', 'Chakma', 'Cham', 'Devanagari', 'Dives_Akuru',
  'Dogra', 'Grantha', 'Gujarati', 'Gunjala_Gondi', 'Gurmukhi', 'Hanifi_Rohingya', 'Javanese', 'Kaithi', 'Kannada', 'Kharoshthi',
  'Khmer', 'Khojki', 'Khudawadi', 'Lepcha', 'Limbu', 'Mahajani', 'Malayalam', 'Mandaic', 'Manichaean', 'Marchen', 'Masaram_Gondi',
  'Meetei_Mayek', 'Modi', 'Mongolian', 'Multani', 'Myanmar', 'Nandinagari', 'Newa', 'Nko', 'Old_Uyghur', 'Oriya', 'Phags_Pa',
  'Psalter_Pahlavi', 'Rejang', 'Saurashtra', 'Sharada', 'Siddham', 'Sinhala', 'Sogdian', 'Soyombo', 'Sundanese', 'Syloti_Nagri',
  'Syriac', 'Tai_Tham', 'Takri', 'Tamil', 'Telugu', 'Tibetan', 'Tirhuta', 'Zanabazar_Square',
];

function ranges(has) {
  const found = [];
  let first = -1;
  for (let code = 0; code <= 0x110000; code++) {
    const inside = code <= 0x10ffff && has(String.fromCodePoint(code), code);
    if (inside && first < 0) first = code;
    if (!inside && first >= 0) {
      found.push([first, code - 1]);
      first = -1;
    }
  }
  return found;
}

const match = (pattern) => (char) => pattern.test(char);
const hidden = /[\p{Default_Ignorable_Code_Point}\p{Bidi_Control}\p{Cc}\p{Zl}\p{Zp}]/u;
const letter = /[\p{L}\p{M}]/u;
const joiningScript = new RegExp(`[${joining.map((name) => `\\p{Script_Extensions=${name}}`).join('')}]`, 'u');
const mongolian = /\p{Script_Extensions=Mongolian}/u;

const tables = [
  ['The list: Default_Ignorable_Code_Point, Bidi_Control, Cc but tab and line feed, Zl, Zp, and U+FFF9 to U+FFFB.',
    'hiddenRanges',
    ranges((char, code) => (hidden.test(char) && code !== 9 && code !== 10) || (code >= 0xfff9 && code <= 0xfffb))],
  ['Extended_Pictographic.', 'pictographicRanges', ranges(match(/\p{Extended_Pictographic}/u))],
  ['Letters and marks (L, M) whose Script_Extensions has a script that joins.',
    'joiningRanges',
    ranges((char) => letter.test(char) && joiningScript.test(char))],
  ['Unified_Ideograph.', 'ideographRanges', ranges(match(/\p{Unified_Ideograph}/u))],
  ['Mongolian letters: L with Mongolian in its Script_Extensions.',
    'mongolianRanges',
    ranges((char) => /\p{L}/u.test(char) && mongolian.test(char))],
];

const hex = (code) => code.toString(16).toUpperCase().padStart(4, '0');

// Each as one text of `first-last` in hex, wrapped: a list of numbers would be a line each.
function text(found) {
  const lines = [];
  let line = '';
  for (const [first, last] of found) {
    const word = `${hex(first)}-${hex(last)} `;
    if (line.length + word.length > 72) {
      lines.push(line);
      line = '';
    }
    line += word;
  }
  lines.push(line.trimEnd());
  // As `dart format` leaves it.
  if (lines.length === 1 && lines[0].length < 48) return ` '${lines[0]}'`;
  return `\n${lines.map((each) => `    '${each}'`).join('\n')}`;
}

const out = `// Written by tool/hidden_text.mjs from Unicode ${version}: do not edit.

/// The Unicode version of the ranges here.
const unicodeVersion = '${version}';
${tables
  .map(([what, name, found]) => `
/// ${what}
const ${name} =${text(found)};
`)
  .join('')}`;

writeFileSync(new URL('../lib/src/hidden_ranges.dart', import.meta.url), out);
for (const [, name, found] of tables) console.log(name, found.length);
