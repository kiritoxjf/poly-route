import 'package:polyroute/core/ffi/core_bridge.dart';

/// Reasoning effort exposed by Cursor model variant ids.
enum ThinkingEffort { standard, none, minimal, low, medium, high, xhigh, max }

/// A single catalog entry returned by Cursor, annotated with its base model
/// and variant dimensions parsed from its id.
class ModelVariant {
  const ModelVariant({
    required this.model,
    required this.baseId,
    required this.effort,
    required this.thinking,
    required this.fast,
  });

  final ModelView model;
  final String baseId;
  final ThinkingEffort effort;
  final bool thinking;
  final bool fast;
}

/// One user-facing model, grouping every effort/thinking/fast variant that
/// Cursor exposes for the same base model.
class ModelGroup {
  ModelGroup({
    required this.providerId,
    required this.baseId,
    required this.displayName,
    required this.variants,
  });

  final String providerId;
  final String baseId;
  final String displayName;
  final List<ModelVariant> variants;

  int? get contextTokenLimit {
    for (final variant in variants) {
      final limit = variant.model.contextTokenLimit;
      if (limit != null) return limit;
    }
    return null;
  }

  String get key => '$providerId::$baseId::${contextTokenLimit ?? ''}';

  String get switchKey {
    final limit = contextTokenLimit;
    return limit == null ? baseId : '$baseId@$limit';
  }

  String get displayLabel {
    final name = displayName.isEmpty ? baseId : displayName;
    final base = name.split('·').first.trim();
    final limit = contextTokenLimit;
    if (limit == null) return base;
    return '$base @ ${formatContextWindow(limit)}';
  }

  List<ThinkingEffort> get availableEfforts {
    final efforts = <ThinkingEffort>{
      for (final variant in variants) variant.effort,
    }.toList();
    efforts.sort(_compareEffort);
    return List.unmodifiable(efforts);
  }

  ThinkingEffort get defaultEffort {
    final efforts = availableEfforts;
    const preference = [
      ThinkingEffort.standard,
      ThinkingEffort.medium,
      ThinkingEffort.high,
      ThinkingEffort.low,
      ThinkingEffort.xhigh,
      ThinkingEffort.max,
      ThinkingEffort.minimal,
      ThinkingEffort.none,
    ];
    for (final effort in preference) {
      if (efforts.contains(effort)) return effort;
    }
    return efforts.first;
  }

  ModelVariant get defaultVariant =>
      variantFor(defaultEffort) ?? variants.first;

  bool containsEffort(ThinkingEffort effort) =>
      variants.any((variant) => variant.effort == effort);

  bool containsModel(ModelView model) =>
      providerId == model.providerId &&
      baseId == modelBaseId(model.modelId) &&
      contextTokenLimit == model.contextTokenLimit;

  ModelVariant? variantFor(ThinkingEffort effort) {
    final candidates = variants
        .where((variant) => variant.effort == effort)
        .toList();
    if (candidates.isEmpty) return null;
    final preferThinking =
        effort != ThinkingEffort.standard && effort != ThinkingEffort.none;
    candidates.sort((a, b) {
      final fastScore = (a.fast ? 1 : 0) - (b.fast ? 1 : 0);
      if (fastScore != 0) return fastScore;
      final aThinking = preferThinking
          ? (a.thinking ? 0 : 1)
          : (a.thinking ? 1 : 0);
      final bThinking = preferThinking
          ? (b.thinking ? 0 : 1)
          : (b.thinking ? 1 : 0);
      if (aThinking != bThinking) return aThinking - bThinking;
      return a.model.modelId.compareTo(b.model.modelId);
    });
    return candidates.first;
  }

  ModelVariant? variantForModelId(String modelId) {
    for (final variant in variants) {
      if (variant.model.modelId == modelId) return variant;
    }
    return null;
  }
}

/// Parses a Cursor variant id into its base model id and variant flags.
class ParsedModelId {
  const ParsedModelId({
    required this.baseId,
    required this.effort,
    required this.thinking,
    required this.fast,
  });

  final String baseId;
  final ThinkingEffort effort;
  final bool thinking;
  final bool fast;
}

String modelBaseId(String modelId) => parseModelId(modelId).baseId;

String formatContextWindow(int tokens) {
  if (tokens >= 1000000) {
    final millions = (tokens / 1000000 * 10).round() / 10;
    return millions == millions.roundToDouble()
        ? '${millions.round()}m'
        : '${millions.toStringAsFixed(1)}m';
  }
  if (tokens >= 1000) return '${(tokens / 1000).round()}k';
  return '$tokens';
}

