import 'dart:async';

/// Priority is used only when choosing an idle engine to evict.
/// Active engines are never evicted.
enum MichaelEnginePriority { background, normal, interactive }

class MichaelEngineResourceException implements Exception {
  const MichaelEngineResourceException(this.message);
  final String message;

  @override
  String toString() => 'MichaelEngineResourceException: $message';
}

class MichaelEngineSpec {
  const MichaelEngineSpec({
    required this.id,
    required this.estimatedMemoryMb,
    required this.heavy,
    required this.onLoad,
    required this.onUnload,
    this.priority = MichaelEnginePriority.normal,
  });

  final String id;
  final int estimatedMemoryMb;
  final bool heavy;
  final MichaelEnginePriority priority;
  final Future<void> Function() onLoad;
  final Future<void> Function() onUnload;
}

class MichaelEngineResourceSnapshot {
  const MichaelEngineResourceSnapshot({
    required this.id,
    required this.loaded,
    required this.activeLeases,
    required this.estimatedMemoryMb,
    required this.heavy,
    required this.priority,
  });

  final String id;
  final bool loaded;
  final int activeLeases;
  final int estimatedMemoryMb;
  final bool heavy;
  final MichaelEnginePriority priority;
}

/// Serializes engine lifecycle changes, enforces a memory budget and limits
/// concurrently leased heavy engines. Memory figures are estimates supplied
/// by the engine adapter; Android process memory must still be profiled.
class MichaelEngineResourceManager {
  MichaelEngineResourceManager({
    int maxEstimatedMemoryMb = 512,
    int maxConcurrentHeavyEngines = 1,
  })  : _maxEstimatedMemoryMb = maxEstimatedMemoryMb,
        _maxConcurrentHeavyEngines = maxConcurrentHeavyEngines {
    if (maxEstimatedMemoryMb < 1 || maxConcurrentHeavyEngines < 1) {
      throw ArgumentError('Engine resource limits must be positive.');
    }
  }

  int _maxEstimatedMemoryMb;
  int _maxConcurrentHeavyEngines;

  int get maxEstimatedMemoryMb => _maxEstimatedMemoryMb;
  int get maxConcurrentHeavyEngines => _maxConcurrentHeavyEngines;

  /// Applies conservative device-derived limits. Existing active leases are
  /// never interrupted; the lower ceiling applies to subsequent acquisitions.
  void configureForDevice({
    required int memoryBudgetMb,
    required int maxHeavyEngines,
  }) {
    _ensureOpen();
    if (memoryBudgetMb < 1 || maxHeavyEngines < 1) {
      throw ArgumentError('Device resource limits must be positive.');
    }
    _maxEstimatedMemoryMb = memoryBudgetMb;
    _maxConcurrentHeavyEngines = maxHeavyEngines;
  }
  final Map<String, _EngineEntry> _entries = {};
  Future<void> _mutationTail = Future<void>.value();
  int _clock = 0;
  bool _closed = false;

  int get estimatedLoadedMemoryMb => _entries.values
      .where((entry) => entry.loaded)
      .fold(0, (total, entry) => total + entry.spec.estimatedMemoryMb);

  int get activeHeavyEngines => _entries.values
      .where((entry) => entry.spec.heavy && entry.activeLeases > 0)
      .length;

  List<MichaelEngineResourceSnapshot> get snapshot =>
      List.unmodifiable(_entries.values.map((entry) =>
          MichaelEngineResourceSnapshot(
            id: entry.spec.id,
            loaded: entry.loaded,
            activeLeases: entry.activeLeases,
            estimatedMemoryMb: entry.spec.estimatedMemoryMb,
            heavy: entry.spec.heavy,
            priority: entry.spec.priority,
          )));

  void register(MichaelEngineSpec spec) {
    _ensureOpen();
    if (!RegExp(r'^[a-zA-Z0-9._-]{1,96}$').hasMatch(spec.id) ||
        spec.estimatedMemoryMb < 1 ||
        spec.estimatedMemoryMb > 1024 * 1024) {
      throw ArgumentError('Invalid engine specification.');
    }
    if (_entries.containsKey(spec.id)) {
      throw ArgumentError('Engine already registered: ${spec.id}');
    }
    _entries[spec.id] = _EngineEntry(spec);
  }

