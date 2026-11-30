import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';

import 'device_support.dart';

/// The phase reported by [GuardModelInstaller.installAndActivate].
enum GuardInstallStatus {
  /// Bytes are arriving from [GuardModelInstaller.modelUrl].
  downloading,

  /// The download finished and `flutter_edge_ai` is checking the file.
  verifying,

  /// The installed file is being made the active inference model.
  activating,

  /// The model is installed, active, and ready for `OnDeviceGuard.open()`.
  ready,

  /// The install stopped. [GuardInstallProgress.message] explains why.
  error,
}

/// One event from [GuardModelInstaller.installAndActivate].
@immutable
class GuardInstallProgress {
  const GuardInstallProgress({
    required this.status,
    required this.progress,
    this.message,
  });

  /// The current phase.
  final GuardInstallStatus status;

  /// Monotonic completion in the range `0.0`–`1.0`.
  final double progress;

  /// A host-readable explanation, set for [GuardInstallStatus.error].
  final String? message;

  /// Whether this event ends the stream.
  bool get isTerminal =>
      status == GuardInstallStatus.ready || status == GuardInstallStatus.error;

  @override
  String toString() =>
      'GuardInstallProgress(${status.name}, '
      '${(progress * 100).toStringAsFixed(1)}%'
      '${message == null ? '' : ', $message'})';
}

/// The model-management operations [GuardModelInstaller] needs.
///
/// `flutter_edge_ai`'s installation API is static, so this seam keeps the
/// installer unit-testable without an engine or network. The default
/// implementation is [FlutterEdgeAiModelManager].
abstract interface class GuardModelManager {
  /// Whether [modelId]'s file is installed on this device.
  Future<bool> isInstalled(String modelId);

  /// Whether [modelId] is the active inference model, as `open()` requires.
  bool isActive(String modelId);

  /// Downloads if needed, validates, and activates [modelId].
  ///
  /// [onProgress] receives `flutter_edge_ai`'s download percentage, 0–100.
  Future<void> installAndActivate({
    required String modelUrl,
    required String modelId,
    required ModelType modelType,
    required ModelFileType fileType,
    int? expectedSizeBytes,
    required void Function(int percent) onProgress,
  });

  /// Deletes the model files and clears its record.
  Future<void> uninstall(String modelId);
}

/// [GuardModelManager] backed by the installed `flutter_edge_ai` package.
class FlutterEdgeAiModelManager implements GuardModelManager {
  const FlutterEdgeAiModelManager();

  @override
  Future<bool> isInstalled(String modelId) =>
      FlutterEdgeAi.isModelInstalled(modelId);

  @override
  bool isActive(String modelId) =>
      FlutterEdgeAi.activeModelSpec?.name == modelId;

  @override
  Future<void> installAndActivate({
    required String modelUrl,
    required String modelId,
    required ModelType modelType,
    required ModelFileType fileType,
    int? expectedSizeBytes,
    required void Function(int percent) onProgress,
  }) async {
    final extension = _extensionFor(fileType);
    final filename = modelId.endsWith(extension)
        ? modelId
        : '$modelId$extension';
    // `install(activate: true)` is idempotent: an already-installed file is
    // checked and re-activated, while a new one is downloaded first. The
    // explicit filename makes `isModelInstalled`/`uninstallModel` use
    // [modelId] rather than the URL's file name.
    await FlutterEdgeAi.installModel(modelType: modelType, fileType: fileType)
        .fromNetwork(
          modelUrl,
          filename: filename,
          expectedSize: expectedSizeBytes,
        )
        .withProgress(onProgress)
        .install(activate: true);
  }

  @override
  Future<void> uninstall(String modelId) =>
      FlutterEdgeAi.uninstallModel(modelId);

  static String _extensionFor(ModelFileType fileType) => switch (fileType) {
    ModelFileType.litertlm => '.litertlm',
    ModelFileType.task => '.task',
    ModelFileType.binary => '.bin',
    ModelFileType.gguf => '.gguf',
    ModelFileType.onnx => throw UnsupportedError(
      'The guard installer does not install ORT-GenAI directories.',
    ),
    ModelFileType.builtIn => throw UnsupportedError(
      'Built-in OS models have no file to download.',
    ),
  };
}

