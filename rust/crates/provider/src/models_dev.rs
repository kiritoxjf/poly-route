//! models.dev metadata catalog.
//!
//! Vendor model lists stay authoritative. This module only fills display names,
//! reasoning levels, context, output limits, modalities, and prices. The live
//! catalog is cached; the embedded seed is the offline fallback.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use polyroute_core::{codes, CoreError};
use reqwest::blocking::Client;
use serde::{Deserialize, Serialize};
use serde_json::Value;

const SEED_JSON: &str = include_str!("../data/models_dev_seed.json");
const DEFAULT_URL: &str = "https://models.dev/api.json";
const CACHE_FILE: &str = "models-dev-cache.json";
const CACHE_TTL_MS: i64 = 24 * 60 * 60 * 1000;
const MAX_BODY_BYTES: usize = 12 * 1024 * 1024;

/// Metadata for one catalog model.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ModelMeta {
    pub name: String,
    pub reasoning: bool,
    pub efforts: Vec<String>,
    pub image: bool,
    pub context: Option<u32>,
    pub output: Option<u32>,
    /// USD per million input tokens, in micro-USD.
    pub input_price_micros: Option<i64>,
    /// USD per million output tokens, in micro-USD.
    pub output_price_micros: Option<i64>,
}

/// Parsed models.dev catalog keyed by catalog provider id, then model id.
#[derive(Debug, Clone, Default)]
pub struct ModelsDevCatalog {
    providers: HashMap<String, HashMap<String, ModelMeta>>,
}

impl ModelsDevCatalog {
    /// Parses either the public `api.json` shape or the compact seed shape.
    pub fn parse(body: &str) -> Result<Self, CoreError> {
        let value: Value = serde_json::from_str(body)
            .map_err(|_| CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR))?;
        let object = value
            .as_object()
            .ok_or_else(|| CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR))?;
        let mut providers = HashMap::new();
        for (provider_id, provider) in object {
            let models_value = provider.get("models").unwrap_or(provider);
            let Some(models) = models_value.as_object() else {
                continue;
            };
            let mut parsed = HashMap::new();
            for (model_id, model) in models {
                if let Some(meta) = parse_model(model_id, model) {
                    parsed.insert(model_id.clone(), meta);
                }
            }
            if !parsed.is_empty() {
                providers.insert(provider_id.clone(), parsed);
            }
        }
        if providers.is_empty() {
            return Err(CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR));
        }
        Ok(Self { providers })
    }

    /// Embedded offline seed.
    pub fn seed() -> Self {
        Self::parse(SEED_JSON).unwrap_or_default()
    }

    /// Looks up metadata for a provider model.
    pub fn lookup(&self, kind: &str, base_url: Option<&str>, model_id: &str) -> Option<&ModelMeta> {
        let model_id = model_id.trim();
        if model_id.is_empty() || kind == "cursor" || kind == "ollama" {
            return None;
        }
        if let Some(catalog_id) = catalog_id_for(kind, base_url) {
            return self.model(catalog_id, model_id);
        }
        if let Some((prefix, rest)) = model_id.split_once('/') {
            if let Some(meta) = self
                .model(prefix, model_id)
                .or_else(|| self.model(prefix, rest))
            {
                return Some(meta);
            }
        }
        self.unique_model(model_id)
    }

    fn model(&self, catalog_id: &str, model_id: &str) -> Option<&ModelMeta> {
        let models = self.providers.get(catalog_id)?;
        models.get(model_id).or_else(|| {
            model_id
                .rsplit_once('/')
                .and_then(|(_, rest)| models.get(rest))
        })
    }

    fn unique_model(&self, model_id: &str) -> Option<&ModelMeta> {
        let mut found = None;
        for models in self.providers.values() {
            if let Some(meta) = models.get(model_id) {
                if found.is_some() {
                    return None;
                }
                found = Some(meta);
            }
        }
        found
    }
}

/// Loads the catalog from cache, network, or the embedded seed.
#[derive(Debug, Clone)]
pub struct ModelsDevClient {
    http: Client,
    cache_path: PathBuf,
    url: String,
}

