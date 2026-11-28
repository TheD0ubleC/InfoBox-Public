/// Extract only fields that can be identified from a single card image.
/// Raw OCR text is transient. The security code is never a scan result.
class CardScanFields {
  const CardScanFields({
    this.number,
    this.expiry,
    this.holder,
    this.numberChecksumValid,
  });

  final String? number, expiry, holder;
  final bool? numberChecksumValid;

  Map<String, String> get fields => {
    'number': ?number,
    'expiry': ?expiry,
    'holder': ?holder,
  };

  static final _numberRun = RegExp(r'[0-9](?:[ \t-]{0,2}[0-9])*');
  static final _panLabel = RegExp(
    r'\b(?:card\s*(?:number|no)|pan)\b|卡号|卡片号码|カード番号',
    caseSensitive: false,
  );
  static final _otherNumberLabel = RegExp(
    r'\b(?:customer\s*(?:service|care|support)|contact(?:\s*us)?|help\s*line|hot\s*line|tel(?:ephone)?|phone|mobile|call|serial(?:\s*(?:no|number))?|account\s*(?:no|number)|iban|routing|security\s*code|cvv|cvc|cid)\b|客服|服务热线|电话|安全码|序列号|電話|お問い合わせ',
    caseSensitive: false,
  );
  static final _date = RegExp(
    r'(?<![0-9/.-])(0?[1-9]|1[0-2])\s*[/.-]\s*((?:20)?[0-9]{2})(?![0-9]|\s*[/.-]\s*[0-9])',
  );
  static final _expiryLabel = RegExp(
    r'\b(?:valid\s*(?:thru|through|until|to)|exp(?:ires?|iry|iration)?(?:\s*date)?)\b|有效期(?:至)?|有効期限',
    caseSensitive: false,
  );
  static final _startLabel = RegExp(
    r'\b(?:valid\s*(?:from|since)|issued?|member\s*since|start\s*date)\b|生效日期|发行日期',
    caseSensitive: false,
  );
  static final _holderLabel = RegExp(
    r'(?:\bname\s+on\s+card|\bcard\s*holder(?:\s*name)?|\bname(?=\s*:)|持卡人(?:姓名)?)(?:\s*:\s*|\s+|$)',
    caseSensitive: false,
  );
  static final _name = RegExp(
    r"^[\p{L}\p{M}][\p{L}\p{M} .'’·-]{1,55}$",
    unicode: true,
  );
  static final _printedName = RegExp(
    r"^[\p{Script=Latin}\p{M}][\p{Script=Latin}\p{M} .'’\-]+$",
    unicode: true,
  );
  static final _cardWording = RegExp(
    r'\b(?:bank(?:ing)?|credit|debit|prepaid|visa|mastercard|union\s*pay|american\s+express|jcb|amex|discover|world|gold|silver|platinum|premium|edition|signature|service|contactless|member|card|hotline|support|official|customer|call|tel|authorized|valid|expiry|expires|issued|payment|rewards|security|international|limited|inc|ltd|corp)\b',
    caseSensitive: false,
  );

