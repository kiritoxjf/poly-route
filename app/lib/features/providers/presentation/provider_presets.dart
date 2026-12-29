/// Built-in API-key provider presets, in quick-add display order.
class ProviderPreset {
  const ProviderPreset({
    required this.kind,
    required this.name,
    required this.protocol,
    required this.baseUrl,
    this.requiresApiKey = true,
  });

  final String kind;
  final String name;
  final String protocol;
  final String baseUrl;
  final bool requiresApiKey;
}

const providerPresets = <ProviderPreset>[
  ProviderPreset(
    kind: 'chatgpt',
    name: 'ChatGPT',
    protocol: 'openai_chat',
    baseUrl: 'https://api.openai.com/v1',
  ),
  ProviderPreset(
    kind: 'openai',
    name: 'OpenAI',
    protocol: 'openai_responses',
    baseUrl: 'https://api.openai.com/v1',
  ),
  ProviderPreset(
    kind: 'anthropic',
    name: 'Anthropic',
    protocol: 'anthropic_messages',
    baseUrl: 'https://api.anthropic.com',
  ),
  ProviderPreset(
    kind: 'gemini',
    name: 'Gemini',
    protocol: 'gemini',
    baseUrl: 'https://generativelanguage.googleapis.com',
  ),
  ProviderPreset(
    kind: 'deepseek',
    name: 'DeepSeek',
    protocol: 'openai_chat',
    baseUrl: 'https://api.deepseek.com/v1',
  ),
  ProviderPreset(
    kind: 'kimi',
    name: 'Kimi',
    protocol: 'openai_chat',
    baseUrl: 'https://api.moonshot.cn/v1',
  ),
  ProviderPreset(
    kind: 'glm',
    name: 'GLM',
    protocol: 'openai_chat',
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
  ),
  ProviderPreset(
    kind: 'minimax',
    name: 'MiniMax',
    protocol: 'openai_chat',
    baseUrl: 'https://api.minimaxi.com/v1',
  ),
  ProviderPreset(
    kind: 'qwen',
    name: 'Qwen',
    protocol: 'openai_chat',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
  ),
  ProviderPreset(
    kind: 'openrouter',
    name: 'OpenRouter',
    protocol: 'openai_chat',
    baseUrl: 'https://openrouter.ai/api/v1',
  ),
  ProviderPreset(
    kind: 'ollama',
    name: 'Ollama',
    protocol: 'openai_chat',
    baseUrl: 'http://localhost:11434/v1',
    requiresApiKey: false,
  ),
  ProviderPreset(
    kind: 'lmstudio',
    name: 'LM Studio',
    protocol: 'openai_chat',
    baseUrl: 'http://localhost:1234/v1',
    requiresApiKey: false,
  ),
];

ProviderPreset? providerPresetByKind(String? kind) {
  if (kind == null) return null;
  for (final preset in providerPresets) {
    if (preset.kind == kind) return preset;
  }
  return null;
}

/// Whether [kind] is the custom provider or a built-in API-key preset.
bool isApiKeyProviderKind(String kind) =>
    kind == 'custom' || providerPresetByKind(kind) != null;
