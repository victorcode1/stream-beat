import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const String jsonCacheBoxName = 'content_cache';

/// Cache comun de la app; tambien la usa la pantalla de Almacenamiento para
/// saber cuanto ocupa ([JsonCache.sizeInBytes]) y vaciarla
/// ([JsonCache.clear]).
final jsonCacheProvider = Provider<JsonCache>((ref) => JsonCache());

/// Que se guarda y como se borra.
@immutable
class CacheKey {
  const CacheKey(
    this.name, {
    required this.version,
    this.tags = const {},
    this.privateTag,
  });

  /// Nombre unico. Solo se guarda su huella, nunca el texto.
  final String name;

  /// Formato de los datos: al cambiarlo, lo guardado antes se ignora.
  final int version;

  /// Grupos que se borran juntos con [JsonCache.removeTag].
  final Set<String> tags;

  /// Grupo cuyas entradas dejan de encontrarse al borrarlo, aunque el nombre
  /// se repita (p. ej. el mismo artista visto con otra cuenta).
  final String? privateTag;

  Set<String> get allTags => {...tags, ?privateTag};
}

class CacheEntry {
  const CacheEntry({required this.json, required this.savedAt});

  final String json;
  final DateTime savedAt;
}

/// Permiso para guardar el resultado de una peticion, tomado al empezarla.
/// Deja de valer si mientras tanto se borro la entrada (cierre de sesion,
/// historial) o se guardo algo pedido despues.
class CacheTicket {
  const CacheTicket._(this._key, this._id, this._removals, this._order);

  final CacheKey _key;
  final String _id;
  final int _removals;
  final int _order;
}

