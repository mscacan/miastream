import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/web_disk.dart';
import '../playback/media_entry.dart';
import '../playback/source_loader.dart';
import '../shell/shell_section.dart';
import 'user_source.dart';

/// Kütüphane boş başlar. Kaynak kullanıcı ekler.
const sourceRefreshDaily = 'daily';
const sourceRefreshWeekly = 'weekly';
const sourceRefreshMonthly = 'monthly';

const sourceRefreshLabels = {
  sourceRefreshDaily: 'Günlük',
  sourceRefreshWeekly: 'Haftalık',
  sourceRefreshMonthly: 'Aylık',
};

class UserLibrary extends ChangeNotifier {
  UserLibrary({SourceLoader? loader, Future<Directory> Function()? folder, DateTime Function()? now})
    : _loader = loader ?? const SourceLoader(),
      _folder = folder ?? getApplicationSupportDirectory,
      _now = now ?? DateTime.now;

  final SourceLoader _loader;
  final Future<Directory> Function() _folder;
  final DateTime Function() _now;
  final List<UserSource> _items = [];
  final Map<String, List<MediaEntry>> _entries = {};
  final Map<String, String> _errors = {};
  final Set<String> _loading = {};
  final Set<String> _favorites = {};
  String loadLabel = 'Bağlanıyor';
  int loadCount = 0;
  String _refresh = sourceRefreshWeekly;
  DateTime? _savedAt;
  Future<void>? _reloadJob;
  var _restored = false;
  var _disposed = false;

  SourceLoader get loader => _loader;

  List<UserSource> get items => List.unmodifiable(_items);

  bool get isLoading => _loading.isNotEmpty;

  String get refreshEvery => _refresh;

  String? get savedLabel {
    final at = _savedAt?.toLocal();
    if (at == null) {
      return null;
    }
    final day = at.day.toString().padLeft(2, '0');
    final month = at.month.toString().padLeft(2, '0');
    final hour = at.hour.toString().padLeft(2, '0');
    final minute = at.minute.toString().padLeft(2, '0');
    return '$day.$month.${at.year} $hour:$minute';
  }

  Future<void> get settled => _reloadJob ?? Future<void>.value();

  List<String> get messages => List.unmodifiable(_errors.values);

  List<MediaEntry> get entries => _all ??= List.unmodifiable([for (final list in _entries.values) ...list]);

  /// Her çizimde on binlerce kaydı yeniden süzmemek için bölüm başına saklanır.
  List<MediaEntry> entriesFor(ShellSection section) {
    return _bySection[section] ??= List.unmodifiable([
      for (final list in _entries.values)
        for (final entry in list)
          if (entry.section == section) entry,
    ]);
  }

  List<MediaEntry>? _all;
  final Map<ShellSection, List<MediaEntry>> _bySection = {};
  DateTime _lastPulse = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastChunkNotify = DateTime.fromMillisecondsSinceEpoch(0);

  void _catalogChanged() {
    _all = null;
    _bySection.clear();
  }

  void _chunkArrived({bool force = false}) {
    _catalogChanged();
    final now = DateTime.now();
    // Progressive yüklemede her parçada UI yenilemek 20k'da çökertiyor.
    if (!force && now.difference(_lastChunkNotify) < const Duration(milliseconds: 1200)) {
      return;
    }
    _lastChunkNotify = now;
    _notify();
  }

  bool isFavorite(String id) => _favorites.contains(id);

  int get favoriteCount => _favorites.length;

  List<MediaEntry> favoritesIn(ShellSection section) {
    return [
      for (final entry in entriesFor(section))
        if (_favorites.contains(entry.id)) entry,
    ];
  }

  void toggleFavorite(String id) {
    if (!_favorites.add(id)) {
      _favorites.remove(id);
    }
    _notify();
  }

  List<Map<String, String>> sourceBag() {
    return [
      for (final item in _items)
        {
          'id': item.id,
          'label': item.label,
          'kind': item.kind.name,
          'value': item.value,
          'username': item.username,
          'password': item.password,
          'mac': item.mac,
        },
    ];
  }

  Future<void> takeSources(List<UserSource> sources) async {
    for (final source in sources) {
      final exists = _items.any(
        (item) =>
            item.id == source.id ||
            (item.kind == source.kind &&
                item.value == source.value &&
                item.username == source.username &&
                item.mac == source.mac),
      );
      if (exists || !source.isComplete || source.id.trim().isEmpty) {
        continue;
      }
      await tryAdd(source);
    }
  }

  UserSource? sourceById(String id) {
    for (final source in _items) {
      if (source.id == id) {
        return source;
      }
    }
    return null;
  }

