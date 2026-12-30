import 'dart:typed_data';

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
          dataDir: request.dataDir,
          masterKey: Uint8List.fromList(request.masterKey),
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
  Future<AuthStartView> authStart({required String providerKind}) async {
    try {
      final dto = await rust.authStart(providerKind: providerKind);
      return AuthStartView(
        authId: dto.authId,
        authorizeUrl: dto.authorizeUrl,
        expiresAtMs: dto.expiresAtMs.toInt(),
        pollIntervalMs: dto.pollIntervalMs,
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<AccountView> authComplete({required String authId}) async {
    try {
      return _mapAccount(await rust.authComplete(authId: authId));
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<void> authCancel({required String authId}) async {
    try {
      await rust.authCancel(authId: authId);
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<ProviderView>> providerList() async {
    try {
      return List<ProviderView>.unmodifiable(
        (await rust.providerList()).map(_mapProvider),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<ProviderView> providerCreate({
    required String name,
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
    required List<String> modelIds,
    String kind = 'custom',
  }) async {
    try {
      return _mapProvider(
        await rust.providerCreate(
          request: rust.ProviderCreateDto(
            name: name,
            protocol: protocol,
            baseUrl: baseUrl,
            apiKey: apiKey,
            allowInsecureHttp: allowInsecureHttp,
            modelIds: modelIds,
            kind: kind,
          ),
        ),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<ProviderView> providerUpdate({
    required String providerId,
    required String name,
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
  }) async {
    try {
      return _mapProvider(
        await rust.providerUpdate(
          request: rust.ProviderUpdateDto(
            providerId: providerId,
            name: name,
            protocol: protocol,
            baseUrl: baseUrl,
            apiKey: apiKey,
            allowInsecureHttp: allowInsecureHttp,
          ),
        ),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<ModelView>> providerProbeModels({
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
  }) async {
    try {
      return List<ModelView>.unmodifiable(
        (await rust.providerProbeModels(
          request: rust.ProviderProbeDto(
            protocol: protocol,
            baseUrl: baseUrl,
            apiKey: apiKey,
            allowInsecureHttp: allowInsecureHttp,
          ),
        )).map(_mapModel),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<int> providerTestModel({
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
    required String modelId,
  }) async {
    try {
      final result = await rust.providerTestModel(
        request: rust.ProviderProbeDto(
          protocol: protocol,
          baseUrl: baseUrl,
          apiKey: apiKey,
          allowInsecureHttp: allowInsecureHttp,
          modelId: modelId,
        ),
      );
      return result.durationMs.toInt();
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<ModelView>> providerAddModels({
    required String providerId,
    required List<String> modelIds,
  }) async {
    try {
      return List<ModelView>.unmodifiable(
        (await rust.providerAddModels(
          providerId: providerId,
          modelIds: modelIds,
        )).map(_mapModel),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  ProviderView _mapProvider(rust.ProviderDto dto) {
    return ProviderView(
      id: dto.id,
      kind: dto.kind,
      name: dto.name,
      protocol: dto.protocol,
      baseUrl: dto.baseUrl,
      hasAccount: dto.hasAccount,
      accountStatus: dto.accountStatus,
      modelCount: dto.modelCount,
      enabled: dto.enabled,
      planName: dto.planName,
      createdAtMs: dto.createdAtMs.toInt(),
      updatedAtMs: dto.updatedAtMs.toInt(),
    );
  }

  @override
  Future<ProviderView> providerSetEnabled({
    required String providerId,
    required bool enabled,
  }) async {
    try {
      return _mapProvider(
        await rust.providerSetEnabled(providerId: providerId, enabled: enabled),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<ProviderView> providerRefreshPlan({required String providerId}) async {
    try {
      return _mapProvider(
        await rust.providerRefreshPlan(providerId: providerId),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<PlanUsageView?> accountPlanUsage({required String accountId}) async {
    try {
      final dto = await rust.accountPlanUsage(accountId: accountId);
      if (dto == null) return null;
      return PlanUsageView(
        spendCents: dto.spendCents?.toInt(),
        limitCents: dto.limitCents?.toInt(),
        remainingCents: dto.remainingCents?.toInt(),
        totalPercent: dto.totalPercent,
        autoPercent: dto.autoPercent,
        apiPercent: dto.apiPercent,
        cycleEndMs: dto.cycleEndMs?.toInt(),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<AccountView>> accountList({String? providerId}) async {
    try {
      return List<AccountView>.unmodifiable(
        (await rust.accountList(providerId: providerId)).map(_mapAccount),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<AccountView> accountCreate({
    required String providerId,
    required String label,
    required String apiKey,
  }) async {
    try {
      return _mapAccount(
        await rust.accountCreate(
          providerId: providerId,
          label: label,
          apiKey: apiKey,
        ),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<bool> accountDelete({required String accountId}) async {
    try {
      return await rust.accountDelete(accountId: accountId);
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<ModelView>> providerFetchModels({
    required String providerId,
  }) async {
    try {
      return List<ModelView>.unmodifiable(
        (await rust.providerFetchModels(providerId: providerId)).map(_mapModel),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<ModelView>> modelList({required String providerId}) async {
    try {
      return List<ModelView>.unmodifiable(
        (await rust.modelList(providerId: providerId)).map(_mapModel),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<ModelView>> modelsSetEnabled({
    required String providerId,
    required List<String> modelIds,
    required bool enabled,
  }) async {
    try {
      final models = await rust.modelsSetEnabled(
        providerId: providerId,
        modelIds: modelIds,
        enabled: enabled,
      );
      return List<ModelView>.unmodifiable(models.map(_mapModel));
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<ModelView?> defaultModelGet() async {
    try {
      final dto = await rust.defaultModelGet();
      return dto == null ? null : _mapModel(dto);
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<ModelView> defaultModelSet({
    required String providerId,
    required String modelId,
  }) async {
    try {
      return _mapModel(
        await rust.defaultModelSet(providerId: providerId, modelId: modelId),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<ConversationView>> chatConversationList() async {
    try {
      return List<ConversationView>.unmodifiable(
        (await rust.chatConversationList()).map(
          (dto) => ConversationView(
            id: dto.id,
            title: dto.title,
            providerId: dto.providerId,
            modelId: dto.modelId,
            createdAtMs: dto.createdAtMs.toInt(),
            updatedAtMs: dto.updatedAtMs.toInt(),
          ),
        ),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<ChatMessageView>> chatMessageList({
    required String conversationId,
  }) async {
    try {
      return List<ChatMessageView>.unmodifiable(
        (await rust.chatMessageList(conversationId: conversationId)).map(
          (dto) => ChatMessageView(
            seq: dto.seq,
            conversationId: dto.conversationId,
            role: dto.role,
            content: dto.content,
            createdAtMs: dto.createdAtMs.toInt(),
            modelId: dto.modelId,
            durationMs: dto.durationMs?.toInt(),
            inputTokens: dto.inputTokens?.toInt(),
            outputTokens: dto.outputTokens?.toInt(),
            thinking: dto.thinking,
            thinkingDurationMs: dto.thinkingDurationMs?.toInt(),
          ),
        ),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Stream<ChatEventView> chatStream({
    String? conversationId,
    required String providerId,
    required String modelId,
    required String text,
    String? requestId,
  }) {
    final request = rust.ChatSendDto(
      conversationId: conversationId,
      providerId: providerId,
      modelId: modelId,
      text: text,
      requestId: requestId,
    );
    return rust
        .chatStream(request: request)
        .map(
          (event) => ChatEventView(
            seq: event.seq,
            conversationId: event.conversationId,
            delta: event.delta,
            done: event.done,
            errorCode: event.errorCode,
            modelId: event.modelId,
            durationMs: event.durationMs?.toInt(),
            inputTokens: event.inputTokens?.toInt(),
            outputTokens: event.outputTokens?.toInt(),
            thinkingDelta: event.thinkingDelta,
            thinkingDurationMs: event.thinkingDurationMs?.toInt(),
          ),
        );
  }

  @override
  bool chatCancel({required String requestId}) =>
      rust.chatCancel(requestId: requestId);

  @override
  Future<UsageSummaryView> usageSummary({
    required int fromMs,
    required int toMs,
  }) async {
    try {
      final summary = await rust.usageSummary(fromMs: fromMs, toMs: toMs);
      return UsageSummaryView(
        requestCount: summary.requestCount.toInt(),
        successCount: summary.successCount.toInt(),
        inputTokens: summary.inputTokens?.toInt(),
        outputTokens: summary.outputTokens?.toInt(),
        cacheReadTokens: summary.cacheReadTokens?.toInt(),
        costMicros: summary.costMicros?.toInt(),
        unknownCostCount: summary.unknownCostCount.toInt(),
      );
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<UsageRecordView>> usageRecordList({
    required int fromMs,
    required int toMs,
    required int limit,
    required int offset,
  }) async {
    try {
      final rows = await rust.usageRecordList(
        fromMs: fromMs,
        toMs: toMs,
        limit: limit,
        offset: offset,
      );
      return [
        for (final row in rows)
          UsageRecordView(
            id: row.id,
            conversationId: row.conversationId,
            providerId: row.providerId,
            providerName: row.providerName,
            accountId: row.accountId,
            modelId: row.modelId,
            createdAtMs: row.createdAtMs.toInt(),
            durationMs: row.durationMs?.toInt(),
            inputTokens: row.inputTokens?.toInt(),
            outputTokens: row.outputTokens?.toInt(),
            cacheReadTokens: row.cacheReadTokens?.toInt(),
            costMicros: row.costMicros?.toInt(),
            status: row.status,
            errorCode: row.errorCode,
          ),
      ];
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<UsageDayView>> usageDaily({
    required int fromMs,
    required int toMs,
    required int tzOffsetMs,
  }) async {
    try {
      final days = await rust.usageDaily(
        fromMs: fromMs,
        toMs: toMs,
        tzOffsetMs: tzOffsetMs,
      );
      return [
        for (final day in days)
          UsageDayView(
            dayStartMs: day.dayStartMs.toInt(),
            requestCount: day.requestCount.toInt(),
            inputTokens: day.inputTokens?.toInt(),
            outputTokens: day.outputTokens?.toInt(),
            cacheReadTokens: day.cacheReadTokens?.toInt(),
            costMicros: day.costMicros?.toInt(),
          ),
      ];
    } on rust.CoreErrorDto catch (error) {
      throw _mapError(error);
    }
  }

  @override
  Future<List<UsageBreakdownView>> usageBreakdown({
    required int fromMs,
    required int toMs,
    required String group,
  }) async {
    try {
      final rows = await rust.usageBreakdown(
        fromMs: fromMs,
        toMs: toMs,
        group: group,
      );
      return [
        for (final row in rows)
          UsageBreakdownView(
            key: row.key,
            label: row.label,
            requestCount: row.requestCount.toInt(),
            inputTokens: row.inputTokens?.toInt(),
            outputTokens: row.outputTokens?.toInt(),
            cacheReadTokens: row.cacheReadTokens?.toInt(),
            costMicros: row.costMicros?.toInt(),
          ),
      ];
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

AccountView _mapAccount(rust.AccountDto dto) {
  return AccountView(
    id: dto.id,
    providerId: dto.providerId,
    label: dto.label,
    status: dto.status,
    hasSecret: dto.hasSecret,
    secretHint: dto.secretHint,
    createdAtMs: dto.createdAtMs.toInt(),
    updatedAtMs: dto.updatedAtMs.toInt(),
  );
}

ModelView _mapModel(rust.ModelDto dto) {
  return ModelView(
    providerId: dto.providerId,
    modelId: dto.modelId,
    displayName: dto.displayName,
    supportsThinking: dto.supportsThinking,
    supportsImages: dto.supportsImages,
    enabled: dto.enabled ?? true,
    updatedAtMs: dto.updatedAtMs.toInt(),
    contextTokenLimit: dto.contextTokenLimit,
    contextTokenLimitMax: dto.contextTokenLimitMax,
    priceMilli: dto.priceMilli,
    maxOutputTokens: dto.maxOutputTokens,
    reasoningLevels: dto.reasoningLevels,
    inputPriceMicros: dto.inputPriceMicros?.toInt(),
    outputPriceMicros: dto.outputPriceMicros?.toInt(),
  );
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