/// Cache pequena de JSON sobre una caja propia de Hive.
///
/// Es un atajo, nunca un requisito: si la caja no abre se guarda solo en
/// memoria y ningun metodo lanza. Con la caja abierta leer es inmediato, asi
/// que una pantalla puede pintar lo guardado en su primer cuadro.
class JsonCache {
  JsonCache({
    this.boxName = jsonCacheBoxName,
    this.maxEntries = 150,
    this.maxBytes = 4 * 1024 * 1024,
    this.maxEntryBytes = 512 * 1024,
    this.maxAge = const Duration(days: 60),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const _envelopeFormat = 1;
  static const _entryPrefix = 'e:';
  static const _usedPrefix = 'u:';
  static const _scopePrefix = 's:';
  static const _maxSessionEntries = 20;
  static const _openTimeout = Duration(seconds: 3);

  final String boxName;
  final int maxEntries;
  final int maxBytes;
  final int maxEntryBytes;
  final Duration maxAge;
  final DateTime Function() _clock;

  Box<dynamic>? _box;
  Future<void>? _opening;
  bool _unavailable = false;

  /// Indice de la caja, de lo menos a lo mas usado.
  final Map<String, _StoredEntry> _stored = {};

  /// Entradas que solo viven mientras la app esta abierta.
  final Map<String, _SessionEntry> _session = {};

  /// Identificador local al azar de cada grupo privado.
  final Map<String, String> _scopes = {};

  /// Lo que se borro antes de abrir la caja; se aplica al abrirla.
  final Set<String> _tagsToDrop = {};
  bool _dropAll = false;

  final Map<String, int> _tagRemovals = {};
  final Map<String, int> _lastWrite = {};
  int _clears = 0;
  int _order = 0;

  bool get _isOpen => _box?.isOpen ?? false;

  /// Ya se puede leer sin esperar.
  bool get isReady => _isOpen || _unavailable;

  /// Abre la caja la primera vez. Nunca lanza ni espera sin limite.
  Future<void> open() async {
    if (isReady) return;
    try {
      await (_opening ??= _load()).timeout(_openTimeout);
    } on TimeoutException {
      // Si termina de abrir mas tarde, se usa a partir de entonces.
      _unavailable = true;
    }
  }

  Future<void> _load() async {
    try {
      final box = await _openBox();
      await _readIndex(box);
      _box = box;
      _unavailable = false;
      await _applyLateRemovals();
    } catch (error) {
      debugPrint('Content cache is unavailable: ${error.runtimeType}');
      _unavailable = true;
    } finally {
      _opening = null;
    }
  }

  /// Borra lo que se pidio borrar mientras se leia la caja.
  Future<void> _applyLateRemovals() async {
    if (_dropAll) {
      _dropAll = false;
      await clear();
    }
    final tags = _tagsToDrop.toList();
    _tagsToDrop.clear();
    await Future.wait(tags.map(removeTag));
  }

  /// Una caja danada se borra y se crea otra vez: solo tiene copias de lo que
  /// se puede volver a pedir.
  Future<Box<dynamic>> _openBox() async {
    try {
      return await Hive.openBox<dynamic>(boxName);
    } catch (error) {
      debugPrint('Recreating the content cache: ${error.runtimeType}');
      await Hive.deleteBoxFromDisk(boxName);
      return Hive.openBox<dynamic>(boxName);
    }
  }

  Future<void> _readIndex(Box<dynamic> box) async {
    final droppedTags = _tagsToDrop.toSet();
    final isDropped = _dropAll;
    _tagsToDrop.clear();
    _dropAll = false;
    _stored.clear();
    if (isDropped) await box.clear();

    final useless = <dynamic>[];
    final found = <String, _StoredEntry>{};
    for (final key in box.keys) {
      if (key is String && key.startsWith(_scopePrefix)) {
        final tag = key.substring(_scopePrefix.length);
        final scope = box.get(key);
        if (droppedTags.contains(tag) || scope is! String) {
          useless.add(key);
        } else {
          _scopes[tag] = scope;
        }
      } else if (key is String && key.startsWith(_entryPrefix)) {
        final id = key.substring(_entryPrefix.length);
        final entry = _StoredEntry.tryRead(box.get(key));
        if (entry == null ||
            _isTooOld(entry.savedAt) ||
            entry.tags.any(droppedTags.contains)) {
          useless.add(key);
          continue;
        }
        final used = box.get('$_usedPrefix$id');
        entry.usedAtMs = used is int
            ? used
            : entry.savedAt.millisecondsSinceEpoch;
        found[id] = entry;
      } else if (key is! String || !key.startsWith(_usedPrefix)) {
        useless.add(key);
      }
    }
    for (final key in box.keys) {
      if (key is String &&
          key.startsWith(_usedPrefix) &&
          !found.containsKey(key.substring(_usedPrefix.length))) {
        useless.add(key);
      }
    }
    _stored.addEntries(
      found.entries.toList()
        ..sort((a, b) => a.value.usedAtMs.compareTo(b.value.usedAtMs)),
    );
    if (useless.isNotEmpty) await box.deleteAll(useless);
    await box.putAll({
      for (final MapEntry(:key, :value) in _scopes.entries)
        '$_scopePrefix$key': value,
    });
  }

  bool _isTooOld(DateTime savedAt) => _clock().difference(savedAt) > maxAge;

  /// Lo guardado para [key]; null si no hay, si esta danado o si es de otra
  /// version. Antes hay que esperar a [open] una vez.
  CacheEntry? read(CacheKey key) {
    final id = idOf(key);
    final session = _session.remove(id);
    if (session != null) {
      if (session.version != key.version) return null;
      _session[id] = session;
      return CacheEntry(json: session.json, savedAt: session.savedAt);
    }

    final stored = _isOpen ? _stored[id] : null;
    if (stored == null) return null;
    final json = _StoredEntry.jsonOf(_box!.get('$_entryPrefix$id'));
    if (json == null ||
        stored.version != key.version ||
        _isTooOld(stored.savedAt)) {
      unawaited(_deleteStored([id]));
      return null;
    }
    _markUsed(id, stored);
    return CacheEntry(json: json, savedAt: stored.savedAt);
  }

  /// Se llama al empezar una peticion; su resultado se guarda con [write].
  CacheTicket begin(CacheKey key) =>
      CacheTicket._(key, idOf(key), _removalsOf(key), ++_order);

  /// Guarda [json] si [ticket] sigue valiendo. Con [persist] en false queda
  /// solo en memoria hasta que se llame a [persistTag].
  Future<void> write(
    CacheTicket ticket,
    String json, {
    bool persist = true,
  }) async {
    final key = ticket._key;
    final id = ticket._id;
    final isStale =
        ticket._removals != _removalsOf(key) ||
        (_lastWrite[id] ?? 0) > ticket._order;
    // Los enlaces de audio y video caducan y van firmados: nunca se guardan.
    if (isStale || json.contains('googlevideo.com')) return;
    final size = utf8.encode(json).length;
    if (size > maxEntryBytes) return;

    _lastWrite[id] = ticket._order;
    _session.remove(id);
    final savedAt = _clock();
    if (!persist || !_isOpen) {
      _session[id] = _SessionEntry(
        json: json,
        savedAt: savedAt,
        version: key.version,
        tags: key.allTags,
      );
      if (_session.length > _maxSessionEntries) {
        _session.remove(_session.keys.first);
      }
      return;
    }
    await _store(
      id,
      json,
      _StoredEntry(
        version: key.version,
        savedAt: savedAt,
        tags: key.allTags,
        size: size,
      ),
    );
  }

  /// Pasa a disco lo que [write] dejo en memoria con [tag].
  Future<void> persistTag(String tag) async {
    if (!isReady) await open();
    if (!_isOpen) return;
    final ids = [
      for (final MapEntry(:key, :value) in _session.entries)
        if (value.tags.contains(tag)) key,
    ];
    for (final id in ids) {
      final entry = _session.remove(id);
      if (entry == null) continue;
      await _store(
        id,
        entry.json,
        _StoredEntry(
          version: entry.version,
          savedAt: entry.savedAt,
          tags: entry.tags,
          size: utf8.encode(entry.json).length,
        ),
      );
    }
  }

  Future<void> remove(CacheKey key) {
    final id = idOf(key);
    _session.remove(id);
    return _deleteStored([id]);
  }

  /// Borra todo lo de [tag]. Las peticiones que ya estaban en curso tampoco
  /// podran guardarse, desde el momento de la llamada.
  Future<void> removeTag(String tag) async {
    _tagRemovals[tag] = (_tagRemovals[tag] ?? 0) + 1;
    _session.removeWhere((_, entry) => entry.tags.contains(tag));
    _scopes.remove(tag);
    if (!_isOpen) {
      _tagsToDrop.add(tag);
      return open();
    }
    final ids = [
      for (final MapEntry(:key, :value) in _stored.entries)
        if (value.tags.contains(tag)) key,
    ];
    await _guard((box) async {
      ids.forEach(_stored.remove);
      await box.deleteAll([..._boxKeysOf(ids), '$_scopePrefix$tag']);
      // Hive deja lo borrado en el archivo hasta compactarlo.
      if (ids.isNotEmpty) await box.compact();
    });
  }

  /// Lo que ocupan las entradas guardadas en el dispositivo.
  Future<int> sizeInBytes() async {
    if (!isReady) await open();
    return _isOpen ? _storedBytes : 0;
  }

  /// Vacia la cache entera. No toca ningun dato del usuario.
  Future<void> clear() async {
    _clears++;
    _session.clear();
    _scopes.clear();
    if (!_isOpen) {
      _dropAll = true;
      return open();
    }
    _stored.clear();
    await _guard((box) => box.clear());
  }

  int get _storedBytes =>
      _stored.values.fold(0, (total, entry) => total + entry.size);

  int _removalsOf(CacheKey key) => key.allTags.fold(
    _clears,
    (total, tag) => total + (_tagRemovals[tag] ?? 0),
  );

  /// Huella con la que se guarda [key]; cambia al borrar su grupo privado.
  String idOf(CacheKey key) {
    final tag = key.privateTag;
    final scope = tag == null ? '' : _scopeOf(tag);
    return sha1.convert(utf8.encode('$scope|${key.name}')).toString();
  }

  String _scopeOf(String tag) {
    final known = _scopes[tag];
    if (known != null) return known;
    final scope = base64UrlEncode(Hive.generateSecureKey());
    _scopes[tag] = scope;
    unawaited(_guard((box) => box.put('$_scopePrefix$tag', scope)));
    return scope;
  }

  void _markUsed(String id, _StoredEntry entry) {
    entry.usedAtMs = _clock().millisecondsSinceEpoch;
    _stored
      ..remove(id)
      ..[id] = entry;
    unawaited(_guard((box) => box.put('$_usedPrefix$id', entry.usedAtMs)));
  }

  Future<void> _store(String id, String json, _StoredEntry entry) async {
    entry.usedAtMs = _clock().millisecondsSinceEpoch;
    _stored
      ..remove(id)
      ..[id] = entry;
    await _guard(
      (box) => box.putAll({
        '$_entryPrefix$id': entry.toBox(json),
        '$_usedPrefix$id': entry.usedAtMs,
      }),
    );
    await _evict();
  }

  /// Borra lo menos usado hasta volver a los limites.
  Future<void> _evict() async {
    var bytes = _storedBytes;
    var count = _stored.length;
    final evicted = <String>[];
    for (final MapEntry(:key, :value) in _stored.entries) {
      if (count <= maxEntries && bytes <= maxBytes) break;
      evicted.add(key);
      bytes -= value.size;
      count--;
    }
    if (evicted.isNotEmpty) await _deleteStored(evicted);
  }

  Future<void> _deleteStored(List<String> ids) {
    ids.forEach(_stored.remove);
    return _guard((box) => box.deleteAll(_boxKeysOf(ids)));
  }

  static List<String> _boxKeysOf(List<String> ids) => [
    for (final id in ids) ...['$_entryPrefix$id', '$_usedPrefix$id'],
  ];

  Future<void> _guard(Future<void> Function(Box<dynamic> box) action) async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    try {
      await action(box);
    } catch (error) {
      debugPrint('Content cache write failed: ${error.runtimeType}');
    }
  }
}

class _SessionEntry {
  const _SessionEntry({
    required this.json,
    required this.savedAt,
    required this.version,
    required this.tags,
  });

