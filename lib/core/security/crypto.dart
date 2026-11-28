import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

class VaultCipher {
  final _aes = AesGcm.with256bits();
  Future<Uint8List> encrypt(
    List<int> data,
    List<int> key, {
    List<int> aad = const [],
    List<int>? nonce,
  }) async {
    final box = await _aes.encrypt(
      data,
      secretKey: SecretKey(key),
      nonce: nonce ?? randomBytes(12),
      aad: aad,
    );
    return Uint8List.fromList([
      ...box.nonce,
      ...box.cipherText,
      ...box.mac.bytes,
    ]);
  }

  Future<Uint8List> decrypt(
    List<int> bytes,
    List<int> key, {
    List<int> aad = const [],
  }) async {
    if (bytes.length < 28) throw const FormatException('加密文件不完整');
    return Uint8List.fromList(
      await _aes.decrypt(
        SecretBox(
          bytes.sublist(12, bytes.length - 16),
          nonce: bytes.sublist(0, 12),
          mac: Mac(bytes.sublist(bytes.length - 16)),
        ),
        secretKey: SecretKey(key),
        aad: aad,
      ),
    );
  }
}

final localAad = utf8.encode('InfoBox.local.v1');
