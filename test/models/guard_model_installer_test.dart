import 'dart:async';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sycore_guard/sycore_guard.dart';

void main() {
  group('GuardModelInstaller', () {
    test(
      'refuses an unsupported device without touching the manager',
      () async {
        final manager = _FakeModelManager();
        final installer = GuardModelInstaller(
          manager: manager,
          deviceSupportCheck: () async => false,
        );

        final events = await installer.installAndActivate().toList();

        expect(events, hasLength(1));
        expect(events.single.status, GuardInstallStatus.error);
        expect(events.single.progress, 0);
        expect(events.single.message, contains('not supported'));
        expect(manager.installCalls, 0);
      },
    );

    test('treats a throwing device check as unsupported', () async {
      final manager = _FakeModelManager();
      final installer = GuardModelInstaller(
        manager: manager,
        deviceSupportCheck: () =>
            Future<bool>.error(StateError('device probe failed')),
      );

      expect(await installer.isSupportedDevice(), isFalse);
      final events = await installer.installAndActivate().toList();
      expect(events.single.status, GuardInstallStatus.error);
      expect(manager.installCalls, 0);
    });

    test('reports downloading, verifying, activating, and ready', () async {
      final manager = _FakeModelManager();
      final installer = GuardModelInstaller(
        manager: manager,
        deviceSupportCheck: () async => true,
      );

      final events = await installer.installAndActivate().toList();

      expect(events.map((event) => event.status), [
        GuardInstallStatus.downloading,
        GuardInstallStatus.downloading,
        GuardInstallStatus.downloading,
        GuardInstallStatus.verifying,
        GuardInstallStatus.activating,
        GuardInstallStatus.ready,
      ]);
      expect(events.first.progress, 0);
      expect(events.last.progress, 1);
      expect(events.last.isTerminal, isTrue);
      expect(
        events.map((event) => event.progress).toList(),
        orderedEquals([...events.map((event) => event.progress)]..sort()),
      );
      expect(manager.installCalls, 1);
      expect(manager.lastUrl, GuardModelInstaller.defaultModelUrl);
      expect(manager.lastModelId, GuardModelInstaller.defaultModelId);
      expect(manager.lastModelType, ModelType.qwen3);
      expect(manager.lastFileType, ModelFileType.litertlm);
      expect(
        manager.lastExpectedSize,
        GuardModelInstaller.defaultModelSizeBytes,
      );
      expect(await installer.isInstalled(), isTrue);
    });

    test('is idempotent when the model is installed and active', () async {
      final manager = _FakeModelManager(installed: true, active: true);
      final installer = GuardModelInstaller(
        manager: manager,
        deviceSupportCheck: () async => true,
      );

      final events = await installer.installAndActivate().toList();

      expect(events.map((event) => event.status), [
        GuardInstallStatus.verifying,
        GuardInstallStatus.activating,
        GuardInstallStatus.ready,
      ]);
      expect(events.last.progress, 1);
      expect(manager.installCalls, 0);
    });

    test('reactivates an installed but inactive model', () async {
      final manager = _FakeModelManager(installed: true, active: false);
      final installer = GuardModelInstaller(
        manager: manager,
        deviceSupportCheck: () async => true,
      );

      expect(await installer.isInstalled(), isFalse);
      final events = await installer.installAndActivate().toList();

      expect(events.last.status, GuardInstallStatus.ready);
      expect(manager.installCalls, 1);
      expect(await installer.isInstalled(), isTrue);
    });

    test('reports a network interruption and never reports ready', () async {
      final manager = _FakeModelManager(
        installBehavior: (manager) async {
          manager.reportProgress(10);
          throw Exception('network down');
        },
      );
      final installer = GuardModelInstaller(
        manager: manager,
        deviceSupportCheck: () async => true,
      );

      final events = await installer.installAndActivate().toList();

      expect(
        events.any((event) => event.status == GuardInstallStatus.ready),
        isFalse,
      );
      expect(events.last.status, GuardInstallStatus.error);
      expect(events.last.message, contains('network down'));
      expect(events.last.progress, greaterThan(0));
      expect(manager.installCalls, 1);
    });

    test(
      'requires the installed file to be active when reporting ready',
      () async {
        final manager = _FakeModelManager(installLeavesInactive: true);
        final installer = GuardModelInstaller(
          manager: manager,
          deviceSupportCheck: () async => true,
        );

        final events = await installer.installAndActivate().toList();

        expect(events.last.status, GuardInstallStatus.error);
        expect(events.last.message, contains('not the active'));
      },
    );

    test('isInstalled swallows manager failures as false', () async {
      final manager = _FakeModelManager(isInstalledThrows: true);
      final installer = GuardModelInstaller(
        manager: manager,
        deviceSupportCheck: () async => true,
      );

      expect(await installer.isInstalled(), isFalse);
    });

    test('passes a custom URL, id, and expected size to the manager', () async {
      final manager = _FakeModelManager();
      final installer = GuardModelInstaller(
        modelUrl: 'https://example.com/models/custom.litertlm',
        modelId: 'custom-model.litertlm',
        expectedSizeBytes: 42,
        manager: manager,
        deviceSupportCheck: () async => true,
      );

      await installer.installAndActivate().drain<void>();

      expect(installer.modelId, 'custom-model');
      expect(manager.lastUrl, 'https://example.com/models/custom.litertlm');
      expect(manager.lastModelId, 'custom-model');
      expect(manager.lastExpectedSize, 42);
    });

    test('omits the size check for a custom source', () async {
      final manager = _FakeModelManager();
      final installer = GuardModelInstaller(
        modelUrl: 'https://example.com/models/custom.litertlm',
        modelId: 'custom-model',
        manager: manager,
        deviceSupportCheck: () async => true,
      );

      await installer.installAndActivate().drain<void>();

      expect(manager.lastExpectedSize, isNull);
    });

    test('rejects invalid sources before a download can start', () {
      expect(
        () => GuardModelInstaller(modelUrl: 'http://example.com/model'),
        throwsArgumentError,
      );
      expect(() => GuardModelInstaller(modelId: '   '), throwsArgumentError);
    });

    test(
      'uninstall deletes an installed model and is a no-op otherwise',
      () async {
        final manager = _FakeModelManager(installed: true, active: true);
        final installer = GuardModelInstaller(
          manager: manager,
          deviceSupportCheck: () async => true,
        );

        await installer.uninstall();
        expect(manager.uninstallCalls, 1);
        expect(await installer.isInstalled(), isFalse);

        await installer.uninstall();
        expect(manager.uninstallCalls, 1);
      },
    );

    test('a second concurrent install is refused', () async {
      final gate = Completer<void>();
      final manager = _FakeModelManager(
        installBehavior: (manager) async {
          await gate.future;
          manager.installed = true;
          manager.active = true;
        },
      );
      final installer = GuardModelInstaller(
        manager: manager,
        deviceSupportCheck: () async => true,
      );

      final firstEvents = <GuardInstallProgress>[];
      final firstDone = Completer<void>();
      final subscription = installer.installAndActivate().listen(
        firstEvents.add,
        onDone: firstDone.complete,
      );
      await pumpEventQueue();
      expect(manager.installCalls, 1);

      final second = await installer.installAndActivate().toList();
      expect(second.single.status, GuardInstallStatus.error);
      expect(second.single.message, contains('already running'));

      gate.complete();
      await firstDone.future;
      await subscription.cancel();
      expect(firstEvents.last.status, GuardInstallStatus.ready);
      expect(manager.installCalls, 1);
    });

    test('the default source is a pinned https Qwen3 .litertlm file', () {
      final uri = Uri.parse(GuardModelInstaller.defaultModelUrl);

      expect(uri.scheme, 'https');
      expect(uri.path, endsWith('/Qwen3-0.6B.litertlm'));
      expect(uri.path, contains('8d42ab5f1db14cad987fac57aeb17d070f9e180d'));
      expect(GuardModelInstaller.defaultModelId, 'Qwen3-0.6B');
      expect(GuardModelInstaller.defaultModelSizeBytes, 613722264);
    });
  });
}