/// Downloads, installs, and activates the guard's local Qwen3-0.6B model.
///
/// The default source is the pinned `litert-community/Qwen3-0.6B` LiteRT-LM
/// file. The host still registers an inference engine (for example
/// `LiteRtLmEngine()`) before calling [OnDeviceGuard.open]; this installer only
/// owns the model file and its active identity:
///
/// ```dart
/// final installer = GuardModelInstaller();
/// if (await installer.isSupportedDevice()) {
///   await for (final event in installer.installAndActivate()) {
///     if (event.status == GuardInstallStatus.ready) {
///       final guard = await OnDeviceGuard.open();
///       // ...
///     }
///   }
/// }
/// ```
///
/// To use a mirror or a different `.litertlm` model, pass [modelUrl] and
/// [modelId]. The ID is the install name without the extension.
class GuardModelInstaller {
  GuardModelInstaller({
    String modelUrl = defaultModelUrl,
    String modelId = defaultModelId,
    this.modelType = ModelType.qwen3,
    this.expectedSizeBytes,
    GuardDeviceSupportCheck? deviceSupportCheck,
    GuardModelManager? manager,
  }) : modelUrl = _checkedUrl(modelUrl),
       modelId = _normalizeModelId(modelId),
       _deviceSupportCheck = deviceSupportCheck ?? defaultGuardDeviceSupport,
       _manager = manager ?? const FlutterEdgeAiModelManager();

  /// Pinned Qwen3-0.6B LiteRT-LM bundle for Android, iOS, and desktop.
  ///
  /// The commit-pinned URL keeps the bytes reproducible. The file is
  /// 613,722,264 bytes and Qwen3 uses ChatML with the `qwen3` template family.
  static const String defaultModelUrl =
      'https://huggingface.co/litert-community/Qwen3-0.6B/resolve/'
      '8d42ab5f1db14cad987fac57aeb17d070f9e180d/Qwen3-0.6B.litertlm';

  /// Install name (the file name without `.litertlm`).
  static const String defaultModelId = 'Qwen3-0.6B';

  /// Byte size of [defaultModelUrl], passed as an install-time integrity check.
  static const int defaultModelSizeBytes = 613722264;

  /// The download URL.
  final String modelUrl;

  /// The model's install name, without the extension.
  final String modelId;

  /// The chat-template family used by `flutter_edge_ai` for this file.
  final ModelType modelType;

  /// Optional exact byte size for an install-time integrity check. When
  /// omitted, the default model uses [defaultModelSizeBytes]; a custom source
  /// is left unchecked unless the host supplies its size.
  final int? expectedSizeBytes;

  final GuardDeviceSupportCheck _deviceSupportCheck;
  final GuardModelManager _manager;

  bool _installing = false;

  /// Whether the current device can run this local model.
  ///
  /// The default check rejects web, non-ARM64 Android devices, Android
  /// emulators, and iOS simulators. It returns `false`, never throws, when the
  /// platform cannot be inspected.
  Future<bool> isSupportedDevice() async {
    try {
      return await _deviceSupportCheck();
    } catch (_) {
      return false;
    }
  }

  /// Whether the model is installed **and** active, so `OnDeviceGuard.open()`
  /// can use it immediately.
  ///
  /// An installed file that is not the active model returns `false`; call
  /// [installAndActivate] to activate it without downloading it again.
  Future<bool> isInstalled() async {
    try {
      return await _readyForOpen();
    } catch (_) {
      return false;
    }
  }