  Future<MichaelEngineLease> acquire(String engineId) =>
      _serialize(() async {
        _ensureOpen();
        final entry = _entries[engineId];
        if (entry == null) {
          throw MichaelEngineResourceException(
            'Engine is not registered: $engineId',
          );
        }

        if (entry.spec.heavy &&
            entry.activeLeases == 0 &&
            activeHeavyEngines >= maxConcurrentHeavyEngines) {
          throw const MichaelEngineResourceException(
            'سقف موتورهای سنگین هم‌زمان پر است؛ ابتدا موتور فعال را آزاد کنید.',
          );
        }

        if (!entry.loaded) {
          await _makeMemoryRoom(entry.spec.estimatedMemoryMb,
              excluding: entry);
          try {
            await entry.spec.onLoad();
            entry.loaded = true;
          } catch (_) {
            entry.loaded = false;
            rethrow;
          }
        }

        entry.activeLeases++;
        entry.lastUsed = ++_clock;
        return MichaelEngineLease._(this, engineId);
      });

  Future<void> unregister(String engineId) => _serialize(() async {
        final entry = _entries[engineId];
        if (entry == null) return;
        if (entry.activeLeases > 0) {
          throw MichaelEngineResourceException(
            'Cannot unregister an engine with active leases: $engineId',
          );
        }
        if (entry.loaded) {
          await entry.spec.onUnload();
          entry.loaded = false;
        }
        _entries.remove(engineId);
      });

  Future<void> release(String engineId) => _serialize(() async {
        final entry = _entries[engineId];
        if (entry == null || entry.activeLeases == 0) return;
        entry.activeLeases--;
        entry.lastUsed = ++_clock;
      });

  Future<void> unloadIdleEngines() => _serialize(() async {
        final idle = _entries.values
            .where((entry) => entry.loaded && entry.activeLeases == 0)
            .toList()
          ..sort(_evictionOrder);
        for (final entry in idle) {
          await entry.spec.onUnload();
          entry.loaded = false;
        }
      });

  Future<void> close() => _serialize(() async {
        final active = _entries.values.where((entry) => entry.activeLeases > 0);
        if (active.isNotEmpty) {
          throw const MichaelEngineResourceException(
            'Cannot close resource manager while engines are leased.',
          );
        }
        for (final entry in _entries.values.where((item) => item.loaded)) {
          await entry.spec.onUnload();
          entry.loaded = false;
        }
        _entries.clear();
        _closed = true;
      });

  Future<void> _makeMemoryRoom(
    int requiredMb, {
    required _EngineEntry excluding,
  }) async {
    if (requiredMb > maxEstimatedMemoryMb) {
      throw const MichaelEngineResourceException(
        'برآورد حافظهٔ موتور از بودجهٔ کل مایکل بیشتر است.',
      );
    }
    final candidates = _entries.values
        .where((entry) =>
            !identical(entry, excluding) &&
            entry.loaded &&
            entry.activeLeases == 0)
        .toList()
      ..sort(_evictionOrder);

    var projected = estimatedLoadedMemoryMb;
    for (final candidate in candidates) {
      if (projected + requiredMb <= maxEstimatedMemoryMb) break;
      await candidate.spec.onUnload();
      candidate.loaded = false;
      projected -= candidate.spec.estimatedMemoryMb;
    }
    if (projected + requiredMb > maxEstimatedMemoryMb) {
      throw const MichaelEngineResourceException(
        'حافظهٔ کافی نیست؛ موتورهای فعال قابل تخلیه نیستند.',
      );
    }
  }

  int _evictionOrder(_EngineEntry a, _EngineEntry b) {
    final priority = a.spec.priority.index.compareTo(b.spec.priority.index);
    if (priority != 0) return priority;
    return a.lastUsed.compareTo(b.lastUsed);
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _mutationTail = _mutationTail.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  void _ensureOpen() {
    if (_closed) {
      throw const MichaelEngineResourceException(
        'Engine resource manager is closed.',
      );
    }
  }
}

class MichaelEngineLease {
  MichaelEngineLease._(this._manager, this.engineId);

  final MichaelEngineResourceManager _manager;
  final String engineId;
  bool _released = false;

  Future<void> release() async {
    if (_released) return;
    _released = true;
    await _manager.release(engineId);
  }
}

class _EngineEntry {
  _EngineEntry(this.spec);

  final MichaelEngineSpec spec;
  bool loaded = false;
  int activeLeases = 0;
  int lastUsed = 0;
}
