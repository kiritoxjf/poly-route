import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:polyroute/core/platform/secure_key_store_windows.dart';

/// Platform-backed secure storage for the vault master key.
///
/// Android uses Android Keystore (AES-GCM), iOS uses Keychain, and Windows uses
/// DPAPI. Plaintext key material never touches disk on any supported platform.
class SecureKeyStore {
  const SecureKeyStore(this.dataDir);

  static const _channel = MethodChannel('polyroute/secure_key_store');
  final String dataDir;

  Future<String?> read(String key) async {
    if (Platform.isWindows) {
      return readWindowsSecret(dataDir, key);
    }
    if (Platform.isAndroid || Platform.isIOS) {
      return _channel.invokeMethod<String>('read', {'key': key});
    }
    throw UnsupportedError('secure storage is not supported on this platform');
  }

  Future<void> write(String key, String value) async {
    if (Platform.isWindows) {
      writeWindowsSecret(dataDir, key, value);
      return;
    }
    if (Platform.isAndroid || Platform.isIOS) {
      await _channel.invokeMethod<void>('write', {'key': key, 'value': value});
      return;
    }
    throw UnsupportedError('secure storage is not supported on this platform');
  }

  Future<void> delete(String key) async {
    if (Platform.isWindows) {
      deleteWindowsSecret(dataDir, key);
      return;
    }
    if (Platform.isAndroid || Platform.isIOS) {
      await _channel.invokeMethod<void>('delete', {'key': key});
      return;
    }
    throw UnsupportedError('secure storage is not supported on this platform');
  }
}

const _masterKeyName = 'polyroute_vault_master_key_v1';

Future<List<int>> loadOrCreateMasterKey(String dataDir) async {
  final store = SecureKeyStore(dataDir);
  final existing = await store.read(_masterKeyName);
  if (existing != null) {
    return base64Decode(existing);
  }
  final random = Random.secure();
  final key = List<int>.generate(32, (_) => random.nextInt(256));
  await store.write(_masterKeyName, base64Encode(key));
  return key;
}
