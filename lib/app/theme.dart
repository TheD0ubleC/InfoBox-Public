import 'package:flutter/cupertino.dart';

import 'ui.dart';

CupertinoThemeData infoBoxTheme(String mode) {
  const text = TextStyle(
    fontFamily: 'InfoBox Sans',
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: CupertinoColors.label,
    letterSpacing: 0,
    height: 1.35,
  );
  return CupertinoThemeData(
    primaryColor: accent,
    brightness: mode == 'system'
        ? null
        : mode == 'dark'
        ? Brightness.dark
        : Brightness.light,
    textTheme: CupertinoTextThemeData(
      primaryColor: accent,
      textStyle: text,
      actionTextStyle: text.copyWith(color: accent),
      navTitleTextStyle: text.copyWith(fontWeight: FontWeight.w600),
      navLargeTitleTextStyle: text.copyWith(
        fontSize: 30,
        fontWeight: FontWeight.w700,
      ),
      navActionTextStyle: text.copyWith(color: accent),
      pickerTextStyle: text.copyWith(fontSize: 20),
      dateTimePickerTextStyle: text.copyWith(fontSize: 20),
    ),
  );
}
