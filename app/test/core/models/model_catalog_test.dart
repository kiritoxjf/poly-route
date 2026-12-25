import 'package:flutter_test/flutter_test.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/models/model_catalog.dart';

ModelView _model(String id, String name, {String provider = 'p'}) {
  return ModelView(
    providerId: provider,
    modelId: id,
    displayName: name,
    supportsThinking: true,
    supportsImages: false,
    updatedAtMs: 1,
  );
}

void main() {
  test('parses effort, thinking and fast variant flags from model ids', () {
    final thinkingHigh = parseModelId('claude-fable-5-1-thinking-high');
    expect(thinkingHigh.baseId, 'claude-fable-5-1');
    expect(thinkingHigh.effort, ThinkingEffort.high);
    expect(thinkingHigh.thinking, isTrue);
    expect(thinkingHigh.fast, isFalse);

    final extraHighFast = parseModelId('gpt-5.5-extra-high-fast');
    expect(extraHighFast.baseId, 'gpt-5.5');
    expect(extraHighFast.effort, ThinkingEffort.xhigh);
    expect(extraHighFast.fast, isTrue);

    final standardThinking = parseModelId('claude-4-sonnet-thinking');
    expect(standardThinking.baseId, 'claude-4-sonnet');
    expect(standardThinking.effort, ThinkingEffort.standard);
    expect(standardThinking.thinking, isTrue);
  });

  test('groups variants under one base model with clean display name', () {
    final groups = groupModels([
      _model('claude-4.6-sonnet-medium', 'Claude Sonnet 4.6 1M'),
      _model(
        'claude-4.6-sonnet-high-thinking',
        'Claude Sonnet 4.6 1M High Thinking',
      ),
      _model('claude-4.6-sonnet-high', 'Claude Sonnet 4.6 1M High'),
      _model('claude-4.6-sonnet-high-fast', 'Claude Sonnet 4.6 1M High Fast'),
      _model('gpt-5.5-medium', 'GPT-5.5 1M'),
      _model('gpt-5.5-extra-high', 'GPT-5.5 1M Extra High'),
      _model('gpt-5.5-medium-fast', 'GPT-5.5 Fast'),
    ]);

    expect(groups, hasLength(2));
    final claude = groups.firstWhere(
      (group) => group.baseId == 'claude-4.6-sonnet',
    );
    expect(claude.displayName, 'Claude Sonnet 4.6 1M');
    expect(claude.availableEfforts, [
      ThinkingEffort.medium,
      ThinkingEffort.high,
    ]);
    expect(claude.defaultEffort, ThinkingEffort.medium);
    expect(
      claude.variantFor(ThinkingEffort.high)?.model.modelId,
      'claude-4.6-sonnet-high-thinking',
    );

    final gpt = groups.firstWhere((group) => group.baseId == 'gpt-5.5');
    expect(gpt.displayName, 'GPT-5.5 1M');
    expect(gpt.availableEfforts, [ThinkingEffort.medium, ThinkingEffort.xhigh]);
    expect(
      gpt.variantFor(ThinkingEffort.xhigh)?.model.modelId,
      'gpt-5.5-extra-high',
    );
  });

  test(
    'standard effort prefers the plain variant and models match by base',
    () {
      final models = [
        _model('claude-4-sonnet', 'Claude Sonnet 4'),
        _model('claude-4-sonnet-thinking', 'Claude Sonnet 4 Thinking'),
      ];
      final group = groupModels(models).single;
      expect(
        group.variantFor(ThinkingEffort.standard)?.model.modelId,
        'claude-4-sonnet',
      );
      expect(group.containsModel(models[1]), isTrue);
      expect(group.displayLabel, 'Claude Sonnet 4');
    },
  );

  test('display labels use only the part before the first middle dot', () {
    final model = _model('group/company-first', '公司优先 · 路由组 · 备用');
    final group = groupModels([model]).single;

    expect(group.displayLabel, '公司优先');
    expect(group.defaultVariant.model.modelId, 'group/company-first');
  });

  test('display labels fall back to the base id when no name is available', () {
    final group = groupModels([_model('claude-4-sonnet', '')]).single;

    expect(group.displayLabel, 'claude-4-sonnet');
  });

  test('splits context windows into separate model groups', () {
    final standard = ModelView(
      providerId: 'p',
      modelId: 'grok-4.7-low',
      displayName: 'Grok 4.7',
      supportsThinking: false,
      supportsImages: false,
      updatedAtMs: 1,
      contextTokenLimit: 256000,
    );
    final max = ModelView(
      providerId: 'p',
      modelId: 'grok-4.7-low@max',
      displayName: 'Grok 4.7',
      supportsThinking: false,
      supportsImages: false,
      updatedAtMs: 1,
      contextTokenLimit: 500000,
    );
    final groups = groupModels([standard, max]);

    expect(groups, hasLength(2));
    expect(groups[0].displayLabel, 'Grok 4.7 @ 256k');
    expect(groups[0].baseId, 'grok-4.7');
    expect(groups[0].switchKey, 'grok-4.7@256000');
    expect(groups[1].displayLabel, 'Grok 4.7 @ 500k');
    expect(groups[1].switchKey, 'grok-4.7@500000');
    expect(parseModelId('grok-4.7-low@max').baseId, 'grok-4.7');
    expect(formatContextWindow(1048576), '1m');
    expect(formatContextWindow(300000), '300k');
  });
}