  final String json;
  final DateTime savedAt;
  final int version;
  final Set<String> tags;
}

/// Datos de una entrada de la caja, sin su JSON.
class _StoredEntry {
  _StoredEntry({
    required this.version,
    required this.savedAt,
    required this.tags,
    required this.size,
  });

  final int version;
  final DateTime savedAt;
  final Set<String> tags;
  final int size;
  int usedAtMs = 0;

  Map<String, Object> toBox(String json) => {
    'format': JsonCache._envelopeFormat,
    'version': version,
    'savedAt': savedAt.millisecondsSinceEpoch,
    'tags': tags.toList(),
    'json': json,
  };

  static String? jsonOf(Object? raw) {
    final json = raw is Map ? raw['json'] : null;
    return json is String ? json : null;
  }

  /// Null ante cualquier cosa inesperada.
  static _StoredEntry? tryRead(Object? raw) {
    if (raw is! Map || raw['format'] != JsonCache._envelopeFormat) return null;
    final version = raw['version'];
    final savedAt = raw['savedAt'];
    final tags = raw['tags'];
    final json = jsonOf(raw);
    if (version is! int || savedAt is! int || tags is! List || json == null) {
      return null;
    }
    return _StoredEntry(
      version: version,
      savedAt: DateTime.fromMillisecondsSinceEpoch(savedAt),
      tags: tags.whereType<String>().toSet(),
      size: utf8.encode(json).length,
    );
  }
}
