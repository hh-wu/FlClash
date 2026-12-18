import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

const _replaceAttempts = 10;
const _replaceRetryDelay = Duration(milliseconds: 50);
const _privateFileMode = 0x180; // 0o600

typedef _ChmodMacNative = Int Function(Pointer<Utf8>, Uint16);
typedef _ChmodUnixNative = Int Function(Pointer<Utf8>, Uint32);
typedef _ChmodDart = int Function(Pointer<Utf8>, int);

final _ChmodDart? _posixChmod = _loadPosixChmod();

_ChmodDart? _loadPosixChmod() {
  if (Platform.isWindows) return null;
  final libc = DynamicLibrary.process();
  if (Platform.isMacOS) {
    return libc.lookupFunction<_ChmodMacNative, _ChmodDart>('chmod');
  }
  return libc.lookupFunction<_ChmodUnixNative, _ChmodDart>('chmod');
}

void _restrictFilePermissions(String path) {
  final chmod = _posixChmod;
  if (chmod == null) return;
  using((arena) {
    chmod(path.toNativeUtf8(allocator: arena), _privateFileMode);
  });
}

/// The prefix mihomo's `age.DecryptBytes` tells an encrypted config by.
const _ageArmorHeader = '-----BEGIN AGE ENCRYPTED FILE-----';

extension FileExt on File {
  Future<void> safeCopy(String newPath) async {
    if (!await exists()) {
      return;
    }
    final targetFile = File(newPath);
    if (!await targetFile.exists()) {
      await targetFile.create(recursive: true);
    }
    await copy(newPath);
  }

  Future<bool> get isAgeEncrypted async {
    final head = await openRead(
      0,
      _ageArmorHeader.length,
    ).expand((chunk) => chunk).toList();
    return String.fromCharCodes(head) == _ageArmorHeader;
  }

  Future<File> safeWriteAsString(String str) async {
    if (!await exists()) {
      await create(recursive: true);
    }
    return writeAsString(str);
  }

  Future<File> safeWriteAsBytes(List<int> bytes) async {
    if (!await exists()) {
      await create(recursive: true);
    }
    return writeAsBytes(bytes);
  }

  /// Writes to one file must not overlap: they share the temporary sibling.
  /// When [private] is true, Unix file mode is restricted to `0600` before
  /// replacing the target so secrets are not created world-readable.
  Future<void> writeAsStringAtomically(
    String content, {
    bool private = false,
  }) async {
    final temp = File('$path.$pid.tmp');
    try {
      await temp.parent.create(recursive: true);
      await temp.writeAsString(content, flush: true);
      if (private) {
        _restrictFilePermissions(temp.path);
      }
      await temp._renameRetryingWhileHeldOpen(path);
    } catch (_) {
      await temp.delete().then((_) {}, onError: (_) {});
      rethrow;
    }
  }

  Future<void> _renameRetryingWhileHeldOpen(String target) async {
    for (var attempt = 1; ; attempt++) {
      try {
        await rename(target);
        return;
      } on FileSystemException {
        if (attempt == _replaceAttempts) rethrow;
        await Future<void>.delayed(_replaceRetryDelay);
      }
    }
  }
}

extension FileSystemEntityExt on FileSystemEntity {
  Future<void> safeDelete({bool recursive = false}) async {
    if (!await exists()) {
      return;
    }
    await delete(recursive: recursive);
  }
}

Future<void> safeDeletePath(String path) async {
  final entity = switch (FileSystemEntity.typeSync(path)) {
    FileSystemEntityType.directory => Directory(path),
    _ => File(path),
  };
  await entity.safeDelete(recursive: true);
}
