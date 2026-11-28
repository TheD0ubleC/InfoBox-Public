import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'crypto.dart';

const native = MethodChannel('dev.infobox/platform');

class DeviceAuthInfo {
  const DeviceAuthInfo({
    this.label = '解锁',
    this.available = false,
    this.biometric = false,
  });
  final String label;
  final bool available, biometric;
}

abstract interface class DeviceSecurity {
  bool get isSimulation;
  Future<Uint8List> unlockKey();
  Future<bool> authenticate();
  Future<DeviceAuthInfo> authenticationInfo();
  Future<void> cancelAuthentication();
  Future<void> copy(String value);
  Future<void> clearClipboard();
}

class PlatformSecurity implements DeviceSecurity {
  final _storage = const FlutterSecureStorage();
  Timer? _timer;
  String? _copied;
  @override
  bool get isSimulation => !Platform.isIOS;
  @override
  Future<DeviceAuthInfo> authenticationInfo() async {
    if (!Platform.isIOS) return const DeviceAuthInfo();
    final info = await native.invokeMapMethod<String, dynamic>(
      'authenticationInfo',
    );
    final biometric = info?['biometric'] == true;
    return DeviceAuthInfo(
      available: info?['available'] == true,
      biometric: biometric,
      label: biometric
          ? (info?['kind'] == 'face' ? 'Face ID' : 'Touch ID')
          : '设备验证',
    );
  }

  @override
  Future<void> cancelAuthentication() async {
    if (Platform.isIOS) await native.invokeMethod<void>('cancelAuthentication');
  }

  @override
  Future<Uint8List> unlockKey() async {
    if (Platform.isIOS) {
      return (await native.invokeMethod<Uint8List>('unlockKey'))!;
    }
    if (!Platform.isWindows) throw UnsupportedError('仅支持 iOS 与 Windows');
    var text = await _storage.read(key: 'infobox.development.device-key.v1');
    if (text == null) {
      text = base64Encode(randomBytes(32));
      await _storage.write(
        key: 'infobox.development.device-key.v1',
        value: text,
      );
    }
    return base64Decode(text);
  }

  @override
  Future<bool> authenticate() async => Platform.isIOS
      ? (await native.invokeMethod<bool>('authenticate') ?? false)
      : true;
  @override
  Future<void> copy(String value) async {
    if (Platform.isIOS) {
      await native.invokeMethod('copy', {'text': value});
      return;
    }
    await Clipboard.setData(ClipboardData(text: value));
    _copied = value;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 30), clearClipboard);
  }

  @override
  Future<void> clearClipboard() async {
    _timer?.cancel();
    if (Platform.isIOS) {
      await native.invokeMethod('clearClipboard');
      return;
    }
    final copied = _copied;
    _copied = null;
    if (copied != null &&
        (await Clipboard.getData('text/plain'))?.text == copied) {
      await Clipboard.setData(const ClipboardData(text: ''));
    }
  }
}
