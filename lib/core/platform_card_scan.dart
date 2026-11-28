import 'security/platform_security.dart';

enum CardScanSource { camera, photos }

typedef CardScanLoader = Future<List<String>?> Function(CardScanSource source);

Future<List<String>?> scanCardWithVision(CardScanSource source) =>
    native.invokeListMethod<String>('scanCard', {'source': source.name});

Future<void> cancelVisionCardScan() =>
    native.invokeMethod<void>('cancelCardScan');
