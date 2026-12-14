import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Archivo con los mensajes de diagnostico de la app (`debugPrint`).
///
/// Sirve para revisar en el iPhone de pruebas fallos que solo pasan lejos de
/// la computadora, como el autoplay con datos moviles. Se lee con
/// `xcrun devicectl device copy from --domain-type appDataContainer`.
const playbackLogFileName = 'playback_log.txt';

const _maxBytes = 2 * 1024 * 1024;
const _keptBytes = 512 * 1024;
const _flushInterval = Duration(seconds: 2);

final _pending = StringBuffer();
File? _file;
Timer? _flushTimer;

Future<void> startPlaybackLog() async {
  if (_file != null) return;
  try {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/$playbackLogFileName');
    await _trim(file);
    _file = file;
  } catch (error) {
    debugPrint('Could not open the playback log: $error');
    return;
  }

  final consolePrint = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    consolePrint(message, wrapWidth: wrapWidth);
    if (message == null) return;
    _pending
      ..write(DateTime.now().toIso8601String())
      ..write(' ')
      ..writeln(message);
    _flushTimer ??= Timer(_flushInterval, _flush);
  };
  debugPrint('--- App started ---');
}

/// Conserva solo el final del archivo para que no crezca sin limite.
Future<void> _trim(File file) async {
  if (!await file.exists()) return;
  final length = await file.length();
  if (length <= _maxBytes) return;
  final raf = await file.open();
  try {
    await raf.setPosition(length - _keptBytes);
    final tail = await raf.read(_keptBytes);
    await file.writeAsBytes(tail);
  } finally {
    await raf.close();
  }
}

Future<void> _flush() async {
  _flushTimer = null;
  final file = _file;
  if (file == null || _pending.isEmpty) return;
  final text = _pending.toString();
  _pending.clear();
  try {
    await file.writeAsString(text, mode: FileMode.append, flush: true);
  } catch (_) {
    // Sin espacio o sin permiso: el diagnostico no debe romper la app.
  }
}