ParsedModelId parseModelId(String modelId) {
  final coreId = modelId.endsWith('@max')
      ? modelId.substring(0, modelId.length - 4)
      : modelId;
  final tokens = coreId.split('-').where((part) => part.isNotEmpty).toList();
  var fast = false;
  var thinking = false;
  final removed = <String>[];

  while (tokens.length > 1) {
    final last = tokens.last.toLowerCase();
    if (last == 'fast') {
      fast = true;
      tokens.removeLast();
      continue;
    }
    if (last == 'thinking') {
      thinking = true;
      tokens.removeLast();
      continue;
    }
    if (tokens.length >= 2 &&
        tokens[tokens.length - 2].toLowerCase() == 'extra' &&
        last == 'high') {
      removed.add('xhigh');
      tokens.removeRange(tokens.length - 2, tokens.length);
      continue;
    }
    if (_effortTokens.contains(last)) {
      removed.add(last);
      tokens.removeLast();
      continue;
    }
    break;
  }

  var effort = ThinkingEffort.standard;
  for (final token in removed) {
    final parsed = _effortFromToken(token);
    if (parsed != null) {
      effort = parsed;
      break;
    }
  }
  final baseId = tokens.isEmpty ? coreId : tokens.join('-');
  return ParsedModelId(
    baseId: baseId,
    effort: effort,
    thinking: thinking,
    fast: fast,
  );
}

/// Groups raw Cursor model variants by base model while preserving order.
List<ModelGroup> groupModels(List<ModelView> models) {
  final groups = <String, List<ModelVariant>>{};
  for (final model in models) {
    final parsed = parseModelId(model.modelId);
    final variant = ModelVariant(
      model: model,
      baseId: parsed.baseId,
      effort: parsed.effort,
      thinking: parsed.thinking,
      fast: parsed.fast,
    );
    groups
        .putIfAbsent(
          '${model.providerId}::${parsed.baseId}::${model.contextTokenLimit ?? ''}',
          () => [],
        )
        .add(variant);
  }
  return [
    for (final entry in groups.entries)
      () {
        final first = entry.value.first;
        final cleaned = [
          for (final variant in entry.value)
            _cleanDisplayName(variant.model.displayName, first.baseId),
        ]..sort((a, b) => b.length.compareTo(a.length));
        return ModelGroup(
          providerId: first.model.providerId,
          baseId: first.baseId,
          displayName: cleaned.isEmpty ? first.baseId : cleaned.first,
          variants: List.unmodifiable(entry.value),
        );
      }(),
  ];
}

ModelGroup groupForModel(List<ModelView> models, ModelView model) {
  final groups = groupModels(models);
  for (final group in groups) {
    if (group.containsModel(model)) return group;
  }
  return groupModels([model]).single;
}

const _effortTokens = {
  'none',
  'minimal',
  'low',
  'medium',
  'high',
  'xhigh',
  'max',
};

ThinkingEffort? _effortFromToken(String token) {
  return switch (token) {
    'none' => ThinkingEffort.none,
    'minimal' => ThinkingEffort.minimal,
    'low' => ThinkingEffort.low,
    'medium' => ThinkingEffort.medium,
    'high' => ThinkingEffort.high,
    'xhigh' => ThinkingEffort.xhigh,
    'max' => ThinkingEffort.max,
    _ => null,
  };
}

int _effortRank(ThinkingEffort effort) {
  return switch (effort) {
    ThinkingEffort.standard => 0,
    ThinkingEffort.none => 1,
    ThinkingEffort.minimal => 2,
    ThinkingEffort.low => 3,
    ThinkingEffort.medium => 4,
    ThinkingEffort.high => 5,
    ThinkingEffort.xhigh => 6,
    ThinkingEffort.max => 7,
  };
}

int _compareEffort(ThinkingEffort a, ThinkingEffort b) =>
    _effortRank(a) - _effortRank(b);

const _displaySuffixes = [
  'No Thinking',
  'Extra High',
  'Thinking',
  'Fast',
  'Extra',
  'Minimal',
  'Max',
  'High',
  'Medium',
  'Low',
  'None',
];

String _cleanDisplayName(String displayName, String fallback) {
  var words = displayName.trim().split(RegExp(r'\s+'));
  var changed = true;
  while (changed && words.isNotEmpty) {
    changed = false;
    for (final suffix in _displaySuffixes) {
      final suffixWords = suffix.split(' ');
      if (words.length < suffixWords.length) continue;
      final start = words.length - suffixWords.length;
      var matches = true;
      for (var i = 0; i < suffixWords.length; i++) {
        if (words[start + i].toLowerCase() != suffixWords[i].toLowerCase()) {
          matches = false;
          break;
        }
      }
      if (!matches) continue;
      words = words.sublist(0, start);
      changed = true;
      break;
    }
  }
  final result = words.join(' ').trim();
  return result.isEmpty ? fallback : result;
}