class _FakeModelManager implements GuardModelManager {
  _FakeModelManager({
    this.installed = false,
    this.active = false,
    this.installLeavesInactive = false,
    this.isInstalledThrows = false,
    this.installBehavior,
  });

  bool installed;
  bool active;
  final bool installLeavesInactive;
  final bool isInstalledThrows;
  final Future<void> Function(_FakeModelManager manager)? installBehavior;

  int installCalls = 0;
  int uninstallCalls = 0;
  String? lastUrl;
  String? lastModelId;
  ModelType? lastModelType;
  ModelFileType? lastFileType;
  int? lastExpectedSize;
  void Function(int percent)? _onProgress;

  void reportProgress(int percent) => _onProgress?.call(percent);

  @override
  Future<bool> isInstalled(String modelId) async {
    if (isInstalledThrows) throw StateError('repository unavailable');
    return installed;
  }

  @override
  bool isActive(String modelId) => active;

  @override
  Future<void> installAndActivate({
    required String modelUrl,
    required String modelId,
    required ModelType modelType,
    required ModelFileType fileType,
    int? expectedSizeBytes,
    required void Function(int percent) onProgress,
  }) async {
    installCalls++;
    lastUrl = modelUrl;
    lastModelId = modelId;
    lastModelType = modelType;
    lastFileType = fileType;
    lastExpectedSize = expectedSizeBytes;
    _onProgress = onProgress;

    final behavior = installBehavior;
    if (behavior != null) {
      await behavior(this);
      return;
    }

    onProgress(0);
    onProgress(50);
    onProgress(100);
    installed = true;
    if (!installLeavesInactive) active = true;
  }

  @override
  Future<void> uninstall(String modelId) async {
    uninstallCalls++;
    installed = false;
    active = false;
  }
}
