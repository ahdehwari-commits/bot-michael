import 'package:flutter_test/flutter_test.dart';

import '../lib/services/michael_engine_resource_manager.dart';

void main() {
  group('MichaelEngineResourceManager', () {
    test('updates limits from detected device without interrupting leases', () async {
      final manager = MichaelEngineResourceManager(
        maxEstimatedMemoryMb: 512,
        maxConcurrentHeavyEngines: 2,
      );
      manager.configureForDevice(memoryBudgetMb: 384, maxHeavyEngines: 1);
      expect(manager.maxEstimatedMemoryMb, 384);
      expect(manager.maxConcurrentHeavyEngines, 1);
      manager.register(MichaelEngineSpec(
        id: 'small-engine',
        estimatedMemoryMb: 300,
        heavy: false,
        onLoad: () async {},
        onUnload: () async {},
      ));
      manager.register(MichaelEngineSpec(
        id: 'large-engine',
        estimatedMemoryMb: 100,
        heavy: false,
        onLoad: () async {},
        onUnload: () async {},
      ));
      final lease = await manager.acquire('small-engine');
      await expectLater(
        manager.acquire('large-engine'),
        throwsA(isA<MichaelEngineResourceException>()),
      );
      await lease.release();
      await manager.close();
    });

    test('enforces one active heavy engine', () async {
      final manager = MichaelEngineResourceManager(
        maxEstimatedMemoryMb: 700,
        maxConcurrentHeavyEngines: 1,
      );
      var loads = 0;
      manager.register(MichaelEngineSpec(
        id: 'llm',
        estimatedMemoryMb: 400,
        heavy: true,
        onLoad: () async { loads++; },
        onUnload: () async {},
      ));
      manager.register(MichaelEngineSpec(
        id: 'vision',
        estimatedMemoryMb: 180,
        heavy: true,
        onLoad: () async { loads++; },
        onUnload: () async {},
      ));

      final lease = await manager.acquire('llm');
      await expectLater(
        manager.acquire('vision'),
        throwsA(isA<MichaelEngineResourceException>()),
      );
      await lease.release();
      final visionLease = await manager.acquire('vision');
      expect(loads, 2);
      await visionLease.release();
      await manager.close();
    });

    test('evicts least important idle engines to fit memory budget', () async {
      final unloaded = <String>[];
      final manager = MichaelEngineResourceManager(
        maxEstimatedMemoryMb: 500,
        maxConcurrentHeavyEngines: 2,
      );
      void add(String id, int mb, MichaelEnginePriority priority) {
        manager.register(MichaelEngineSpec(
          id: id,
          estimatedMemoryMb: mb,
          heavy: false,
          priority: priority,
          onLoad: () async {},
          onUnload: () async => unloaded.add(id),
        ));
      }

      add('background-model', 300, MichaelEnginePriority.background);
      add('interactive-model', 250, MichaelEnginePriority.interactive);
      final a = await manager.acquire('background-model');
      await a.release();
      final b = await manager.acquire('interactive-model');
      await b.release();

      expect(unloaded, ['background-model']);
      expect(manager.estimatedLoadedMemoryMb, 250);
      await manager.close();
    });

    test('never evicts an engine while a lease is active', () async {
      final manager = MichaelEngineResourceManager(
        maxEstimatedMemoryMb: 300,
      );
      manager.register(MichaelEngineSpec(
        id: 'active',
        estimatedMemoryMb: 220,
        heavy: false,
        onLoad: () async {},
        onUnload: () async {},
      ));
      manager.register(MichaelEngineSpec(
        id: 'next',
        estimatedMemoryMb: 150,
        heavy: false,
        onLoad: () async {},
        onUnload: () async {},
      ));

      final active = await manager.acquire('active');
      await expectLater(
        manager.acquire('next'),
        throwsA(isA<MichaelEngineResourceException>()),
      );
      expect(manager.snapshot.singleWhere((item) => item.id == 'active').loaded, isTrue);
      await active.release();
      final next = await manager.acquire('next');
      expect(manager.snapshot.singleWhere((item) => item.id == 'active').loaded, isFalse);
      await next.release();
      await manager.close();
    });

    test('releases leases idempotently and unloads on close', () async {
      var unloads = 0;
      final manager = MichaelEngineResourceManager();
      manager.register(MichaelEngineSpec(
        id: 'asr',
        estimatedMemoryMb: 80,
        heavy: false,
        onLoad: () async {},
        onUnload: () async { unloads++; },
      ));
      final lease = await manager.acquire('asr');
      await lease.release();
      await lease.release();
      await manager.close();
      expect(unloads, 1);
    });
  });
}
