import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

Stream<Offset> cardMotion() {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
    return const Stream.empty();
  }
  return const EventChannel('dev.infobox/card-motion')
      .receiveBroadcastStream()
      .where((event) {
        return event is List &&
            event.length == 2 &&
            event.every((value) => value is num && value.isFinite);
      })
      .map(
        (event) => Offset(
          (event[0] as num).toDouble().clamp(-1.0, 1.0),
          (event[1] as num).toDouble().clamp(-1.0, 1.0),
        ),
      );
}