  factory CardScanFields.fromLines(Iterable<String> recognizedLines) {
    final lines = recognizedLines
        .take(80)
        .map(_normalize)
        .where((line) => line.isNotEmpty && line.length <= 250)
        .toList();
    final validNumbers = <String>{}, failedNumbers = <String>{};
    final taggedNumbers = <String>{}, numberRows = <String, int>{};
    final dates = <String>{}, labelledDates = <String>{};
    final names = <String>{};
    var nextHolder = false, nextExpiry = false, nextStart = false;
    var nextRole = _NumberRole.unlabelled;
    for (final (row, line) in lines.indexed) {
      // OCR may place the expiry on the same row. Keep its month out of the PAN.
      final withoutDates = line.replaceAll(_date, '|');
      for (final run in _numberRun.allMatches(withoutDates)) {
        final prefix = withoutDates.substring(0, run.start);
        final role = _numberRole(prefix, nextRole);
        if (role == _NumberRole.other || prefix.trimRight().endsWith('+')) {
          continue;
        }
        final number = run.group(0)!.replaceAll(RegExp(r'[^0-9]'), '');
        if (number.length >= 12 && number.length <= 19) {
          (_validNumber(number) ? validNumbers : failedNumbers).add(number);
          numberRows.putIfAbsent(number, () => row);
          if (role == _NumberRole.card) taggedNumbers.add(number);
        }
      }
      // A standalone label applies to the next OCR row only.
      final role = _numberRole(withoutDates, _NumberRole.unlabelled);
      nextRole = _numberRun.hasMatch(withoutDates)
          ? _NumberRole.unlabelled
          : role;

      final expiryLabel = _expiryLabel.firstMatch(line);
      final startLabel = _startLabel.firstMatch(line);
      if (expiryLabel != null || (startLabel == null && !nextStart)) {
        var text = expiryLabel == null ? line : line.substring(expiryLabel.end);
        if (_startLabel.firstMatch(text) case final start?) {
          text = text.substring(0, start.start);
        }
        final matching = <String>{
          for (final date in _date.allMatches(text))
            '${date.group(1)!.padLeft(2, '0')}/${date.group(2)!.substring(date.group(2)!.length - 2)}',
        };
        (expiryLabel != null || nextExpiry ? labelledDates : dates).addAll(
          matching,
        );
        nextExpiry = expiryLabel != null && matching.isEmpty;
      } else {
        nextExpiry = false;
      }
      nextStart =
          expiryLabel == null &&
          startLabel != null &&
          !_date.hasMatch(line.substring(startLabel.end));

      final holderLabel = _holderLabel.firstMatch(line);
      if (holderLabel != null || nextHolder) {
        final name =
            (holderLabel == null ? line : line.substring(holderLabel.end))
                .trim()
                .replaceAll(RegExp(r'\s+'), ' ');
        if (_name.hasMatch(name) &&
            !_cardWording.hasMatch(name) &&
            !_expiryLabel.hasMatch(name) &&
            !_startLabel.hasMatch(name)) {
          names.add(name);
        }
        nextHolder = holderLabel != null && name.isEmpty;
      }
    }
    final candidates = validNumbers.isEmpty ? failedNumbers : validNumbers;
    final tagged = candidates.intersection(taggedNumbers);
    final number = _unique(tagged.isEmpty ? candidates : tagged);
    final numberIsValid = number != null && validNumbers.contains(number);
    if (names.isEmpty && numberIsValid) {
      final belowNumber = numberRows[number]! + 1;
      for (final line in lines.skip(belowNumber).take(5)) {
        final text = line.replaceAll(RegExp(r'\s+'), ' ');
        final words = text.split(' ');
        if (words.length >= 2 &&
            words.length <= 5 &&
            text == text.toUpperCase() &&
            text.length <= 36 &&
            _printedName.hasMatch(text) &&
            !_cardWording.hasMatch(text) &&
            !_otherNumberLabel.hasMatch(text)) {
          names.add(text);
        }
      }
    }
    return CardScanFields(
      number: number,
      numberChecksumValid: number == null ? null : numberIsValid,
      expiry: _unique(labelledDates.isEmpty ? dates : labelledDates),
      holder: _unique(names),
    );
  }

  static _NumberRole _numberRole(String prefix, _NumberRole previous) {
    final card = _panLabel.allMatches(prefix).lastOrNull;
    final other = _otherNumberLabel.allMatches(prefix).lastOrNull;
    if (other == null) return card == null ? previous : _NumberRole.card;
    if (card == null || other.start > card.start) return _NumberRole.other;
    return _NumberRole.card;
  }

  static String? _unique(Set<String> values) =>
      values.length == 1 ? values.single : null;

  static bool _validNumber(String number) {
    if (number.codeUnits.toSet().length < 2) return false;
    var sum = 0;
    for (var i = 0; i < number.length; i++) {
      var digit = number.codeUnitAt(number.length - 1 - i) - 48;
      if (i.isOdd) {
        digit *= 2;
        if (digit > 9) digit -= 9;
      }
      sum += digit;
    }
    return sum % 10 == 0;
  }

  static String _normalize(String line) =>
      String.fromCharCodes(
            line.runes.map((r) => r >= 0xff01 && r <= 0xff5e ? r - 0xfee0 : r),
          )
          .replaceAll(RegExp('[\u2010-\u2014]'), '-')
          .replaceAll(RegExp('[\u00a0\u2000-\u200a\u202f\u3000]'), ' ')
          .trim();
}

enum _NumberRole { unlabelled, card, other }

/// Waits for the same valid number on distinct live scanner updates.
class LiveCardCapture {
  String? _number;
  Duration _first = Duration.zero, _last = Duration.zero;
  int _readings = 0;
  final _dates = <String, int>{}, _holders = <String, int>{};

  CardScanFields? observe(Iterable<String> lines, Duration elapsed) {
    final frame = CardScanFields.fromLines(lines);
    final number = frame.number;
    final expired = elapsed - _last > const Duration(milliseconds: 600);
    if (expired || (number != null && number != _number)) {
      _number = null;
      _readings = 0;
      _dates.clear();
      _holders.clear();
    }
    if (number == null || frame.numberChecksumValid != true) return null;
    if (_number == null) {
      _number = number;
      _first = elapsed;
    }
    _last = elapsed;
    _readings++;
    if (frame.expiry case final expiry?) {
      _dates.update(expiry, (count) => count + 1, ifAbsent: () => 1);
    }
    if (frame.holder case final holder?) {
      _holders.update(holder, (count) => count + 1, ifAbsent: () => 1);
    }

    final span = elapsed - _first;
    if (_readings < 3 || span < const Duration(milliseconds: 280)) return null;
    final expiry = _supportedValue(_dates);
    if (expiry == null && span < const Duration(milliseconds: 750)) return null;
    return CardScanFields(
      number: number,
      numberChecksumValid: true,
      expiry: expiry,
      holder: _supportedValue(_holders),
    );
  }

  // Leave conflicting or one-off values for manual entry.
  String? _supportedValue(Map<String, int> readings) =>
      readings.length == 1 && readings.values.single >= 2
      ? readings.keys.single
      : null;
}