impl ModelsDevClient {
    /// Creates a client that caches under `data_dir`.
    pub fn new(data_dir: &Path) -> Self {
        let http = Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(30))
            .connect_timeout(Duration::from_secs(10))
            .build()
            .unwrap_or_else(|_| Client::new());
        let url =
            std::env::var("POLYROUTE_MODELS_DEV_URL").unwrap_or_else(|_| DEFAULT_URL.to_string());
        Self {
            http,
            cache_path: data_dir.join(CACHE_FILE),
            url,
        }
    }

    /// Returns a usable catalog. Network failure falls back to cache, then seed.
    pub fn load(&self) -> ModelsDevCatalog {
        if self.url == "offline" {
            return self.cached().unwrap_or_else(ModelsDevCatalog::seed);
        }
        if let Some(catalog) = self.fresh_cache() {
            return catalog;
        }
        match self.fetch() {
            Ok(catalog) => {
                let _ = self.write_cache(&catalog);
                catalog
            }
            Err(_) => self.cached().unwrap_or_else(ModelsDevCatalog::seed),
        }
    }

    fn fresh_cache(&self) -> Option<ModelsDevCatalog> {
        let cached = self.read_cache()?;
        let age = now_ms().saturating_sub(cached.fetched_at_ms);
        if age <= CACHE_TTL_MS {
            ModelsDevCatalog::parse(&cached.body).ok()
        } else {
            None
        }
    }

    fn cached(&self) -> Option<ModelsDevCatalog> {
        let cached = self.read_cache()?;
        ModelsDevCatalog::parse(&cached.body).ok()
    }

    fn fetch(&self) -> Result<ModelsDevCatalog, CoreError> {
        let response = self
            .http
            .get(&self.url)
            .send()
            .map_err(|_| CoreError::from_code(codes::NETWORK_UNREACHABLE))?;
        if !response.status().is_success() {
            return Err(CoreError::from_code(codes::UPSTREAM_UNAVAILABLE));
        }
        let bytes = response
            .bytes()
            .map_err(|_| CoreError::from_code(codes::NETWORK_UNREACHABLE))?;
        if bytes.len() > MAX_BODY_BYTES {
            return Err(CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR));
        }
        let body = String::from_utf8(bytes.to_vec())
            .map_err(|_| CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR))?;
        ModelsDevCatalog::parse(&body)
    }

    fn read_cache(&self) -> Option<CacheFile> {
        let body = fs::read_to_string(&self.cache_path).ok()?;
        serde_json::from_str(&body).ok()
    }

    fn write_cache(&self, catalog: &ModelsDevCatalog) -> Result<(), CoreError> {
        let body = serde_json::to_string(&cache_body(catalog))
            .map_err(|_| CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR))?;
        let cached = CacheFile {
            fetched_at_ms: now_ms(),
            body,
        };
        let encoded = serde_json::to_string(&cached)
            .map_err(|_| CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR))?;
        fs::write(&self.cache_path, encoded)
            .map_err(|_| CoreError::from_code(codes::NETWORK_UNREACHABLE))
    }
}

#[derive(Debug, Serialize, Deserialize)]
struct CacheFile {
    fetched_at_ms: i64,
    body: String,
}

fn catalog_id_for(kind: &str, base_url: Option<&str>) -> Option<&'static str> {
    match kind {
        "chatgpt" | "openai" => Some("openai"),
        "anthropic" => Some("anthropic"),
        "gemini" => Some("google"),
        "deepseek" => Some("deepseek"),
        "kimi" => Some(if host_contains(base_url, "moonshot.ai") {
            "moonshotai"
        } else {
            "moonshotai-cn"
        }),
        "glm" => Some("zhipuai"),
        "minimax" => Some(if host_contains(base_url, "minimax.io") {
            "minimax"
        } else {
            "minimax-cn"
        }),
        "qwen" => Some(if host_contains(base_url, "dashscope-intl") {
            "alibaba"
        } else {
            "alibaba-cn"
        }),
        "openrouter" => Some("openrouter"),
        "lmstudio" => Some("lmstudio"),
        _ => catalog_id_for_host(base_url),
    }
}