  Future<void> restore() async {
    if (_restored || _disposed) {
      return;
    }
    _restored = true;
    await _read();
    if (_disposed || _items.isEmpty) {
      return;
    }
    _notify();
    if (_shouldRefresh) {
      _reloadJob = _reloadSaved();
    }
  }

  Future<void> setRefreshEvery(String value) async {
    if (!sourceRefreshLabels.containsKey(value) || value == _refresh) {
      return;
    }
    _refresh = value;
    _notify();
    await _persist(catalog: false);
  }

  Future<void> refreshNow() {
    final job = _reloadSaved();
    _reloadJob = job;
    return job;
  }

  bool get _shouldRefresh {
    if (_items.isEmpty) {
      return false;
    }
    if (_items.any((item) => !_entries.containsKey(item.id))) {
      return true;
    }
    final at = _savedAt;
    if (at == null) {
      return true;
    }
    return _now().difference(at) >= _refreshSpan;
  }

  Duration get _refreshSpan {
    return switch (_refresh) {
      sourceRefreshDaily => const Duration(days: 1),
      sourceRefreshMonthly => const Duration(days: 30),
      _ => const Duration(days: 7),
    };
  }

  Future<void> _reloadSaved() async {
    var changed = false;
    for (final source in List<UserSource>.of(_items)) {
      if (await _reload(source)) {
        changed = true;
      }
    }
    if (!changed || _disposed) {
      return;
    }
    _savedAt = _now();
    await _persist();
  }

  Future<void> drop(String id) async {
    _items.removeWhere((item) => item.id == id);
    _entries.remove(id);
    _catalogChanged();
    _errors.remove(id);
    _notify();
    await _persist();
  }

  Future<String?> tryAdd(UserSource source) async {
    if (!source.isComplete) {
      return 'Eksik alan var.';
    }
    final stored = _stored(source);
    if (_items.every((item) => item.id != stored.id)) {
      _items.add(stored);
    }
    await _persist(catalog: false);
    _loading.add(stored.id);
    loadLabel = 'Bağlanıyor';
    loadCount = 0;
    _entries[stored.id] = [];
    _notify();
    final ready = Completer<String?>();
    var opened = false;

    void openOk() {
      if (opened || ready.isCompleted) {
        return;
      }
      opened = true;
      ready.complete(null);
    }

    () async {
      try {
        final entries = await _loader.load(
          stored,
          onPulse: _pulse,
          onChunk: (chunk) {
            if (_disposed || chunk.isEmpty) {
              return;
            }
            final bag = _entries.putIfAbsent(stored.id, () => <MediaEntry>[]);
            bag.addAll(chunk);
            _errors.remove(stored.id);
            final first = !opened;
            _chunkArrived(force: first);
            openOk();
          },
        );
        if (_disposed) {
          if (!ready.isCompleted) {
            ready.complete('Kaynak yanıt vermedi');
          }
          return;
        }
        _entries[stored.id] = entries;
        _catalogChanged();
        _errors.remove(stored.id);
        _savedAt = _now();
        await _persist();
        openOk();
      } on SourceLoadException catch (error) {
        _errors[stored.id] = error.message;
        if (!ready.isCompleted) {
          ready.complete(error.message);
        }
      } catch (_) {
        _errors[stored.id] = 'Kaynak yanıt vermedi';
        if (!ready.isCompleted) {
          ready.complete('Kaynak yanıt vermedi');
        }
      } finally {
        _loading.remove(stored.id);
        if (!_disposed) {
          _notify();
        }
      }
    }();

    return ready.future;
  }

  Future<bool> _reload(UserSource source) async {
    _loading.add(source.id);
    _notify();
    try {
      final bag = <MediaEntry>[];
      _entries[source.id] = bag;
      final entries = await _loader.load(
        source,
        onPulse: _pulse,
        onChunk: (chunk) {
          if (_disposed || chunk.isEmpty) {
            return;
          }
          bag.addAll(chunk);
          _chunkArrived();
        },
      );
      if (_disposed) {
        return false;
      }
      _entries[source.id] = entries;
      _catalogChanged();
      _errors.remove(source.id);
      return true;
    } on SourceLoadException catch (error) {
      _errors[source.id] = error.message;
      return false;
    } catch (_) {
      _errors[source.id] = 'Kaynak yanıt vermedi';
      return false;
    } finally {
      _loading.remove(source.id);
      if (!_disposed) {
        _notify();
      }
    }
  }

