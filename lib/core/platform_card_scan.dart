import 'package:flutter/services.dart';

import 'card_scan.dart';
import 'security/platform_security.dart';

enum CardScanSource { live, camera, photos }

typedef CardScanLoader = Future<List<String>?> Function(CardScanSource source);

const _liveFrames = MethodChannel('dev.infobox/live-card-scan');
bool _liveScanActive = false;

Future<List<String>?> scanCardWithVision(CardScanSource source) async {
  final args = {'source': source.name};
  if (source != CardScanSource.live) {
    return native.invokeListMethod<String>('scanCard', args);
  }
  if (_liveScanActive) throw PlatformException(code: 'scanner_unavailable');
  _liveScanActive = true;
  final capture = LiveCardCapture();
  final clock = Stopwatch()..start();
  _liveFrames.setMethodCallHandler((call) async {
    if (call.method != 'frame' || call.arguments is! List) return null;
    final result = capture.observe(
      (call.arguments as List).cast<String>(),
      clock.elapsed,
    );
    if (result == null) return null;
    // Legacy photo and live scan results go through the same review UI.
    return [
      'CARD NO: ${result.number}',
      if (result.expiry case final expiry?) 'EXP $expiry',
      if (result.holder case final holder?) 'CARDHOLDER: $holder',
    ];
  });
  try {
    return await native.invokeListMethod<String>('scanCard', args);
  } finally {
    _liveFrames.setMethodCallHandler(null);
    _liveScanActive = false;
  }
}

Future<void> cancelVisionCardScan() =>
    native.invokeMethod<void>('cancelCardScan');