fn catalog_id_for_host(base_url: Option<&str>) -> Option<&'static str> {
    let host = base_url?.to_ascii_lowercase();
    if host.contains("api.openai.com") {
        Some("openai")
    } else if host.contains("api.anthropic.com") {
        Some("anthropic")
    } else if host.contains("generativelanguage.googleapis.com") {
        Some("google")
    } else if host.contains("api.deepseek.com") {
        Some("deepseek")
    } else if host.contains("moonshot.cn") {
        Some("moonshotai-cn")
    } else if host.contains("moonshot.ai") {
        Some("moonshotai")
    } else if host.contains("bigmodel.cn") {
        Some("zhipuai")
    } else if host.contains("minimaxi.com") {
        Some("minimax-cn")
    } else if host.contains("minimax.io") {
        Some("minimax")
    } else if host.contains("dashscope-intl") {
        Some("alibaba")
    } else if host.contains("dashscope") {
        Some("alibaba-cn")
    } else if host.contains("openrouter.ai") {
        Some("openrouter")
    } else {
        None
    }
}

fn host_contains(base_url: Option<&str>, needle: &str) -> bool {
    base_url
        .map(|value| value.to_ascii_lowercase().contains(needle))
        .unwrap_or(false)
}

fn parse_model(model_id: &str, model: &Value) -> Option<ModelMeta> {
    let object = model.as_object()?;
    let name = object
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .unwrap_or(model_id)
        .to_string();
    let reasoning = object
        .get("reasoning")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let efforts = parse_efforts(
        object
            .get("efforts")
            .or_else(|| object.get("reasoning_options")),
    );
    let image = object
        .get("image")
        .and_then(Value::as_bool)
        .unwrap_or_else(|| {
            object
                .get("modalities")
                .and_then(|value| value.get("input"))
                .and_then(Value::as_array)
                .map(|items| items.iter().any(|item| item.as_str() == Some("image")))
                .unwrap_or(false)
        });
    let context = read_u32(
        object
            .get("context")
            .or_else(|| object.get("limit").and_then(|value| value.get("context"))),
    );
    let output = read_u32(
        object
            .get("output")
            .or_else(|| object.get("limit").and_then(|value| value.get("output"))),
    );
    let input_price_micros = read_micros(object.get("input_price_micros")).or_else(|| {
        read_price(
            object
                .get("input_cost")
                .or_else(|| object.get("cost").and_then(|value| value.get("input"))),
        )
    });
    let output_price_micros = read_micros(object.get("output_price_micros")).or_else(|| {
        read_price(
            object
                .get("output_cost")
                .or_else(|| object.get("cost").and_then(|value| value.get("output"))),
        )
    });
    Some(ModelMeta {
        name,
        reasoning,
        efforts,
        image,
        context,
        output,
        input_price_micros,
        output_price_micros,
    })
}

fn parse_efforts(value: Option<&Value>) -> Vec<String> {
    let Some(value) = value else {
        return Vec::new();
    };
    if let Some(items) = value.as_array() {
        let mut efforts = Vec::new();
        for item in items {
            if let Some(text) = item.as_str() {
                push_effort(&mut efforts, text);
                continue;
            }
            if item.get("type").and_then(Value::as_str) == Some("effort") {
                if let Some(values) = item.get("values").and_then(Value::as_array) {
                    for effort in values {
                        if let Some(text) = effort.as_str() {
                            push_effort(&mut efforts, text);
                        }
                    }
                }
            }
        }
        return efforts;
    }
    Vec::new()
}

fn push_effort(efforts: &mut Vec<String>, value: &str) {
    let value = value.trim();
    if !value.is_empty() && !efforts.iter().any(|existing| existing == value) {
        efforts.push(value.to_string());
    }
}

fn read_u32(value: Option<&Value>) -> Option<u32> {
    let number = value?.as_u64()?;
    u32::try_from(number).ok().filter(|value| *value > 0)
}

fn read_micros(value: Option<&Value>) -> Option<i64> {
    let number = value?.as_i64()?;
    (number >= 0).then_some(number)
}

