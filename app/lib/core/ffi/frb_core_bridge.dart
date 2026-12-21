import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/generated/api.dart' as rust;

/// Production bridge backed by the FRB-generated bindings.
///
/// `RustLib.init()` must complete in `main()` before any method is called.
class FrbCoreBridge implements CoreBridge {
  const FrbCoreBridge();

  @override
  Future<HandshakeView> initialize(CoreInitRequest request) async {
    try {
      final dto = await rust.coreInitialize(
        init: rust.CoreInitDto(
          clientContractVersion: request.clientContractVersion,
          appVersion: request.appVersion,
          platform: request.platform,
          locale: request.locale,
        ),
      );
      final handshake = _mapHandshake(dto);
      if (!isCoreContractCompatible(
        request.clientContractVersion,
        handshake.contractVersion,
      )) {
        throw CoreErrorView(
          code: 'core.contract_incompatible',
          category: CoreErrorCategory.core,
          message:
              'Core contract ${handshake.contractVersion} is incompatible '
              'with client ${request.clientContractVersion}.',
          retryable: false,
          suggestedActions: const [
            CoreSuggestedActionView(kind: CoreSuggestedActionKind.updateApp),
          ],
          details: CoreErrorDetailsView(
            context: {
              CoreDetailKey.contractExpected: handshake.contractVersion,
              CoreDetailKey.contractActual: request.clientContractVersion,
            },
          ),
          diagnosticId: 'diag-client-contract-check',
        );
      }
      return handshake;
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  HandshakeView handshake() {
    try {
      return _mapHandshake(rust.coreHandshake());
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  LifecycleAckView setLifecycle(CoreLifecycleState state) {
    try {
      final ack = rust.coreSetLifecycle(state: _mapLifecycle(state));
      return LifecycleAckView(
        state: _mapLifecycleBack(ack.state),
        accepted: ack.accepted,
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Stream<EchoEventView> echoStream({
    required String text,
    required int chunkSize,
    required int delayMs,
  }) {
    final request = rust.EchoRequestDto(
      text: text,
      chunkSize: chunkSize,
      delayMs: delayMs,
    );
    return rust
        .echoStream(request: request)
        .map(
          (event) => EchoEventView(
            seq: event.seq,
            delta: event.delta,
            done: event.done,
          ),
        );
  }
}

HandshakeView _mapHandshake(rust.HandshakeDto dto) {
  return HandshakeView(
    contractVersion: dto.contractVersion,
    coreVersion: dto.coreVersion,
    schemaVersion: dto.schemaVersion,
    capabilities: List<String>.unmodifiable(dto.capabilities),
    initializedAtMs: dto.initializedAtMs,
  );
}

rust.CoreLifecycleStateDto _mapLifecycle(CoreLifecycleState state) {
  return switch (state) {
    CoreLifecycleState.foreground => rust.CoreLifecycleStateDto.foreground,
    CoreLifecycleState.background => rust.CoreLifecycleStateDto.background,
    CoreLifecycleState.backgroundExpiring =>
      rust.CoreLifecycleStateDto.backgroundExpiring,
  };
}

CoreLifecycleState _mapLifecycleBack(rust.CoreLifecycleStateDto state) {
  return switch (state) {
    rust.CoreLifecycleStateDto.foreground => CoreLifecycleState.foreground,
    rust.CoreLifecycleStateDto.background => CoreLifecycleState.background,
    rust.CoreLifecycleStateDto.backgroundExpiring =>
      CoreLifecycleState.backgroundExpiring,
  };
}

CoreErrorView _mapError(rust.CoreErrorDto dto) {
  return CoreErrorView(
    code: dto.code,
    category: _mapCategory(dto.category),
    message: dto.message,
    retryable: dto.retryable,
    retryAfterMs: dto.retryAfterMs?.toInt(),
    suggestedActions: List<CoreSuggestedActionView>.unmodifiable(
      dto.suggestedActions.map(_mapSuggestedAction),
    ),
    details: CoreErrorDetailsView(
      fieldErrors: List<CoreFieldErrorView>.unmodifiable(
        dto.details.fieldErrors.map(
          (fieldError) => CoreFieldErrorView(
            field: fieldError.field,
            code: fieldError.code,
            message: fieldError.message,
          ),
        ),
      ),
      context: Map<CoreDetailKey, String>.unmodifiable({
        for (final entry in dto.details.context)
          _mapDetailKey(entry.key): entry.value,
      }),
    ),
    diagnosticId: dto.diagnosticId,
  );
}

CoreErrorCategory _mapCategory(rust.ErrorCategoryDto category) {
  return switch (category) {
    rust.ErrorCategoryDto.validation => CoreErrorCategory.validation,
    rust.ErrorCategoryDto.auth => CoreErrorCategory.auth,
    rust.ErrorCategoryDto.permission => CoreErrorCategory.permission,
    rust.ErrorCategoryDto.notFound => CoreErrorCategory.notFound,
    rust.ErrorCategoryDto.conflict => CoreErrorCategory.conflict,
    rust.ErrorCategoryDto.rateLimit => CoreErrorCategory.rateLimit,
    rust.ErrorCategoryDto.quota => CoreErrorCategory.quota,
    rust.ErrorCategoryDto.network => CoreErrorCategory.network,
    rust.ErrorCategoryDto.timeout => CoreErrorCategory.timeout,
    rust.ErrorCategoryDto.cancelled => CoreErrorCategory.cancelled,
    rust.ErrorCategoryDto.upstream => CoreErrorCategory.upstream,
    rust.ErrorCategoryDto.routing => CoreErrorCategory.routing,
    rust.ErrorCategoryDto.agent => CoreErrorCategory.agent,
    rust.ErrorCategoryDto.tool => CoreErrorCategory.tool,
    rust.ErrorCategoryDto.mcp => CoreErrorCategory.mcp,
    rust.ErrorCategoryDto.stream => CoreErrorCategory.stream,
    rust.ErrorCategoryDto.storage => CoreErrorCategory.storage,
    rust.ErrorCategoryDto.crypto => CoreErrorCategory.crypto,
    rust.ErrorCategoryDto.backup => CoreErrorCategory.backup,
    rust.ErrorCategoryDto.sync_ => CoreErrorCategory.sync,
    rust.ErrorCategoryDto.core => CoreErrorCategory.core,
    rust.ErrorCategoryDto.internal => CoreErrorCategory.internal,
  };
}

CoreSuggestedActionView _mapSuggestedAction(rust.SuggestedActionDto action) {
  final target = action.target;
  return CoreSuggestedActionView(
    kind: switch (action.kind) {
      rust.ErrorActionKindDto.retry => CoreSuggestedActionKind.retry,
      rust.ErrorActionKindDto.reauth => CoreSuggestedActionKind.reauth,
      rust.ErrorActionKindDto.openSettings =>
        CoreSuggestedActionKind.openSettings,
      rust.ErrorActionKindDto.editProvider =>
        CoreSuggestedActionKind.editProvider,
      rust.ErrorActionKindDto.editRouting =>
        CoreSuggestedActionKind.editRouting,
      rust.ErrorActionKindDto.switchModel =>
        CoreSuggestedActionKind.switchModel,
      rust.ErrorActionKindDto.wait => CoreSuggestedActionKind.wait,
      rust.ErrorActionKindDto.updateApp => CoreSuggestedActionKind.updateApp,
      rust.ErrorActionKindDto.compactContext =>
        CoreSuggestedActionKind.compactContext,
    },
    target: target == null
        ? null
        : CoreActionTargetView(
            settingsSection: target.settingsSection == null
                ? null
                : _mapSettingsSection(target.settingsSection!),
          ),
  );
}

CoreSettingsSection _mapSettingsSection(rust.SettingsSectionDto section) {
  return switch (section) {
    rust.SettingsSectionDto.network => CoreSettingsSection.network,
    rust.SettingsSectionDto.providers => CoreSettingsSection.providers,
    rust.SettingsSectionDto.mcp => CoreSettingsSection.mcp,
    rust.SettingsSectionDto.usage => CoreSettingsSection.usage,
    rust.SettingsSectionDto.privacy => CoreSettingsSection.privacy,
    rust.SettingsSectionDto.appearance => CoreSettingsSection.appearance,
    rust.SettingsSectionDto.backup => CoreSettingsSection.backup,
    rust.SettingsSectionDto.about => CoreSettingsSection.about,
  };
}

CoreDetailKey _mapDetailKey(rust.DetailKeyDto key) {
  return switch (key) {
    rust.DetailKeyDto.contractExpected => CoreDetailKey.contractExpected,
    rust.DetailKeyDto.contractActual => CoreDetailKey.contractActual,
    rust.DetailKeyDto.schemaVersion => CoreDetailKey.schemaVersion,
    rust.DetailKeyDto.resetAtMs => CoreDetailKey.resetAtMs,
    rust.DetailKeyDto.limit => CoreDetailKey.limit,
    rust.DetailKeyDto.actual => CoreDetailKey.actual,
  };
}
