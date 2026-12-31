import 'element.dart';

// Phone numbers, the same in every client. web/test/phone-cases.json has what each must answer.

/// A country, its code, what comes before a number within the country, what comes before one abroad, and how numbers
/// look. A look may be for some first digits only, and starts with 0 if numbers are written with one.
const _table = '''
US|1|1|011|(###) ###-####
CA|1|1|011|(###) ###-####
MX|52||00|33,55,56,81:## #### ####|### ### ####
BR|55|0||##9:(##) #####-####|(##) ####-####
GB|44|0|00|20,23,24,28,29:0## #### ####|11,1#1,3,8,9:0### ### ####|0#### ######
IE|353|0|00|1:0# ### ####|0## ### ####
FR|33|0|00|0# ## ## ## ##
DE|49|0|00|15,16,17:0### ########|0### ### ### ###
AT|43|0|00|0### ### ### ###
CH|41|0|00|0## ### ## ##
ES|34||00|### ## ## ##
PT|351||00|### ### ###
IT|39||00|3:### ### ####|## #### ####
NL|31|0|00|6:0# ########|0## ### ####
BE|32|0|00|4:0### ## ## ##|2,3,9:0# ### ## ##|0## ## ## ##
SE|46|0|00|8:0# ### ### ##|0## ### ## ##
NO|47||00|4,9:### ## ###|## ## ## ##
DK|45||00|## ## ## ##
FI|358|0|00|0## ### ####
PL|48||00|### ### ###
CZ|420||00|### ### ###
TR|90|0|00|0### ### ## ##
IL|972|0|00|5:0##-###-####|0#-###-####
AE|971|0|00|5:0## ### ####|0# ### ####
ZA|27|0|00|0## ### ####
IN|91|0|00|##### #####
SG|65||001|#### ####
HK|852||001|#### ####
CN|86|0|00|10:0## #### ####|1:### #### ####|0### #### ####
JP|81|0|010|120:0###-###-###|50,70,80,90:0##-####-####|3,6:0#-####-####|0##-###-####
KR|82|0|001|2:0#-####-####|0##-####-####
AU|61|0|0011|4:0### ### ###|13,18:#### ### ###|0# #### ####
NZ|64|0|00|2:0## ### ####|0# ### ####
''';

class _Country {
  _Country(String line) : _parts = line.split('|');
  final List<String> _parts;

  String get name => _parts[0];
  String get code => _parts[1];
  String get trunk => _parts[2];
  String get exit => _parts[3];