fn read_price(value: Option<&Value>) -> Option<i64> {
    let number = value?.as_f64()?;
    if !number.is_finite() || number < 0.0 {
        return None;
    }
    let micros = (number * 1_000_000.0).round();
    if micros > i64::MAX as f64 {
        return None;
    }
    Some(micros as i64)
}

fn cache_body(catalog: &ModelsDevCatalog) -> Value {
    let mut providers = serde_json::Map::new();
    for (provider_id, models) in &catalog.providers {
        let mut encoded = serde_json::Map::new();
        for (model_id, meta) in models {
            encoded.insert(
                model_id.clone(),
                serde_json::json!({
                    "name": meta.name,
                    "reasoning": meta.reasoning,
                    "efforts": meta.efforts,
                    "image": meta.image,
                    "context": meta.context,
                    "output": meta.output,
                    "input_price_micros": meta.input_price_micros,
                    "output_price_micros": meta.output_price_micros,
                }),
            );
        }
        providers.insert(provider_id.clone(), Value::Object(encoded));
    }
    Value::Object(providers)
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| i64::try_from(duration.as_millis()).unwrap_or(i64::MAX))
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    const FIXTURE: &str = r#"{
      "anthropic": {
        "models": {
          "claude-sonnet-4-5": {
            "name": "Claude Sonnet 4.5",
            "reasoning": true,
            "reasoning_options": [{"type": "effort", "values": ["low", "high"]}],
            "modalities": {"input": ["text", "image"]},
            "limit": {"context": 200000, "output": 64000},
            "cost": {"input": 3, "output": 15.5}
          }
        }
      },
      "openai": {
        "models": {
          "shared-id": {"name": "OpenAI Shared", "cost": {"input": 1, "output": 2}}
        }
      },
      "google": {
        "models": {
          "shared-id": {"name": "Google Shared"}
        }
      }
    }"#;

    #[test]
    fn parses_public_catalog_and_converts_prices() {
        let catalog = ModelsDevCatalog::parse(FIXTURE).unwrap();
        let meta = catalog
            .lookup("anthropic", None, "claude-sonnet-4-5")
            .unwrap();
        assert_eq!(meta.name, "Claude Sonnet 4.5");
        assert!(meta.reasoning);
        assert_eq!(meta.efforts, vec!["low", "high"]);
        assert!(meta.image);
        assert_eq!(meta.context, Some(200000));
        assert_eq!(meta.output, Some(64000));
        assert_eq!(meta.input_price_micros, Some(3_000_000));
        assert_eq!(meta.output_price_micros, Some(15_500_000));
    }

    #[test]
    fn custom_lookup_requires_a_unique_or_prefixed_id() {
        let catalog = ModelsDevCatalog::parse(FIXTURE).unwrap();
        assert!(catalog.lookup("custom", None, "shared-id").is_none());
        assert_eq!(
            catalog
                .lookup("custom", None, "anthropic/claude-sonnet-4-5")
                .unwrap()
                .name,
            "Claude Sonnet 4.5"
        );
        assert!(catalog
            .lookup("cursor", None, "claude-sonnet-4-5")
            .is_none());
        assert!(catalog
            .lookup("ollama", None, "claude-sonnet-4-5")
            .is_none());
    }

    #[test]
    fn seed_contains_preset_catalogs() {
        let catalog = ModelsDevCatalog::seed();
        assert!(catalog.lookup("openai", None, "gpt-4o").is_some());
        assert!(catalog
            .lookup("kimi", Some("https://api.moonshot.cn/v1"), "kimi-k3")
            .is_some());
    }

    #[test]
    fn cache_body_keeps_integer_prices() {
        let catalog = ModelsDevCatalog::parse(FIXTURE).unwrap();
        let encoded = cache_body(&catalog).to_string();
        let restored = ModelsDevCatalog::parse(&encoded).unwrap();
        let meta = restored
            .lookup("anthropic", None, "claude-sonnet-4-5")
            .unwrap();
        assert_eq!(meta.input_price_micros, Some(3_000_000));
        assert_eq!(meta.output_price_micros, Some(15_500_000));
    }
}
