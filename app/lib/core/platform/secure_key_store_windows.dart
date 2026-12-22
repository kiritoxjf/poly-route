import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

File _secretFile(String dataDir, String key) {
  final safeKey = base64Url.encode(utf8.encode(key)).replaceAll('=', '');
  return File('$dataDir${Platform.pathSeparator}secure_$safeKey.bin');
}

String? readWindowsSecret(String dataDir, String key) {
  final file = _secretFile(dataDir, key);
  if (!file.existsSync()) return null;
  final plain = _dpapi(file.readAsBytesSync(), protect: false);
  return utf8.decode(plain);
}

void writeWindowsSecret(String dataDir, String key, String value) {
  final targetDir = Directory(dataDir);
  if (!targetDir.existsSync()) {
    targetDir.createSync(recursive: true);
  }
  final encrypted = _dpapi(utf8.encode(value), protect: true);
  _secretFile(dataDir, key).writeAsBytesSync(encrypted, flush: true);
}

void deleteWindowsSecret(String dataDir, String key) {
  final file = _secretFile(dataDir, key);
  if (file.existsSync()) {
    file.deleteSync();
  }
}

Uint8List _dpapi(List<int> input, {required bool protect}) {
  final inputBlob = calloc<CRYPT_INTEGER_BLOB>();
  final outputBlob = calloc<CRYPT_INTEGER_BLOB>();
  final inputBuffer = calloc<Uint8>(input.length);
  try {
    inputBuffer.asTypedList(input.length).setAll(0, input);
    inputBlob.ref
      ..cbData = input.length
      ..pbData = inputBuffer;

    final ok = protect
        ? CryptProtectData(
            inputBlob,
            PCWSTR(nullptr.cast<Utf16>()),
            nullptr,
            nullptr,
            0,
            outputBlob,
          ).value
        : CryptUnprotectData(
            inputBlob,
            nullptr,
            nullptr,
            nullptr,
            0,
            outputBlob,
          ).value;
    if (!ok) {
      throw StateError('DPAPI operation failed');
    }
    final output = Uint8List.fromList(
      outputBlob.ref.pbData.asTypedList(outputBlob.ref.cbData),
    );
    LocalFree(HLOCAL(outputBlob.ref.pbData.cast()));
    return output;
  } finally {
    calloc.free(inputBuffer);
    calloc.free(inputBlob);
    calloc.free(outputBlob);
  }
}
