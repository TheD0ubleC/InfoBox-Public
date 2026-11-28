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
    r'^(?:name\s+on\s+card|card\s*holder(?:\s*name)?|持卡人(?:姓名)?)(?:\s*:\s*|\s+|$)',
    caseSensitive: false,
  );
  static final _name = RegExp(
    r"^[\p{L}\p{M}][\p{L}\p{M} .'’·-]{1,55}$",
    unicode: true,
  );

  factory CardScanFields.fromLines(Iterable<String> recognizedLines) {
    final validNumbers = <String>{}, failedNumbers = <String>{};
    final dates = <String>{}, labelledDates = <String>{};
    final names = <String>{};
    var nextHolder = false, nextExpiry = false, nextStart = false;
    for (final raw in recognizedLines.take(80)) {
      final line = _normalize(raw);
      if (line.isEmpty || line.length > 250) continue;
      // OCR may place the expiry on the same row. Keep its month out of the PAN.
      final withoutDates = line.replaceAll(_date, '|');
      for (final run in _numberRun.allMatches(withoutDates)) {
        final number = run.group(0)!.replaceAll(RegExp(r'[^0-9]'), '');
        if (number.length >= 12 && number.length <= 19) {
          (_validNumber(number) ? validNumbers : failedNumbers).add(number);
        }
      }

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
            !_expiryLabel.hasMatch(name) &&
            !_startLabel.hasMatch(name)) {
          names.add(name);
        }
        nextHolder = holderLabel != null && name.isEmpty;
      }
    }
    final number = _unique(validNumbers.isEmpty ? failedNumbers : validNumbers);
    return CardScanFields(
      number: number,
      numberChecksumValid: number == null
          ? null
          : validNumbers.contains(number),
      expiry: _unique(labelledDates.isEmpty ? dates : labelledDates),
      holder: _unique(names),
    );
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