  Future<String?> _readText(String name) async {
    if (kIsWeb) {
      return WebDisk.read(name);
    }
    final dir = await _directory();
    final file = File('${dir.path}/$name');
    if (!await file.exists()) {
      return null;
    }
    return file.readAsString();
  }

  Future<void> _read() async {
    try {
      final body = await _readText('kaynaklar.json');
      if (body == null) {
        return;
      }
      final decoded = jsonDecode(body);
      final rows = decoded is List
          ? decoded
          : decoded is Map
          ? decoded['sources']
          : null;
      if (decoded is Map) {
        final refresh = decoded['refresh']?.toString();
        if (sourceRefreshLabels.containsKey(refresh)) {
          _refresh = refresh!;
        }
        final savedAt = decoded['savedAt']?.toString();
        if (savedAt != null) {
          _savedAt = DateTime.tryParse(savedAt);
        }
      }
      if (rows is List) {
        for (final item in rows) {
          if (item is! Map) {
            continue;
          }
          final source = _sourceFrom(item);
          if (source != null && _items.every((have) => have.id != source.id)) {
            _items.add(source);
          }
        }
      }
      final catalog = await _readText('katalog.json');
      if (catalog == null) {
        return;
      }
      final known = {for (final source in _items) source.id};
      final listed = await _away(_decodeCatalog, catalog);
      for (final entry in listed) {
        if (known.contains(entry.sourceId)) {
          _entries.putIfAbsent(entry.sourceId, () => []).add(entry);
        }
      }
      _catalogChanged();
    } catch (_) {}
  }

  Future<void> _persist({bool catalog = true}) async {
    try {
      final sources = jsonEncode({
        'refresh': _refresh,
        'savedAt': _savedAt?.toUtc().toIso8601String(),
        'sources': sourceBag(),
      });
      final body = catalog ? await _away(_encodeCatalog, entries) : null;
      if (kIsWeb) {
        WebDisk.write('kaynaklar.json', sources);
        if (body != null) {
          WebDisk.write('katalog.json', body);
        }
        return;
      }
      final dir = await _directory();
      await _writeAtomic(dir, 'kaynaklar.json', sources);
      if (body != null) {
        await _writeAtomic(dir, 'katalog.json', body);
      }
    } catch (_) {}
  }

  Future<Directory> _directory() async {
    final pending = _folder();
    final dir = Platform.environment.containsKey('FLUTTER_TEST')
        ? await pending.timeout(const Duration(seconds: 2))
        : await pending;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _writeAtomic(Directory dir, String name, String body) async {
    final file = File('${dir.path}/$name');
    final tmp = File('${dir.path}/$name.tmp');
    await tmp.writeAsString(body, flush: true);
    await tmp.rename(file.path);
  }

  /// Yükleme sayacı ekranı her adımda baştan çizdirmesin.
  void _pulse(String label, int count) {
    loadLabel = label;
    loadCount = count;
    final now = DateTime.now();
    if (now.difference(_lastPulse) < const Duration(milliseconds: 400)) {
      return;
    }
    _lastPulse = now;
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Ağır işi ayrı iş parçacığına verir. Widget testlerinin sahte saati
/// iş parçacığı yanıtını beklemez; orada aynı yerde çalışır.
Future<R> _away<Q, R>(R Function(Q) job, Q input) async {
  if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
    return job(input);
  }
  return compute(job, input);
}

List<MediaEntry> _decodeCatalog(String body) {
  final listed = jsonDecode(body);
  if (listed is! List) {
    return const [];
  }
  return [
    for (final item in listed)
      if (item is Map) ?mediaEntryFrom(item),
  ];
}

String _encodeCatalog(List<MediaEntry> entries) {
  return jsonEncode([for (final entry in entries) entry.toJson()]);
}

UserSource _stored(UserSource source) {
  return UserSource(
    id: source.id,
    label: source.label.trim(),
    kind: source.kind,
    value: source.value.trim(),
    username: source.username.trim(),
    password: source.password,
    mac: source.mac.trim(),
  );
}

UserSource? _sourceFrom(Map item) {
  final kindName = item['kind']?.toString();
  final kind = UserSourceKind.values.where((value) => value.name == kindName).firstOrNull;
  if (kind == null) {
    return null;
  }
  final source = UserSource(
    id: item['id']?.toString() ?? '',
    label: item['label']?.toString() ?? '',
    kind: kind,
    value: item['value']?.toString() ?? '',
    username: item['username']?.toString() ?? '',
    password: item['password']?.toString() ?? '',
    mac: item['mac']?.toString() ?? '',
  );
  if (!source.isComplete || source.id.trim().isEmpty) {
    return null;
  }
  return source;
}