  String lookFor(String digits) {
    for (final each in _parts.skip(4)) {
      final halves = each.split(':');
      if (halves.length == 1) return each;
      if (halves.first.split(',').any((start) => RegExp('^${start.replaceAll('#', '.')}').hasMatch(digits))) {
        return halves.last;
      }
    }
    return '';
  }

  /// The whole number without its plus, from one within the country.
  String whole(String number) {
    while (trunk.isNotEmpty && number.startsWith(trunk)) {
      number = number.substring(trunk.length);
    }
    return code + number;
  }

  /// How a number within the country looks.
  String format(String digits) {
    final first = digits.startsWith(trunk) ? trunk : '';
    final rest = digits.substring(first.length);
    final look = lookFor(rest);
    final isJoined = look.startsWith('0');
    final space = first.isEmpty || rest.isEmpty || isJoined ? '' : ' ';
    return first + space + _fill(isJoined ? look.substring(1) : look, rest);
  }
}

final _countries = [for (final line in _table.trim().split('\n')) _Country(line)];

_Country? _named(String? name) => _countries.where((each) => each.name == name?.toUpperCase()).firstOrNull;
_Country? _calledBy(String digits) => _countries.where((each) => digits.startsWith(each.code)).firstOrNull;

/// Only the digits, in any of the scripts that phone keypads have, and a plus in front of them.
String phoneDigits(String text) {
  final digits = StringBuffer();
  for (final unit in text.codeUnits) {
    if (digits.isEmpty && (unit == 0x2B || unit == 0xFF0B)) digits.write('+');
    for (final zero in const [0x30, 0x660, 0x6F0, 0xFF10]) {
      if (unit >= zero && unit < zero + 10) digits.write(unit - zero);
    }
  }
  return digits.toString();
}

String _threes(String digits) => RegExp('.{1,3}').allMatches(digits).map((each) => each[0]).join(' ');

/// Fills in a look. What doesn't fit follows at the end.
String _fill(String look, String digits) {
  final text = StringBuffer();
  var between = '';
  var used = 0;
  for (final character in look.split('')) {
    if (used == digits.length) return '$text';
    if (character == '#') {
      text.write(between + digits[used++]);
      between = '';
    } else {
      between += character;
    }
  }
  return '$text${digits.substring(used)}';
}

final _twos = RegExp('^(2[07]|3[0-469]|4[013-9]|5[1-8]|6[0-6]|8[1246]|9[0-58])');

String _abroad(String digits) {
  final country = _calledBy(digits);
  final length =
      country?.code.length ??
      (digits.startsWith('7')
          ? 1
          : _twos.hasMatch(digits)
          ? 2
          : 3);
  if (digits.length <= length) return digits;
  final rest = digits.substring(length);
  return '${digits.substring(0, length)} ${country?.format(rest) ?? _threes(rest)}';
}

String _look(String digits, _Country? country) {
  if (digits.startsWith('+')) return '+${_abroad(digits.substring(1))}';
  if (country == null) return _threes(digits);
  if (country.exit.isNotEmpty && digits.startsWith(country.exit)) {
    final rest = digits.substring(country.exit.length);
    return '${country.exit}${rest.isEmpty ? '' : ' '}${_abroad(rest)}';
  }
  return country.format(digits);
}

/// Formats a number while it is typed, and says where the cursor goes: after the same digit, or if it [skips], before
/// the next one. It never adds, drops or moves a digit.
({String text, int cursor}) formatPhone(String text, int cursor, String? country, {bool skips = false}) {
  final formatted = _look(phoneDigits(text), _named(country));
  final before = phoneDigits(text.substring(0, cursor)).length;
  var count = 0;
  var at = 0;
  for (; at < formatted.length; at++) {
    final isDigit = formatted[at].contains(RegExp('[0-9+]'));
    if (count == before && (isDigit || !skips)) break;
    if (isDigit) count++;
  }
  return (text: formatted, cursor: at);
}

/// What the server gets: `+`, the country's code and the number, or only the digits if the country isn't known.
String sentPhone(String text, String? country) {
  final digits = phoneDigits(text);
  final home = _named(country);
  String rest;
  if (digits.startsWith('+')) {
    rest = digits.substring(1);
  } else if (home == null) {
    return digits;
  } else if (home.exit.isNotEmpty && digits.startsWith(home.exit)) {
    rest = digits.substring(home.exit.length);
  } else {
    rest = home.whole(digits);
    return rest == home.code ? '' : '+$rest';
  }
  if (_calledBy(rest) case final other?) rest = other.whole(rest.substring(other.code.length));
  return rest.isEmpty ? '' : '+$rest';
}

/// How a number from the server looks: as people in the country write it, or with its code if it is from another one.
String shownPhone(String value, String? country) {
  final home = _named(country);
  if (home != null && value.startsWith('+${home.code}')) {
    final number = value.substring(1 + home.code.length);
    final text = home.format((home.lookFor(number).startsWith('0') ? '0' : '') + number);
    if (sentPhone(text, country) == value) return text;
  }
  return formatPhone(value, 0, country).text;
}

extension PhoneElement on Element {
  bool get isPhone => tag == 'text-field' && this['kind'] == 'phone';

  /// An input's value as the server gets it.
  String normalized(String value) => isPhone ? sentPhone(value, this['country']) : value;
}