  /// Downloads, verifies, and activates the model, reporting progress.
  ///
  /// The stream is single-subscription. It ends with [GuardInstallStatus.ready]
  /// on success or [GuardInstallStatus.error] on failure; a failure is reported
  /// as an event rather than thrown from [installAndActivate]. Starting a second
  /// install while one is running reports an error immediately.
  Stream<GuardInstallProgress> installAndActivate() {
    late StreamController<GuardInstallProgress> controller;
    var cancelled = false;
    var lastProgress = 0.0;

    void add(GuardInstallStatus status, double progress, {String? message}) {
      if (cancelled || controller.isClosed) return;
      lastProgress = progress.clamp(lastProgress, 1.0).toDouble();
      controller.add(
        GuardInstallProgress(
          status: status,
          progress: lastProgress,
          message: message,
        ),
      );
    }

    Future<void> run() async {
      if (_installing) {
        add(
          GuardInstallStatus.error,
          0,
          message: 'A model installation is already running.',
        );
        await controller.close();
        return;
      }
      _installing = true;

      try {
        if (!await isSupportedDevice()) {
          add(
            GuardInstallStatus.error,
            0,
            message:
                'This device or platform is not supported for local '
                'LiteRT-LM inference.',
          );
          return;
        }

        // An idempotent re-install is still a useful activation path, but an
        // already-active model should finish immediately instead of showing a
        // fake download.
        if (await _readyForOpen()) {
          add(GuardInstallStatus.verifying, 0.90);
          add(GuardInstallStatus.activating, 0.95);
          add(GuardInstallStatus.ready, 1);
          return;
        }

        add(GuardInstallStatus.downloading, 0);
        var sawHundred = false;
        await _manager.installAndActivate(
          modelUrl: modelUrl,
          modelId: modelId,
          modelType: modelType,
          fileType: ModelFileType.litertlm,
          expectedSizeBytes: _effectiveExpectedSize,
          onProgress: (percent) {
            final clamped = percent.clamp(0, 100);
            if (clamped >= 100) {
              // flutter_edge_ai reports 100 only after the file is checked and
              // the model is active.
              if (!sawHundred) {
                sawHundred = true;
                add(GuardInstallStatus.verifying, 0.97);
              }
            } else {
              add(
                GuardInstallStatus.downloading,
                (clamped / 100 * 0.90).toDouble(),
              );
            }
          },
        );

        add(GuardInstallStatus.activating, 0.98);
        if (!await _readyForOpen()) {
          throw StateError(
            'The model file was installed but "$modelId" is not the active '
            'inference model.',
          );
        }
        add(GuardInstallStatus.ready, 1);
      } catch (error) {
        add(GuardInstallStatus.error, lastProgress, message: error.toString());
      } finally {
        _installing = false;
        if (!controller.isClosed) await controller.close();
      }
    }

    controller = StreamController<GuardInstallProgress>(
      onListen: () => unawaited(run()),
      onCancel: () {
        cancelled = true;
      },
    );
    return controller.stream;
  }

  /// Deletes the model files and frees their storage.
  ///
  /// A model that is not installed is a no-op, so hosts can call this from a
  /// settings screen without a prior [isInstalled] check.
  Future<void> uninstall() async {
    if (!await _manager.isInstalled(modelId)) return;
    await _manager.uninstall(modelId);
  }

  Future<bool> _readyForOpen() async {
    if (!await _manager.isInstalled(modelId)) return false;
    return _manager.isActive(modelId);
  }

  int? get _effectiveExpectedSize =>
      expectedSizeBytes ??
      (modelUrl == defaultModelUrl && modelId == defaultModelId
          ? defaultModelSizeBytes
          : null);

  static String _normalizeModelId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(value, 'modelId', 'must not be empty');
    }
    const extension = '.litertlm';
    return trimmed.endsWith(extension)
        ? trimmed.substring(0, trimmed.length - extension.length)
        : trimmed;
  }

  static String _checkedUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || !uri.isScheme('https') || uri.host.isEmpty) {
      throw ArgumentError.value(
        value,
        'modelUrl',
        'must be an absolute https URL',
      );
    }
    return value.trim();
  }
}

/// A host-supplied device check used by [GuardModelInstaller].
typedef GuardDeviceSupportCheck = Future<bool> Function();
