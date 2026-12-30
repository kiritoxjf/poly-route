//! SQLite persistence and encrypted secret vault for PolyRoute.
//!
//! Migrations are append-only and keyed by `PRAGMA user_version`. Secrets are
//! encrypted with AES-256-GCM before they reach SQLite; plaintext never leaves
//! this crate or appears in DTOs/logs.

#![forbid(unsafe_code)]

use std::path::Path;

use aes_gcm::aead::{Aead, KeyInit, OsRng};
use aes_gcm::{AeadCore, Aes256Gcm, Nonce};
use base64::Engine;
use polyroute_core::codes;
use polyroute_core::CoreError;
use rusqlite::{params, Connection, OptionalExtension, Transaction};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use thiserror::Error;
use zeroize::Zeroize;

/// Current schema version. Bump only by appending a migration.
pub const SCHEMA_VERSION: u32 = 12;

/// Cursor checkpoint bytes and KV blob pairs stored for one conversation.
pub type CursorConversationState = (Vec<u8>, Vec<(Vec<u8>, Vec<u8>)>);

/// Provider kinds backed by API-key accounts: custom plus built-in presets.
pub const API_KEY_PROVIDER_KINDS: &[&str] = &[
    "custom",
    "chatgpt",
    "openai",
    "anthropic",
    "gemini",
    "deepseek",
    "kimi",
    "glm",
    "minimax",
    "qwen",
    "openrouter",
    "ollama",
    "lmstudio",
];

/// Returns whether `kind` is an API-key (custom or preset) provider.
pub fn is_api_key_provider_kind(kind: &str) -> bool {
    API_KEY_PROVIDER_KINDS.contains(&kind)
}

/// Storage failure mapped to a stable Core error at the FFI boundary.
#[derive(Debug, Error)]
pub enum StorageError {
    #[error("database operation failed")]
    Database(#[from] rusqlite::Error),
    #[error("vault operation failed")]
    Vault,
    #[error("migration failed: {0}")]
    Migration(&'static str),
}

impl From<StorageError> for CoreError {
    fn from(error: StorageError) -> Self {
        match error {
            StorageError::Migration(_) => CoreError::from_code(codes::STORAGE_MIGRATION_FAILED),
            StorageError::Vault => CoreError::from_code(codes::CRYPTO_VAULT_UNAVAILABLE),
            StorageError::Database(_) => CoreError::from_code(codes::STORAGE_FAILED),
        }
    }
}

/// Provider row persisted in SQLite.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProviderRecord {
    pub id: String,
    pub kind: String,
    pub name: String,
    pub protocol: Option<String>,
    pub base_url: Option<String>,
    pub allow_insecure_http: bool,
    pub enabled: bool,
    pub plan_name: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Account row. `secret_ref` never leaves the storage layer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AccountRow {
    pub id: String,
    pub provider_id: String,
    pub label: String,
    pub status: String,
    pub secret_ref: String,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Model catalog row.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ModelRecord {
    pub provider_id: String,
    pub model_id: String,
    pub display_name: String,
    pub supports_thinking: bool,
    pub supports_images: bool,
    pub context_token_limit: Option<u32>,
    pub context_token_limit_max: Option<u32>,
    pub price_milli: Option<u32>,
    /// Max output tokens from models.dev, when known.
    pub max_output_tokens: Option<u32>,
    /// Comma-separated reasoning effort values from models.dev.
    pub reasoning_levels: Option<String>,
    /// USD per million input tokens, in micro-USD.
    pub input_price_micros: Option<i64>,
    /// USD per million output tokens, in micro-USD.
    pub output_price_micros: Option<i64>,
    pub updated_at_ms: i64,
    pub enabled: bool,
}

/// Conversation row.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ConversationRecord {
    pub id: String,
    pub title: String,
    pub provider_id: String,
    pub model_id: String,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Persisted chat message row.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatMessageRecord {
    pub seq: u32,
    pub conversation_id: String,
    pub role: String,
    pub content: String,
    pub created_at_ms: i64,
    pub model_id: Option<String>,
    pub duration_ms: Option<u64>,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub thinking: Option<String>,
    pub thinking_duration_ms: Option<u64>,
}

/// Usage recorded for one completed assistant turn. Missing upstream values stay unset.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct AssistantTurnMeta {
    pub model_id: Option<String>,
    pub duration_ms: Option<u64>,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub thinking: Option<String>,
    pub thinking_duration_ms: Option<u64>,
}

/// One finished chat turn recorded in the usage ledger. Message text is not stored.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsageRecord {
    pub id: String,
    pub conversation_id: String,
    pub provider_id: String,
    pub provider_name: String,
    pub account_id: Option<String>,
    pub model_id: String,
    pub created_at_ms: i64,
    pub duration_ms: Option<u64>,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    /// Cache-read tokens reported by the upstream. Unset when not reported.
    pub cache_read_tokens: Option<u64>,
    pub cost_micros: Option<i64>,
    pub status: String,
    pub error_code: Option<String>,
}

/// Fields written when a chat turn finishes.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NewUsageRecord {
    pub conversation_id: String,
    pub provider_id: String,
    pub provider_name: String,
    pub account_id: Option<String>,
    pub model_id: String,
    pub duration_ms: Option<u64>,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub cache_read_tokens: Option<u64>,
    pub cost_micros: Option<i64>,
    pub status: String,
    pub error_code: Option<String>,
}

/// Totals for one usage range. Token and cost sums stay unset when no row reported them.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct UsageSummary {
    pub request_count: u64,
    pub success_count: u64,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub cache_read_tokens: Option<u64>,
    pub cost_micros: Option<i64>,
    pub unknown_cost_count: u64,
}

/// One local calendar day that has at least one usage row.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsageDay {
    /// Local midnight of the day, as UTC milliseconds.
    pub day_start_ms: i64,
    pub request_count: u64,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub cache_read_tokens: Option<u64>,
    pub cost_micros: Option<i64>,
}

/// Usage grouped by provider, model, or account.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsageBreakdownRow {
    pub key: String,
    pub label: String,
    pub request_count: u64,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub cache_read_tokens: Option<u64>,
    pub cost_micros: Option<i64>,
}

#[derive(Debug, Serialize, Deserialize)]
struct VaultSecretPayload {
    access_token: String,
    refresh_token: String,
}

impl Drop for VaultSecretPayload {
    fn drop(&mut self) {
        self.access_token.zeroize();
        self.refresh_token.zeroize();
    }
}

/// SQLite handle plus AES-256-GCM vault keyed by a hashed master key.
pub struct Storage {
    connection: Connection,
    cipher: Aes256Gcm,
}

impl Storage {
    /// Opens the database under `data_dir`, runs migrations, and initializes
    /// the vault from the caller-provided master key material.
    pub fn open(data_dir: &Path, master_key: &[u8]) -> Result<Self, StorageError> {
        if master_key.len() < 32 {
            return Err(StorageError::Migration("master key too short"));
        }
        std::fs::create_dir_all(data_dir).map_err(|_| StorageError::Migration("data dir"))?;
        let path = data_dir.join("polyroute.sqlite3");
        let connection = Connection::open(path)?;
        connection.pragma_update(None, "foreign_keys", "ON")?;
        connection.pragma_update(None, "journal_mode", "WAL")?;
        migrate(&connection)?;
        let mut hasher = Sha256::new();
        hasher.update(master_key);
        let key = hasher.finalize();
        let cipher = Aes256Gcm::new_from_slice(&key).map_err(|_| StorageError::Vault)?;
        Ok(Self { connection, cipher })
    }

    /// Returns the current SQLite schema version after migrations.
    pub fn schema_version(&self) -> Result<u32, StorageError> {
        let version: u32 = self
            .connection
            .pragma_query_value(None, "user_version", |row| row.get(0))?;
        Ok(version)
    }

    /// Ensures the built-in Cursor provider exists and returns it.
    pub fn ensure_cursor_provider(&mut self, now_ms: i64) -> Result<ProviderRecord, StorageError> {
        if let Some(existing) = self.find_provider_by_kind("cursor")? {
            return Ok(existing);
        }
        let id = new_id();
        self.connection.execute(
            "INSERT INTO providers (id, kind, name, created_at_ms, updated_at_ms)
             VALUES (?1, 'cursor', 'Cursor', ?2, ?2)",
            params![id, now_ms],
        )?;
        Ok(ProviderRecord {
            id,
            kind: "cursor".to_string(),
            name: "Cursor".to_string(),
            protocol: None,
            base_url: None,
            allow_insecure_http: false,
            enabled: true,
            plan_name: None,
            created_at_ms: now_ms,
            updated_at_ms: now_ms,
        })
    }

    /// Inserts a custom API-key provider and returns the stored row.
    pub fn create_custom_provider(
        &mut self,
        name: &str,
        protocol: &str,
        base_url: &str,
        allow_insecure_http: bool,
        now_ms: i64,
    ) -> Result<ProviderRecord, StorageError> {
        self.create_api_key_provider(
            "custom",
            name,
            protocol,
            base_url,
            allow_insecure_http,
            now_ms,
        )
    }

    /// Inserts an API-key provider with an explicit kind and returns the stored row.
    pub fn create_api_key_provider(
        &mut self,
        kind: &str,
        name: &str,
        protocol: &str,
        base_url: &str,
        allow_insecure_http: bool,
        now_ms: i64,
    ) -> Result<ProviderRecord, StorageError> {
        let id = new_id();
        self.connection.execute(
            "INSERT INTO providers (id, kind, name, protocol, base_url, allow_insecure_http,
             created_at_ms, updated_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?7)",
            params![
                id,
                kind,
                name,
                protocol,
                base_url,
                i64::from(allow_insecure_http),
                now_ms
            ],
        )?;
        Ok(ProviderRecord {
            id,
            kind: kind.to_string(),
            name: name.to_string(),
            protocol: Some(protocol.to_string()),
            base_url: Some(base_url.to_string()),
            allow_insecure_http,
            enabled: true,
            plan_name: None,
            created_at_ms: now_ms,
            updated_at_ms: now_ms,
        })
    }

    /// Lists providers ordered by creation time.
    /// Updates the editable fields of a custom provider and its account label.
    pub fn update_custom_provider(
        &mut self,
        provider_id: &str,
        name: &str,
        protocol: &str,
        base_url: &str,
        allow_insecure_http: bool,
        now_ms: i64,
    ) -> Result<ProviderRecord, StorageError> {
        let tx = self.connection.transaction()?;
        let existing: Option<(String, String)> = tx
            .query_row(
                "SELECT kind, name FROM providers WHERE id = ?1",
                params![provider_id],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .optional()?;
        let Some((kind, old_name)) = existing else {
            return Err(StorageError::Database(rusqlite::Error::QueryReturnedNoRows));
        };
        if !is_api_key_provider_kind(&kind) {
            return Err(StorageError::Database(rusqlite::Error::QueryReturnedNoRows));
        }
        let changed = tx.execute(
            "UPDATE providers SET name = ?1, protocol = ?2, base_url = ?3,
             allow_insecure_http = ?4, updated_at_ms = ?5
             WHERE id = ?6",
            params![
                name,
                protocol,
                base_url,
                i64::from(allow_insecure_http),
                now_ms,
                provider_id
            ],
        )?;
        if changed == 0 {
            return Err(StorageError::Database(rusqlite::Error::QueryReturnedNoRows));
        }
        // Accounts created with the provider name as their default label follow
        // a rename, while explicitly named accounts keep their own label.
        if old_name != name {
            tx.execute(
                "UPDATE accounts SET label = ?1, updated_at_ms = ?2
                 WHERE provider_id = ?3 AND label = ?4",
                params![name, now_ms, provider_id, old_name],
            )?;
        }
        tx.commit()?;
        self.find_provider(provider_id)?
            .ok_or_else(|| StorageError::Database(rusqlite::Error::QueryReturnedNoRows))
    }

    pub fn list_providers(&self) -> Result<Vec<ProviderRecord>, StorageError> {
        let mut statement = self.connection.prepare(
            "SELECT id, kind, name, protocol, base_url, allow_insecure_http,
                    enabled, plan_name, created_at_ms, updated_at_ms
             FROM providers ORDER BY created_at_ms ASC, id ASC",
        )?;
        let rows = statement.query_map([], map_provider)?;
        let mut providers = Vec::new();
        for row in rows {
            providers.push(row?);
        }
        Ok(providers)
    }

    /// Looks up a provider by id.
    pub fn find_provider(&self, id: &str) -> Result<Option<ProviderRecord>, StorageError> {
        self.connection
            .query_row(
                "SELECT id, kind, name, protocol, base_url, allow_insecure_http,
                        enabled, plan_name, created_at_ms, updated_at_ms
                 FROM providers WHERE id = ?1",
                params![id],
                map_provider,
            )
            .optional()
            .map_err(Into::into)
    }

    fn find_provider_by_kind(&self, kind: &str) -> Result<Option<ProviderRecord>, StorageError> {
        self.connection
            .query_row(
                "SELECT id, kind, name, protocol, base_url, allow_insecure_http,
                        enabled, plan_name, created_at_ms, updated_at_ms
                 FROM providers WHERE kind = ?1 LIMIT 1",
                params![kind],
                map_provider,
            )
            .optional()
            .map_err(Into::into)
    }

    /// Inserts an encrypted secret and returns its opaque reference.
    pub fn put_secret(
        &mut self,
        access_token: &str,
        refresh_token: &str,
        now_ms: i64,
    ) -> Result<String, StorageError> {
        let payload = VaultSecretPayload {
            access_token: access_token.to_string(),
            refresh_token: refresh_token.to_string(),
        };
        let mut plaintext = serde_json::to_vec(&payload).map_err(|_| StorageError::Vault)?;
        let nonce = Aes256Gcm::generate_nonce(&mut OsRng);
        let ciphertext = self
            .cipher
            .encrypt(&nonce, plaintext.as_slice())
            .map_err(|_| StorageError::Vault)?;
        plaintext.zeroize();
        let mut blob = nonce.to_vec();
        blob.extend_from_slice(&ciphertext);
        let encoded = base64::engine::general_purpose::STANDARD.encode(blob);
        let secret_ref = format!("vault:{}", new_id());
        self.connection.execute(
            "INSERT INTO secrets (ref, ciphertext, created_at_ms) VALUES (?1, ?2, ?3)",
            params![secret_ref, encoded, now_ms],
        )?;
        Ok(secret_ref)
    }

    /// Returns a masked display hint without exposing the secret to callers.
    pub fn secret_hint(&self, secret_ref: &str) -> Result<Option<String>, StorageError> {
        let (access_token, _) = self.read_secret(secret_ref)?;
        let hint = if access_token.len() <= 7 {
            "••••".to_string()
        } else {
            let prefix: String = access_token.chars().take(3).collect();
            let suffix: String = access_token
                .chars()
                .rev()
                .take(4)
                .collect::<Vec<_>>()
                .into_iter()
                .rev()
                .collect();
            format!("{prefix}…{suffix}")
        };
        Ok(Some(hint))
    }

    /// Decrypts a secret by reference. Plaintext is returned only in memory.
    pub fn read_secret(&self, secret_ref: &str) -> Result<(String, String), StorageError> {
        let encoded: Option<String> = self
            .connection
            .query_row(
                "SELECT ciphertext FROM secrets WHERE ref = ?1",
                params![secret_ref],
                |row| row.get(0),
            )
            .optional()?;
        let encoded = encoded.ok_or(StorageError::Vault)?;
        let blob = base64::engine::general_purpose::STANDARD
            .decode(encoded)
            .map_err(|_| StorageError::Vault)?;
        if blob.len() <= 12 {
            return Err(StorageError::Vault);
        }
        let (nonce_bytes, ciphertext) = blob.split_at(12);
        let nonce = Nonce::from_slice(nonce_bytes);
        let mut plaintext = self
            .cipher
            .decrypt(nonce, ciphertext)
            .map_err(|_| StorageError::Vault)?;
        let payload: VaultSecretPayload =
            serde_json::from_slice(&plaintext).map_err(|_| StorageError::Vault)?;
        plaintext.zeroize();
        Ok((payload.access_token.clone(), payload.refresh_token.clone()))
    }

    /// Creates an account for a provider, or replaces the secret on the
    /// account with the same label and removes the old encrypted secret.
    pub fn upsert_account(
        &mut self,
        provider_id: &str,
        label: &str,
        access_token: &str,
        refresh_token: &str,
        now_ms: i64,
    ) -> Result<AccountRow, StorageError> {
        let secret_ref = self.put_secret(access_token, refresh_token, now_ms)?;
        let tx = self.connection.transaction()?;
        let existing_id: Option<String> = tx
            .query_row(
                "SELECT id FROM accounts WHERE provider_id = ?1 AND label = ?2
                 ORDER BY created_at_ms ASC, id ASC LIMIT 1",
                params![provider_id, label],
                |row| row.get(0),
            )
            .optional()?;
        let id = match existing_id {
            Some(existing_id) => {
                let old_ref: Option<String> = tx
                    .query_row(
                        "SELECT secret_ref FROM accounts WHERE id = ?1",
                        params![existing_id],
                        |row| row.get(0),
                    )
                    .optional()?;
                tx.execute(
                    "UPDATE accounts SET label = ?1, status = 'connected', secret_ref = ?2,
                     updated_at_ms = ?3 WHERE id = ?4",
                    params![label, secret_ref, now_ms, existing_id],
                )?;
                if let Some(old_ref) = old_ref {
                    tx.execute("DELETE FROM secrets WHERE ref = ?1", params![old_ref])?;
                }
                existing_id
            }
            None => {
                let id = new_id();
                tx.execute(
                    "INSERT INTO accounts (id, provider_id, label, status, secret_ref,
                     created_at_ms, updated_at_ms) VALUES (?1, ?2, ?3, 'connected', ?4, ?5, ?5)",
                    params![id, provider_id, label, secret_ref, now_ms],
                )?;
                id
            }
        };
        tx.commit()?;
        Ok(AccountRow {
            id,
            provider_id: provider_id.to_string(),
            label: label.to_string(),
            status: "connected".to_string(),
            secret_ref,
            created_at_ms: now_ms,
            updated_at_ms: now_ms,
        })
    }

    /// Adds a new account without replacing existing accounts of the provider.
    pub fn insert_account(
        &mut self,
        provider_id: &str,
        label: &str,
        access_token: &str,
        refresh_token: &str,
        now_ms: i64,
    ) -> Result<AccountRow, StorageError> {
        let secret_ref = self.put_secret(access_token, refresh_token, now_ms)?;
        let id = new_id();
        self.connection.execute(
            "INSERT INTO accounts (id, provider_id, label, status, secret_ref,
             created_at_ms, updated_at_ms) VALUES (?1, ?2, ?3, 'connected', ?4, ?5, ?5)",
            params![id, provider_id, label, secret_ref, now_ms],
        )?;
        Ok(AccountRow {
            id,
            provider_id: provider_id.to_string(),
            label: label.to_string(),
            status: "connected".to_string(),
            secret_ref,
            created_at_ms: now_ms,
            updated_at_ms: now_ms,
        })
    }

    /// Deletes an account and its encrypted secret. Returns false when missing.
    pub fn delete_account(&mut self, account_id: &str) -> Result<bool, StorageError> {
        let tx = self.connection.transaction()?;
        let secret_ref: Option<String> = tx
            .query_row(
                "SELECT secret_ref FROM accounts WHERE id = ?1",
                params![account_id],
                |row| row.get(0),
            )
            .optional()?;
        let Some(secret_ref) = secret_ref else {
            return Ok(false);
        };
        tx.execute("DELETE FROM accounts WHERE id = ?1", params![account_id])?;
        tx.execute("DELETE FROM secrets WHERE ref = ?1", params![secret_ref])?;
        tx.commit()?;
        Ok(true)
    }

    /// Lists accounts, optionally filtered by provider id.
    pub fn list_accounts(
        &self,
        provider_id: Option<&str>,
    ) -> Result<Vec<AccountRow>, StorageError> {
        let mut accounts = Vec::new();
        let sql_all = "SELECT id, provider_id, label, status, secret_ref, created_at_ms,
                       updated_at_ms FROM accounts ORDER BY created_at_ms ASC, id ASC";
        let sql_provider = "SELECT id, provider_id, label, status, secret_ref, created_at_ms,
                            updated_at_ms FROM accounts WHERE provider_id = ?1
                            ORDER BY created_at_ms ASC, id ASC";
        let map_row = |row: &rusqlite::Row<'_>| {
            Ok(AccountRow {
                id: row.get(0)?,
                provider_id: row.get(1)?,
                label: row.get(2)?,
                status: row.get(3)?,
                secret_ref: row.get(4)?,
                created_at_ms: row.get(5)?,
                updated_at_ms: row.get(6)?,
            })
        };
        if let Some(provider_id) = provider_id {
            let mut statement = self.connection.prepare(sql_provider)?;
            for row in statement.query_map(params![provider_id], map_row)? {
                accounts.push(row?);
            }
        } else {
            let mut statement = self.connection.prepare(sql_all)?;
            for row in statement.query_map([], map_row)? {
                accounts.push(row?);
            }
        }
        Ok(accounts)
    }

    /// Replaces the catalog for a provider atomically.
    pub fn replace_models(
        &mut self,
        provider_id: &str,
        models: &[ModelRecord],
        now_ms: i64,
    ) -> Result<(), StorageError> {
        let tx: Transaction<'_> = self.connection.transaction()?;
        tx.execute(
            "DELETE FROM models WHERE provider_id = ?1",
            params![provider_id],
        )?;
        for model in models {
            tx.execute(
                "INSERT INTO models (provider_id, model_id, display_name, supports_thinking,
                 supports_images, updated_at_ms, context_token_limit, context_token_limit_max,
                 price_milli, max_output_tokens, reasoning_levels, input_price_micros,
                 output_price_micros) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)",
                params![
                    provider_id,
                    model.model_id,
                    model.display_name,
                    i64::from(model.supports_thinking),
                    i64::from(model.supports_images),
                    now_ms,
                    model.context_token_limit.map(i64::from),
                    model.context_token_limit_max.map(i64::from),
                    model.price_milli.map(i64::from),
                    model.max_output_tokens.map(i64::from),
                    model.reasoning_levels,
                    model.input_price_micros,
                    model.output_price_micros
                ],
            )?;
        }
        tx.execute(
            "UPDATE providers SET updated_at_ms = ?1 WHERE id = ?2",
            params![now_ms, provider_id],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Inserts catalog rows without removing models the user already saved.
    pub fn insert_models(
        &mut self,
        provider_id: &str,
        models: &[ModelRecord],
        now_ms: i64,
    ) -> Result<(), StorageError> {
        let tx = self.connection.transaction()?;
        for model in models {
            tx.execute(
                "INSERT INTO models (provider_id, model_id, display_name, supports_thinking,
                 supports_images, updated_at_ms, context_token_limit, context_token_limit_max,
                 price_milli, max_output_tokens, reasoning_levels, input_price_micros,
                 output_price_micros) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)
                 ON CONFLICT(provider_id, model_id) DO UPDATE SET
                   display_name = excluded.display_name,
                   supports_thinking = excluded.supports_thinking,
                   supports_images = excluded.supports_images,
                   updated_at_ms = excluded.updated_at_ms,
                   context_token_limit = excluded.context_token_limit,
                   context_token_limit_max = excluded.context_token_limit_max,
                   price_milli = excluded.price_milli,
                   max_output_tokens = excluded.max_output_tokens,
                   reasoning_levels = excluded.reasoning_levels,
                   input_price_micros = excluded.input_price_micros,
                   output_price_micros = excluded.output_price_micros",
                params![
                    provider_id,
                    model.model_id,
                    model.display_name,
                    i64::from(model.supports_thinking),
                    i64::from(model.supports_images),
                    now_ms,
                    model.context_token_limit.map(i64::from),
                    model.context_token_limit_max.map(i64::from),
                    model.price_milli.map(i64::from),
                    model.max_output_tokens.map(i64::from),
                    model.reasoning_levels,
                    model.input_price_micros,
                    model.output_price_micros
                ],
            )?;
        }
        tx.execute(
            "UPDATE providers SET updated_at_ms = ?1 WHERE id = ?2",
            params![now_ms, provider_id],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Changes availability for the given catalog entries in a single transaction.
    /// Keeps preferences separate from the remote catalog so refreshes cannot overwrite them.
    pub fn set_models_enabled(
        &mut self,
        provider_id: &str,
        model_ids: &[String],
        enabled: bool,
    ) -> Result<bool, StorageError> {
        let tx = self.connection.transaction()?;
        if model_ids.is_empty() {
            return Ok(false);
        }
        for model_id in model_ids {
            let exists: bool = tx.query_row(
                "SELECT EXISTS(SELECT 1 FROM models WHERE provider_id = ?1 AND model_id = ?2)",
                params![provider_id, model_id],
                |row| row.get(0),
            )?;
            if !exists {
                return Ok(false);
            }
            if enabled {
                tx.execute(
                    "DELETE FROM disabled_models WHERE provider_id = ?1 AND model_id = ?2",
                    params![provider_id, model_id],
                )?;
            } else {
                tx.execute(
                    "INSERT INTO disabled_models (provider_id, model_id) VALUES (?1, ?2)
                     ON CONFLICT(provider_id, model_id) DO NOTHING",
                    params![provider_id, model_id],
                )?;
                tx.execute(
                    "DELETE FROM settings WHERE key = 'default_model' AND value = ?1",
                    params![format!("{provider_id}\n{model_id}")],
                )?;
            }
        }
        tx.commit()?;
        Ok(true)
    }

    /// Lists cached models for a provider.
    pub fn list_models(&self, provider_id: &str) -> Result<Vec<ModelRecord>, StorageError> {
        let mut statement = self.connection.prepare(
            "SELECT m.provider_id, m.model_id, m.display_name, m.supports_thinking,
             m.supports_images, m.updated_at_ms, d.model_id IS NULL,
             m.context_token_limit, m.context_token_limit_max, m.price_milli,
             m.max_output_tokens, m.reasoning_levels, m.input_price_micros, m.output_price_micros
             FROM models m LEFT JOIN disabled_models d USING (provider_id, model_id)
             WHERE m.provider_id = ?1 ORDER BY m.model_id ASC",
        )?;
        let rows = statement.query_map(params![provider_id], |row| {
            Ok(ModelRecord {
                provider_id: row.get(0)?,
                model_id: row.get(1)?,
                display_name: row.get(2)?,
                supports_thinking: row.get::<_, i64>(3)? != 0,
                supports_images: row.get(4)?,
                updated_at_ms: row.get(5)?,
                enabled: row.get(6)?,
                context_token_limit: row.get::<_, Option<i64>>(7)?.and_then(u32_from_i64),
                context_token_limit_max: row.get::<_, Option<i64>>(8)?.and_then(u32_from_i64),
                price_milli: row.get::<_, Option<i64>>(9)?.and_then(u32_from_i64),
                max_output_tokens: row.get::<_, Option<i64>>(10)?.and_then(u32_from_i64),
                reasoning_levels: row.get(11)?,
                input_price_micros: row.get(12)?,
                output_price_micros: row.get(13)?,
            })
        })?;
        let mut models = Vec::new();
        for row in rows {
            models.push(row?);
        }
        Ok(models)
    }

    /// Looks up one cached model.
    pub fn find_model(
        &self,
        provider_id: &str,
        model_id: &str,
    ) -> Result<Option<ModelRecord>, StorageError> {
        self.connection
            .query_row(
                "SELECT m.provider_id, m.model_id, m.display_name, m.supports_thinking,
                 m.supports_images, m.updated_at_ms, d.model_id IS NULL,
                 m.context_token_limit, m.context_token_limit_max, m.price_milli,
                 m.max_output_tokens, m.reasoning_levels, m.input_price_micros, m.output_price_micros
                 FROM models m LEFT JOIN disabled_models d USING (provider_id, model_id)
                 WHERE m.provider_id = ?1 AND m.model_id = ?2",
                params![provider_id, model_id],
                |row| {
                    Ok(ModelRecord {
                        provider_id: row.get(0)?,
                        model_id: row.get(1)?,
                        display_name: row.get(2)?,
                        supports_thinking: row.get::<_, i64>(3)? != 0,
                        supports_images: row.get(4)?,
                        updated_at_ms: row.get(5)?,
                        enabled: row.get(6)?,
                        context_token_limit: row.get::<_, Option<i64>>(7)?.and_then(u32_from_i64),
                        context_token_limit_max: row
                            .get::<_, Option<i64>>(8)?
                            .and_then(u32_from_i64),
                        price_milli: row.get::<_, Option<i64>>(9)?.and_then(u32_from_i64),
                        max_output_tokens: row.get::<_, Option<i64>>(10)?.and_then(u32_from_i64),
                        reasoning_levels: row.get(11)?,
                        input_price_micros: row.get(12)?,
                        output_price_micros: row.get(13)?,
                    })
                },
            )
            .optional()
            .map_err(Into::into)
    }

    /// Reads the persisted default model selection, if any.
    pub fn get_default_model(&self) -> Result<Option<(String, String)>, StorageError> {
        let value: Option<String> = self
            .connection
            .query_row(
                "SELECT value FROM settings WHERE key = 'default_model'",
                [],
                |row| row.get(0),
            )
            .optional()?;
        let Some(value) = value else {
            return Ok(None);
        };
        let parsed: Option<(String, String)> = value
            .split_once('\n')
            .map(|(provider, model)| (provider.to_string(), model.to_string()));
        Ok(parsed)
    }

    /// Enables or disables a provider. Returns false when the id is unknown.
    pub fn set_provider_enabled(
        &mut self,
        provider_id: &str,
        enabled: bool,
        now_ms: i64,
    ) -> Result<bool, StorageError> {
        let changed = self.connection.execute(
            "UPDATE providers SET enabled = ?1, updated_at_ms = ?2 WHERE id = ?3",
            params![i64::from(enabled), now_ms, provider_id],
        )?;
        Ok(changed == 1)
    }

    /// Updates the display label of the provider's account.
    pub fn set_account_label(
        &mut self,
        provider_id: &str,
        label: &str,
        now_ms: i64,
    ) -> Result<(), StorageError> {
        self.connection.execute(
            "UPDATE accounts SET label = ?1, updated_at_ms = ?2 WHERE provider_id = ?3",
            params![label, now_ms, provider_id],
        )?;
        Ok(())
    }

    /// Stores the subscription plan label. The value is display text, never a secret.
    pub fn set_provider_plan(
        &mut self,
        provider_id: &str,
        plan_name: Option<&str>,
        now_ms: i64,
    ) -> Result<(), StorageError> {
        self.connection.execute(
            "UPDATE providers SET plan_name = ?1, updated_at_ms = ?2 WHERE id = ?3",
            params![plan_name, now_ms, provider_id],
        )?;
        Ok(())
    }

    /// Clears the persisted default model selection.
    pub fn clear_default_model(&mut self) -> Result<(), StorageError> {
        self.connection
            .execute("DELETE FROM settings WHERE key = 'default_model'", [])?;
        Ok(())
    }

    /// Persists the default model selection.
    pub fn set_default_model(
        &mut self,
        provider_id: &str,
        model_id: &str,
        now_ms: i64,
    ) -> Result<(), StorageError> {
        let value = format!("{provider_id}\n{model_id}");
        self.connection.execute(
            "INSERT INTO settings (key, value, updated_at_ms) VALUES ('default_model', ?1, ?2)
             ON CONFLICT(key) DO UPDATE SET value = excluded.value,
             updated_at_ms = excluded.updated_at_ms",
            params![value, now_ms],
        )?;
        Ok(())
    }

    /// Creates a new conversation.
    pub fn create_conversation(
        &mut self,
        provider_id: &str,
        model_id: &str,
        title: &str,
        now_ms: i64,
    ) -> Result<ConversationRecord, StorageError> {
        let id = new_id();
        self.connection.execute(
            "INSERT INTO conversations (id, title, provider_id, model_id, created_at_ms,
             updated_at_ms) VALUES (?1, ?2, ?3, ?4, ?5, ?5)",
            params![id, title, provider_id, model_id, now_ms],
        )?;
        Ok(ConversationRecord {
            id,
            title: title.to_string(),
            provider_id: provider_id.to_string(),
            model_id: model_id.to_string(),
            created_at_ms: now_ms,
            updated_at_ms: now_ms,
        })
    }

    /// Appends a message and returns the stored row.
    pub fn append_message(
        &mut self,
        conversation_id: &str,
        role: &str,
        content: &str,
        now_ms: i64,
    ) -> Result<ChatMessageRecord, StorageError> {
        self.append_message_with_meta(
            conversation_id,
            role,
            content,
            now_ms,
            AssistantTurnMeta::default(),
        )
    }

    /// Appends a message with optional assistant-turn usage and returns the stored row.
    pub fn append_message_with_meta(
        &mut self,
        conversation_id: &str,
        role: &str,
        content: &str,
        now_ms: i64,
        meta: AssistantTurnMeta,
    ) -> Result<ChatMessageRecord, StorageError> {
        self.connection.execute(
            "INSERT INTO messages (
                conversation_id, role, content, created_at_ms,
                model_id, duration_ms, input_tokens, output_tokens,
                thinking, thinking_duration_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
            params![
                conversation_id,
                role,
                content,
                now_ms,
                meta.model_id,
                meta.duration_ms.map(|value| value as i64),
                meta.input_tokens.map(|value| value as i64),
                meta.output_tokens.map(|value| value as i64),
                meta.thinking,
                meta.thinking_duration_ms.map(|value| value as i64),
            ],
        )?;
        let seq = self.connection.last_insert_rowid() as u32;
        self.connection.execute(
            "UPDATE conversations SET updated_at_ms = ?1 WHERE id = ?2",
            params![now_ms, conversation_id],
        )?;
        Ok(ChatMessageRecord {
            seq,
            conversation_id: conversation_id.to_string(),
            role: role.to_string(),
            content: content.to_string(),
            created_at_ms: now_ms,
            model_id: meta.model_id,
            duration_ms: meta.duration_ms,
            input_tokens: meta.input_tokens,
            output_tokens: meta.output_tokens,
            thinking: meta.thinking,
            thinking_duration_ms: meta.thinking_duration_ms,
        })
    }

    /// Lists conversations ordered by most recent activity.
    pub fn list_conversations(&self) -> Result<Vec<ConversationRecord>, StorageError> {
        let mut statement = self.connection.prepare(
            "SELECT id, title, provider_id, model_id, created_at_ms, updated_at_ms
             FROM conversations ORDER BY updated_at_ms DESC, created_at_ms DESC, id ASC",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(ConversationRecord {
                id: row.get(0)?,
                title: row.get(1)?,
                provider_id: row.get(2)?,
                model_id: row.get(3)?,
                created_at_ms: row.get(4)?,
                updated_at_ms: row.get(5)?,
            })
        })?;
        let mut conversations = Vec::new();
        for row in rows {
            conversations.push(row?);
        }
        Ok(conversations)
    }

    /// Lists messages in a conversation in insertion order.
    pub fn list_messages(
        &self,
        conversation_id: &str,
    ) -> Result<Vec<ChatMessageRecord>, StorageError> {
        let mut statement = self.connection.prepare(
            "SELECT seq, conversation_id, role, content, created_at_ms,
                    model_id, duration_ms, input_tokens, output_tokens,
                    thinking, thinking_duration_ms
             FROM messages WHERE conversation_id = ?1 ORDER BY seq ASC",
        )?;
        let rows = statement.query_map(params![conversation_id], |row| {
            Ok(ChatMessageRecord {
                seq: row.get::<_, i64>(0)? as u32,
                conversation_id: row.get(1)?,
                role: row.get(2)?,
                content: row.get(3)?,
                created_at_ms: row.get(4)?,
                model_id: row.get(5)?,
                duration_ms: row.get::<_, Option<i64>>(6)?.map(|value| value as u64),
                input_tokens: row.get::<_, Option<i64>>(7)?.map(|value| value as u64),
                output_tokens: row.get::<_, Option<i64>>(8)?.map(|value| value as u64),
                thinking: row.get(9)?,
                thinking_duration_ms: row.get::<_, Option<i64>>(10)?.map(|value| value as u64),
            })
        })?;
        let mut messages = Vec::new();
        for row in rows {
            messages.push(row?);
        }
        Ok(messages)
    }

    /// Loads the Cursor checkpoint and KV blobs saved for a conversation.
    ///
    /// Missing state is an empty checkpoint and no blobs. Blob bytes stay in
    /// this process and must not be logged.
    pub fn load_cursor_state(
        &self,
        conversation_id: &str,
    ) -> Result<CursorConversationState, StorageError> {
        let checkpoint = self
            .connection
            .query_row(
                "SELECT checkpoint FROM cursor_checkpoints WHERE conversation_id = ?1",
                params![conversation_id],
                |row| row.get::<_, Vec<u8>>(0),
            )
            .optional()?
            .unwrap_or_default();
        let mut statement = self.connection.prepare(
            "SELECT blob_id, blob_data FROM cursor_blobs
             WHERE conversation_id = ?1 ORDER BY blob_id ASC",
        )?;
        let rows = statement.query_map(params![conversation_id], |row| {
            Ok((row.get::<_, Vec<u8>>(0)?, row.get::<_, Vec<u8>>(1)?))
        })?;
        let mut blobs = Vec::new();
        for row in rows {
            blobs.push(row?);
        }
        Ok((checkpoint, blobs))
    }

    /// Replaces the Cursor checkpoint and KV blobs for a conversation.
    pub fn save_cursor_state(
        &mut self,
        conversation_id: &str,
        checkpoint: &[u8],
        blobs: &[(Vec<u8>, Vec<u8>)],
        now_ms: i64,
    ) -> Result<(), StorageError> {
        let tx = self.connection.transaction()?;
        if checkpoint.is_empty() {
            tx.execute(
                "DELETE FROM cursor_checkpoints WHERE conversation_id = ?1",
                params![conversation_id],
            )?;
        } else {
            tx.execute(
                "INSERT INTO cursor_checkpoints (conversation_id, checkpoint, updated_at_ms)
                 VALUES (?1, ?2, ?3)
                 ON CONFLICT(conversation_id) DO UPDATE SET
                   checkpoint = excluded.checkpoint,
                   updated_at_ms = excluded.updated_at_ms",
                params![conversation_id, checkpoint, now_ms],
            )?;
        }
        tx.execute(
            "DELETE FROM cursor_blobs WHERE conversation_id = ?1",
            params![conversation_id],
        )?;
        for (blob_id, blob_data) in blobs {
            tx.execute(
                "INSERT INTO cursor_blobs (conversation_id, blob_id, blob_data, updated_at_ms)
                 VALUES (?1, ?2, ?3, ?4)",
                params![conversation_id, blob_id, blob_data, now_ms],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Records one finished chat turn. Message text is not stored.
    pub fn insert_usage_record(
        &mut self,
        record: &NewUsageRecord,
        now_ms: i64,
    ) -> Result<UsageRecord, StorageError> {
        let id = new_id();
        self.connection.execute(
            "INSERT INTO usage_records (
                id, conversation_id, provider_id, provider_name, account_id, model_id,
                created_at_ms, duration_ms, input_tokens, output_tokens, cache_read_tokens,
                cost_micros, status, error_code
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)",
            params![
                id,
                record.conversation_id,
                record.provider_id,
                record.provider_name,
                record.account_id,
                record.model_id,
                now_ms,
                record.duration_ms.map(|value| value as i64),
                record.input_tokens.map(|value| value as i64),
                record.output_tokens.map(|value| value as i64),
                record.cache_read_tokens.map(|value| value as i64),
                record.cost_micros,
                record.status,
                record.error_code,
            ],
        )?;
        Ok(UsageRecord {
            id,
            conversation_id: record.conversation_id.clone(),
            provider_id: record.provider_id.clone(),
            provider_name: record.provider_name.clone(),
            account_id: record.account_id.clone(),
            model_id: record.model_id.clone(),
            created_at_ms: now_ms,
            duration_ms: record.duration_ms,
            input_tokens: record.input_tokens,
            output_tokens: record.output_tokens,
            cache_read_tokens: record.cache_read_tokens,
            cost_micros: record.cost_micros,
            status: record.status.clone(),
            error_code: record.error_code.clone(),
        })
    }

    /// Summarizes usage rows whose timestamp is in `[from_ms, to_ms]`.
    pub fn usage_summary(&self, from_ms: i64, to_ms: i64) -> Result<UsageSummary, StorageError> {
        self.connection
            .query_row(
                "SELECT COUNT(*),
                    COALESCE(SUM(CASE WHEN status = 'ok' THEN 1 ELSE 0 END), 0),
                    SUM(input_tokens),
                    SUM(output_tokens),
                    SUM(cache_read_tokens),
                    SUM(cost_micros),
                    COALESCE(SUM(CASE WHEN cost_micros IS NULL THEN 1 ELSE 0 END), 0)
             FROM usage_records
             WHERE created_at_ms >= ?1 AND created_at_ms <= ?2",
                params![from_ms, to_ms],
                |row| {
                    Ok(UsageSummary {
                        request_count: row.get::<_, i64>(0)? as u64,
                        success_count: row.get::<_, i64>(1)? as u64,
                        input_tokens: row.get::<_, Option<i64>>(2)?.map(|value| value as u64),
                        output_tokens: row.get::<_, Option<i64>>(3)?.map(|value| value as u64),
                        cache_read_tokens: row.get::<_, Option<i64>>(4)?.map(|value| value as u64),
                        cost_micros: row.get(5)?,
                        unknown_cost_count: row.get::<_, i64>(6)? as u64,
                    })
                },
            )
            .map_err(StorageError::from)
    }

    /// Lists usage rows in `[from_ms, to_ms]`, newest first.
    pub fn list_usage_records(
        &self,
        from_ms: i64,
        to_ms: i64,
        limit: u32,
        offset: u32,
    ) -> Result<Vec<UsageRecord>, StorageError> {
        let mut statement = self.connection.prepare(
            "SELECT id, conversation_id, provider_id, provider_name, account_id, model_id,
                    created_at_ms, duration_ms, input_tokens, output_tokens, cache_read_tokens,
                    cost_micros, status, error_code
             FROM usage_records
             WHERE created_at_ms >= ?1 AND created_at_ms <= ?2
             ORDER BY created_at_ms DESC, id DESC
             LIMIT ?3 OFFSET ?4",
        )?;
        let rows = statement.query_map(
            params![from_ms, to_ms, i64::from(limit), i64::from(offset)],
            |row| {
                Ok(UsageRecord {
                    id: row.get(0)?,
                    conversation_id: row.get(1)?,
                    provider_id: row.get(2)?,
                    provider_name: row.get(3)?,
                    account_id: row.get(4)?,
                    model_id: row.get(5)?,
                    created_at_ms: row.get(6)?,
                    duration_ms: row.get::<_, Option<i64>>(7)?.map(|value| value as u64),
                    input_tokens: row.get::<_, Option<i64>>(8)?.map(|value| value as u64),
                    output_tokens: row.get::<_, Option<i64>>(9)?.map(|value| value as u64),
                    cache_read_tokens: row.get::<_, Option<i64>>(10)?.map(|value| value as u64),
                    cost_micros: row.get(11)?,
                    status: row.get(12)?,
                    error_code: row.get(13)?,
                })
            },
        )?;
        let mut records = Vec::new();
        for row in rows {
            records.push(row?);
        }
        Ok(records)
    }

    /// Groups usage rows by local calendar day. `tz_offset_ms` is the local
    /// offset from UTC. Days with no rows are omitted.
    pub fn usage_daily(
        &self,
        from_ms: i64,
        to_ms: i64,
        tz_offset_ms: i64,
    ) -> Result<Vec<UsageDay>, StorageError> {
        let mut statement = self.connection.prepare(
            "SELECT ((created_at_ms + ?3) / 86400000) * 86400000 - ?3,
                    COUNT(*),
                    SUM(input_tokens),
                    SUM(output_tokens),
                    SUM(cache_read_tokens),
                    SUM(cost_micros)
             FROM usage_records
             WHERE created_at_ms >= ?1 AND created_at_ms <= ?2
             GROUP BY 1
             ORDER BY 1 ASC",
        )?;
        let rows = statement.query_map(params![from_ms, to_ms, tz_offset_ms], |row| {
            Ok(UsageDay {
                day_start_ms: row.get(0)?,
                request_count: row.get::<_, i64>(1)? as u64,
                input_tokens: row.get::<_, Option<i64>>(2)?.map(|value| value as u64),
                output_tokens: row.get::<_, Option<i64>>(3)?.map(|value| value as u64),
                cache_read_tokens: row.get::<_, Option<i64>>(4)?.map(|value| value as u64),
                cost_micros: row.get(5)?,
            })
        })?;
        let mut days = Vec::new();
        for row in rows {
            days.push(row?);
        }
        Ok(days)
    }

    /// Groups usage by provider, model, or account. Unknown groups return an empty list.
    pub fn usage_breakdown(
        &self,
        from_ms: i64,
        to_ms: i64,
        group: &str,
    ) -> Result<Vec<UsageBreakdownRow>, StorageError> {
        let sql = match group {
            "provider" => {
                "SELECT provider_id, provider_name, COUNT(*),
                        SUM(input_tokens), SUM(output_tokens), SUM(cache_read_tokens), SUM(cost_micros)
                 FROM usage_records
                 WHERE created_at_ms >= ?1 AND created_at_ms <= ?2
                 GROUP BY provider_id, provider_name
                 ORDER BY COALESCE(SUM(input_tokens), 0) + COALESCE(SUM(output_tokens), 0) DESC, provider_name ASC"
            }
            "model" => {
                "SELECT model_id, model_id, COUNT(*),
                        SUM(input_tokens), SUM(output_tokens), SUM(cache_read_tokens), SUM(cost_micros)
                 FROM usage_records
                 WHERE created_at_ms >= ?1 AND created_at_ms <= ?2
                 GROUP BY model_id
                 ORDER BY COALESCE(SUM(input_tokens), 0) + COALESCE(SUM(output_tokens), 0) DESC, model_id ASC"
            }
            "account" => {
                "SELECT COALESCE(usage_records.account_id, ''),
                        COALESCE(accounts.label, ''),
                        COUNT(*),
                        SUM(usage_records.input_tokens),
                        SUM(usage_records.output_tokens),
                        SUM(usage_records.cache_read_tokens),
                        SUM(usage_records.cost_micros)
                 FROM usage_records
                 LEFT JOIN accounts ON accounts.id = usage_records.account_id
                 WHERE usage_records.created_at_ms >= ?1 AND usage_records.created_at_ms <= ?2
                 GROUP BY usage_records.account_id
                 ORDER BY COALESCE(SUM(usage_records.input_tokens), 0)
                        + COALESCE(SUM(usage_records.output_tokens), 0) DESC"
            }
            _ => return Ok(Vec::new()),
        };
        let mut statement = self.connection.prepare(sql)?;
        let rows = statement.query_map(params![from_ms, to_ms], |row| {
            Ok(UsageBreakdownRow {
                key: row.get(0)?,
                label: row.get(1)?,
                request_count: row.get::<_, i64>(2)? as u64,
                input_tokens: row.get::<_, Option<i64>>(3)?.map(|value| value as u64),
                output_tokens: row.get::<_, Option<i64>>(4)?.map(|value| value as u64),
                cache_read_tokens: row.get::<_, Option<i64>>(5)?.map(|value| value as u64),
                cost_micros: row.get(6)?,
            })
        })?;
        let mut groups = Vec::new();
        for row in rows {
            groups.push(row?);
        }
        Ok(groups)
    }
}

fn migrate(connection: &Connection) -> Result<(), StorageError> {
    let current: u32 = connection.pragma_query_value(None, "user_version", |row| row.get(0))?;
    if current > SCHEMA_VERSION {
        return Err(StorageError::Migration("schema newer than app"));
    }
    if current < 1 {
        connection.execute_batch(
            "BEGIN;
             CREATE TABLE providers (
               id TEXT PRIMARY KEY,
               kind TEXT NOT NULL,
               name TEXT NOT NULL,
               created_at_ms INTEGER NOT NULL,
               updated_at_ms INTEGER NOT NULL
             );
             CREATE TABLE secrets (
               ref TEXT PRIMARY KEY,
               ciphertext TEXT NOT NULL,
               created_at_ms INTEGER NOT NULL
             );
             CREATE TABLE accounts (
               id TEXT PRIMARY KEY,
               provider_id TEXT NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
               label TEXT NOT NULL,
               status TEXT NOT NULL,
               secret_ref TEXT NOT NULL REFERENCES secrets(ref),
               created_at_ms INTEGER NOT NULL,
               updated_at_ms INTEGER NOT NULL
             );
             CREATE INDEX idx_accounts_provider ON accounts(provider_id);
             CREATE TABLE models (
               provider_id TEXT NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
               model_id TEXT NOT NULL,
               display_name TEXT NOT NULL,
               supports_thinking INTEGER NOT NULL,
               supports_images INTEGER NOT NULL,
               updated_at_ms INTEGER NOT NULL,
               PRIMARY KEY (provider_id, model_id)
             );
             PRAGMA user_version = 1;
             COMMIT;",
        )?;
    }
    if current < 2 {
        connection.execute_batch(
            "BEGIN;
             CREATE TABLE settings (
               key TEXT PRIMARY KEY,
               value TEXT NOT NULL,
               updated_at_ms INTEGER NOT NULL
             );
             CREATE TABLE conversations (
               id TEXT PRIMARY KEY,
               title TEXT NOT NULL,
               provider_id TEXT NOT NULL,
               model_id TEXT NOT NULL,
               created_at_ms INTEGER NOT NULL,
               updated_at_ms INTEGER NOT NULL
             );
             CREATE INDEX idx_conversations_updated ON conversations(updated_at_ms);
             CREATE TABLE messages (
               seq INTEGER PRIMARY KEY AUTOINCREMENT,
               conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
               role TEXT NOT NULL,
               content TEXT NOT NULL,
               created_at_ms INTEGER NOT NULL
             );
             CREATE INDEX idx_messages_conversation ON messages(conversation_id, seq);
             PRAGMA user_version = 2;
             COMMIT;",
        )?;
    }
    if current < 3 {
        connection.execute_batch(
            "BEGIN;
             CREATE TABLE disabled_models (
               provider_id TEXT NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
               model_id TEXT NOT NULL,
               PRIMARY KEY (provider_id, model_id)
             );
             PRAGMA user_version = 3;
             COMMIT;",
        )?;
    }
    if current < 4 {
        connection.execute_batch(
            "BEGIN;
             ALTER TABLE messages ADD COLUMN model_id TEXT;
             ALTER TABLE messages ADD COLUMN duration_ms INTEGER;
             ALTER TABLE messages ADD COLUMN input_tokens INTEGER;
             ALTER TABLE messages ADD COLUMN output_tokens INTEGER;
             PRAGMA user_version = 4;
             COMMIT;",
        )?;
    }
    if current < 5 {
        connection.execute_batch(
            "BEGIN;
             ALTER TABLE providers ADD COLUMN protocol TEXT;
             ALTER TABLE providers ADD COLUMN base_url TEXT;
             ALTER TABLE providers ADD COLUMN allow_insecure_http INTEGER NOT NULL DEFAULT 0;
             PRAGMA user_version = 5;
             COMMIT;",
        )?;
    }
    if current < 6 {
        connection.execute_batch(
            "BEGIN;
             ALTER TABLE providers ADD COLUMN enabled INTEGER NOT NULL DEFAULT 1;
             ALTER TABLE providers ADD COLUMN plan_name TEXT;
             PRAGMA user_version = 6;
             COMMIT;",
        )?;
    }
    if current < 7 {
        connection.execute_batch(
            "BEGIN;
             ALTER TABLE models ADD COLUMN context_token_limit INTEGER;
             ALTER TABLE models ADD COLUMN context_token_limit_max INTEGER;
             ALTER TABLE models ADD COLUMN price_milli INTEGER;
             PRAGMA user_version = 7;
             COMMIT;",
        )?;
    }
    if current < 8 {
        connection.execute_batch(
            "BEGIN;
             ALTER TABLE models ADD COLUMN max_output_tokens INTEGER;
             ALTER TABLE models ADD COLUMN reasoning_levels TEXT;
             ALTER TABLE models ADD COLUMN input_price_micros INTEGER;
             ALTER TABLE models ADD COLUMN output_price_micros INTEGER;
             PRAGMA user_version = 8;
             COMMIT;",
        )?;
    }
    if current < 9 {
        connection.execute_batch(
            "BEGIN;
             CREATE TABLE cursor_checkpoints (
               conversation_id TEXT PRIMARY KEY REFERENCES conversations(id) ON DELETE CASCADE,
               checkpoint BLOB NOT NULL,
               updated_at_ms INTEGER NOT NULL
             );
             CREATE TABLE cursor_blobs (
               conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
               blob_id BLOB NOT NULL,
               blob_data BLOB NOT NULL,
               updated_at_ms INTEGER NOT NULL,
               PRIMARY KEY (conversation_id, blob_id)
             );
             PRAGMA user_version = 9;
             COMMIT;",
        )?;
    }
    if current < 10 {
        connection.execute_batch(
            "BEGIN;
             ALTER TABLE messages ADD COLUMN thinking TEXT;
             ALTER TABLE messages ADD COLUMN thinking_duration_ms INTEGER;
             PRAGMA user_version = 10;
             COMMIT;",
        )?;
    }
    if current < 11 {
        connection.execute_batch(
            "BEGIN IMMEDIATE;
             CREATE TABLE usage_records (
               id TEXT PRIMARY KEY,
               conversation_id TEXT NOT NULL,
               provider_id TEXT NOT NULL,
               provider_name TEXT NOT NULL,
               account_id TEXT,
               model_id TEXT NOT NULL,
               created_at_ms INTEGER NOT NULL,
               duration_ms INTEGER,
               input_tokens INTEGER,
               output_tokens INTEGER,
               cost_micros INTEGER,
               status TEXT NOT NULL,
               error_code TEXT
             );
             CREATE INDEX usage_records_created_at ON usage_records (created_at_ms DESC);
             PRAGMA user_version = 11;
             COMMIT;",
        )?;
    }
    if current < 12 {
        connection.execute_batch(
            "BEGIN;
             ALTER TABLE usage_records ADD COLUMN cache_read_tokens INTEGER;
             PRAGMA user_version = 12;
             COMMIT;",
        )?;
    }
    Ok(())
}

fn u32_from_i64(value: i64) -> Option<u32> {
    u32::try_from(value).ok().filter(|value| *value > 0)
}

fn map_provider(row: &rusqlite::Row<'_>) -> rusqlite::Result<ProviderRecord> {
    Ok(ProviderRecord {
        id: row.get(0)?,
        kind: row.get(1)?,
        name: row.get(2)?,
        protocol: row.get(3)?,
        base_url: row.get(4)?,
        allow_insecure_http: row.get::<_, i64>(5)? != 0,
        enabled: row.get::<_, i64>(6)? != 0,
        plan_name: row.get(7)?,
        created_at_ms: row.get(8)?,
        updated_at_ms: row.get(9)?,
    })
}

fn new_id() -> String {
    use rand::RngCore;
    let mut bytes = [0u8; 16];
    rand::thread_rng().fill_bytes(&mut bytes);
    let mut out = String::with_capacity(32);
    for byte in bytes {
        out.push_str(&format!("{byte:02x}"));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_dir(label: &str) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "polyroute-storage-{label}-{}-{}",
            std::process::id(),
            new_id()
        ));
        dir
    }

    #[test]
    fn opens_latest_schema_and_vault_round_trips() {
        let dir = temp_dir("vault");
        let mut storage = Storage::open(&dir, &[7u8; 32]).expect("open");
        assert_eq!(storage.schema_version().unwrap(), SCHEMA_VERSION);
        let provider = storage.ensure_cursor_provider(10).expect("provider");
        assert_eq!(provider.kind, "cursor");
        let account = storage
            .upsert_account(
                &provider.id,
                "Cursor account",
                "access-token",
                "refresh-token",
                20,
            )
            .expect("account");
        assert!(account.secret_ref.starts_with("vault:"));
        let (access, refresh) = storage.read_secret(&account.secret_ref).expect("secret");
        assert_eq!(access, "access-token");
        assert_eq!(refresh, "refresh-token");
        // Re-authenticating replaces the secret and removes the old ciphertext.
        let updated = storage
            .upsert_account(
                &provider.id,
                "Cursor account",
                "new-access",
                "new-refresh",
                30,
            )
            .expect("updated");
        assert!(storage.read_secret(&account.secret_ref).is_err());
        assert_eq!(
            storage.read_secret(&updated.secret_ref).unwrap().0,
            "new-access"
        );
        // Different labels create independent accounts for the same provider.
        let second = storage
            .insert_account(&provider.id, "Work account", "work-token", "", 40)
            .expect("second account");
        assert_ne!(second.id, account.id);
        let extra = storage
            .upsert_account(&provider.id, "Other account", "other-token", "", 41)
            .expect("extra account");
        let accounts = storage.list_accounts(Some(&provider.id)).unwrap();
        assert_eq!(accounts.len(), 3);
        assert!(accounts.iter().any(|item| item.id == extra.id));
        // Deleting removes the account and its secret.
        assert!(storage.delete_account(&second.id).unwrap());
        assert!(!storage.delete_account(&second.id).unwrap());
        assert!(storage.read_secret(&second.secret_ref).is_err());
        assert_eq!(storage.list_accounts(Some(&provider.id)).unwrap().len(), 2);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn plaintext_secret_never_appears_in_database_file() {
        let dir = temp_dir("plaintext");
        {
            let mut storage = Storage::open(&dir, &[9u8; 32]).expect("open");
            let provider = storage.ensure_cursor_provider(1).unwrap();
            storage
                .upsert_account(
                    &provider.id,
                    "acct",
                    "SECRET_ACCESS_TOKEN",
                    "SECRET_REFRESH",
                    2,
                )
                .unwrap();
        }
        let bytes = std::fs::read(dir.join("polyroute.sqlite3")).unwrap();
        let text = String::from_utf8_lossy(&bytes);
        assert!(!text.contains("SECRET_ACCESS_TOKEN"));
        assert!(!text.contains("SECRET_REFRESH"));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn model_availability_survives_catalog_refresh_and_reopen() {
        let dir = temp_dir("model-availability");
        let mut storage = Storage::open(&dir, &[3u8; 32]).unwrap();
        let provider_id = storage.ensure_cursor_provider(1).unwrap().id;
        let model = |id: &str| ModelRecord {
            provider_id: provider_id.clone(),
            model_id: id.into(),
            display_name: id.into(),
            supports_thinking: false,
            supports_images: false,
            context_token_limit: None,
            context_token_limit_max: None,
            price_milli: None,
            max_output_tokens: None,
            reasoning_levels: None,
            input_price_micros: None,
            output_price_micros: None,
            updated_at_ms: 2,
            enabled: true,
        };
        let ids = vec!["model-a".into(), "model-a-high".into()];
        let catalog = [model("model-a"), model("model-a-high"), model("model-b")];
        storage.replace_models(&provider_id, &catalog, 2).unwrap();
        storage
            .set_default_model(&provider_id, "model-a", 3)
            .unwrap();

        // Recreate a v2 database (v3 only adds the availability table).
        storage
            .connection
            .execute_batch(
                "DROP TABLE disabled_models;
                 ALTER TABLE messages DROP COLUMN model_id;
                 ALTER TABLE messages DROP COLUMN duration_ms;
                 ALTER TABLE messages DROP COLUMN input_tokens;
                 ALTER TABLE messages DROP COLUMN output_tokens;
                 ALTER TABLE providers DROP COLUMN protocol;
                 ALTER TABLE providers DROP COLUMN base_url;
                 ALTER TABLE providers DROP COLUMN allow_insecure_http;
                 ALTER TABLE providers DROP COLUMN enabled;
                 ALTER TABLE providers DROP COLUMN plan_name;
                 ALTER TABLE models DROP COLUMN context_token_limit;
                 ALTER TABLE models DROP COLUMN context_token_limit_max;
                 ALTER TABLE models DROP COLUMN price_milli;
                 ALTER TABLE models DROP COLUMN max_output_tokens;
                 ALTER TABLE models DROP COLUMN reasoning_levels;
                 ALTER TABLE models DROP COLUMN input_price_micros;
                 ALTER TABLE models DROP COLUMN output_price_micros;
                 DROP TABLE cursor_blobs;
                 DROP TABLE cursor_checkpoints;
                 ALTER TABLE messages DROP COLUMN thinking;
                 ALTER TABLE messages DROP COLUMN thinking_duration_ms;
                 DROP TABLE usage_records;
                 PRAGMA user_version = 2;",
            )
            .unwrap();
        drop(storage);
        let mut storage = Storage::open(&dir, &[3u8; 32]).unwrap();
        assert_eq!(storage.schema_version().unwrap(), SCHEMA_VERSION);
        assert!(storage
            .list_models(&provider_id)
            .unwrap()
            .iter()
            .all(|model| model.enabled));
        assert_eq!(
            storage.get_default_model().unwrap(),
            Some((provider_id.clone(), "model-a".into()))
        );

        // A stale request must not partially disable models or clear selection.
        let stale = ["model-a".into(), "missing".into()];
        assert!(!storage
            .set_models_enabled(&provider_id, &stale, false)
            .unwrap());
        assert!(
            storage
                .find_model(&provider_id, "model-a")
                .unwrap()
                .unwrap()
                .enabled
        );
        assert!(storage.get_default_model().unwrap().is_some());

        assert!(storage
            .set_models_enabled(&provider_id, &ids, false)
            .unwrap());
        assert_eq!(storage.get_default_model().unwrap(), None);
        storage
            .replace_models(&provider_id, &catalog[2..], 4)
            .unwrap();
        storage.replace_models(&provider_id, &catalog, 5).unwrap();
        drop(storage);

        let mut storage = Storage::open(&dir, &[3u8; 32]).unwrap();
        let catalog = storage.list_models(&provider_id).unwrap();
        assert_eq!(
            catalog
                .iter()
                .map(|model| model.enabled)
                .collect::<Vec<_>>(),
            [false, false, true]
        );
        assert!(storage
            .set_models_enabled(&provider_id, &ids, true)
            .unwrap());
        assert!(storage
            .list_models(&provider_id)
            .unwrap()
            .iter()
            .all(|model| model.enabled));
        assert_eq!(storage.get_default_model().unwrap(), None);
        drop(storage);
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn default_model_and_conversation_history_round_trip() {
        let dir = temp_dir("chat");
        let mut storage = Storage::open(&dir, &[3u8; 32]).expect("open");
        assert_eq!(storage.get_default_model().unwrap(), None);
        storage
            .set_default_model("provider-1", "claude-4-sonnet", 5)
            .unwrap();
        assert_eq!(
            storage.get_default_model().unwrap(),
            Some(("provider-1".to_string(), "claude-4-sonnet".to_string()))
        );
        let conversation = storage
            .create_conversation("provider-1", "claude-4-sonnet", "Hello", 10)
            .unwrap();
        storage
            .append_message(&conversation.id, "user", "Hello", 11)
            .unwrap();
        storage
            .append_message(&conversation.id, "assistant", "Hi", 12)
            .unwrap();
        let messages = storage.list_messages(&conversation.id).unwrap();
        assert_eq!(messages.len(), 2);
        assert_eq!(messages[0].role, "user");
        assert_eq!(messages[1].content, "Hi");
        assert!(messages[1].model_id.is_none());
        assert_eq!(storage.list_conversations().unwrap().len(), 1);

        storage
            .append_message_with_meta(
                &conversation.id,
                "assistant",
                "Done",
                13,
                AssistantTurnMeta {
                    model_id: Some("claude-4-sonnet".into()),
                    duration_ms: Some(1500),
                    input_tokens: Some(12),
                    output_tokens: Some(34),
                    ..AssistantTurnMeta::default()
                },
            )
            .unwrap();
        let messages = storage.list_messages(&conversation.id).unwrap();
        assert_eq!(messages[2].model_id.as_deref(), Some("claude-4-sonnet"));
        assert_eq!(messages[2].duration_ms, Some(1500));
        assert_eq!(messages[2].input_tokens, Some(12));
        assert_eq!(messages[2].output_tokens, Some(34));
        storage
            .append_message_with_meta(
                &conversation.id,
                "assistant",
                "",
                14,
                AssistantTurnMeta {
                    thinking: Some("Plan the reply".into()),
                    thinking_duration_ms: Some(800),
                    ..AssistantTurnMeta::default()
                },
            )
            .unwrap();
        let messages = storage.list_messages(&conversation.id).unwrap();
        assert_eq!(messages[3].thinking.as_deref(), Some("Plan the reply"));
        assert_eq!(messages[3].thinking_duration_ms, Some(800));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn migrates_v9_database_to_thinking_columns() {
        let dir = temp_dir("migrate-v9");
        let storage = Storage::open(&dir, &[5u8; 32]).unwrap();
        storage
            .connection
            .execute_batch(
                "ALTER TABLE messages DROP COLUMN thinking;
                 ALTER TABLE messages DROP COLUMN thinking_duration_ms;
                 DROP TABLE usage_records;
                 PRAGMA user_version = 9;",
            )
            .unwrap();
        drop(storage);
        let storage = Storage::open(&dir, &[5u8; 32]).unwrap();
        assert_eq!(storage.schema_version().unwrap(), SCHEMA_VERSION);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn usage_records_round_trip_and_summarize() {
        let dir = temp_dir("usage");
        let mut storage = Storage::open(&dir, &[5u8; 32]).unwrap();
        storage
            .insert_usage_record(
                &NewUsageRecord {
                    conversation_id: "conv-1".into(),
                    provider_id: "provider-1".into(),
                    provider_name: "Cursor".into(),
                    account_id: Some("account-1".into()),
                    model_id: "model-a".into(),
                    duration_ms: Some(1200),
                    input_tokens: Some(10),
                    output_tokens: Some(20),
                    cache_read_tokens: Some(4),
                    cost_micros: Some(1500),
                    status: "ok".into(),
                    error_code: None,
                },
                100,
            )
            .unwrap();
        storage
            .insert_usage_record(
                &NewUsageRecord {
                    conversation_id: "conv-1".into(),
                    provider_id: "provider-1".into(),
                    provider_name: "Cursor".into(),
                    account_id: Some("account-1".into()),
                    model_id: "model-a".into(),
                    duration_ms: Some(400),
                    input_tokens: None,
                    output_tokens: None,
                    cache_read_tokens: None,
                    cost_micros: None,
                    status: "error".into(),
                    error_code: Some("provider.network_unreachable".into()),
                },
                200,
            )
            .unwrap();
        let summary = storage.usage_summary(0, 300).unwrap();
        assert_eq!(summary.request_count, 2);
        assert_eq!(summary.success_count, 1);
        assert_eq!(summary.input_tokens, Some(10));
        assert_eq!(summary.output_tokens, Some(20));
        assert_eq!(summary.cache_read_tokens, Some(4));
        assert_eq!(summary.cost_micros, Some(1500));
        assert_eq!(summary.unknown_cost_count, 1);
        let rows = storage.list_usage_records(0, 300, 10, 0).unwrap();
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].status, "error");
        assert_eq!(rows[1].cost_micros, Some(1500));
        assert_eq!(rows[1].cache_read_tokens, Some(4));
        let days = storage.usage_daily(0, 300, 0).unwrap();
        assert_eq!(days.len(), 1);
        assert_eq!(days[0].request_count, 2);
        assert_eq!(days[0].cache_read_tokens, Some(4));
        let providers = storage.usage_breakdown(0, 300, "provider").unwrap();
        assert_eq!(providers.len(), 1);
        assert_eq!(providers[0].label, "Cursor");
        let models = storage.usage_breakdown(0, 300, "model").unwrap();
        assert_eq!(models[0].key, "model-a");
        let accounts = storage.usage_breakdown(0, 300, "account").unwrap();
        assert_eq!(accounts[0].key, "account-1");
        let outside = storage.usage_summary(0, 50).unwrap();
        assert_eq!(outside.request_count, 0);
        assert_eq!(outside.input_tokens, None);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn migrates_v11_database_to_cache_reads() {
        let dir = temp_dir("migrate-v11");
        let storage = Storage::open(&dir, &[5u8; 32]).unwrap();
        storage
            .connection
            .execute_batch(
                "ALTER TABLE usage_records DROP COLUMN cache_read_tokens;
                 PRAGMA user_version = 11;",
            )
            .unwrap();
        drop(storage);
        let storage = Storage::open(&dir, &[5u8; 32]).unwrap();
        assert_eq!(storage.schema_version().unwrap(), SCHEMA_VERSION);
        let summary = storage.usage_summary(0, i64::MAX).unwrap();
        assert_eq!(summary.cache_read_tokens, None);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn migrates_v10_database_to_usage_records() {
        let dir = temp_dir("migrate-v10");
        let storage = Storage::open(&dir, &[5u8; 32]).unwrap();
        storage
            .connection
            .execute_batch(
                "DROP TABLE usage_records;
                 PRAGMA user_version = 10;",
            )
            .unwrap();
        drop(storage);
        let storage = Storage::open(&dir, &[5u8; 32]).unwrap();
        assert_eq!(storage.schema_version().unwrap(), SCHEMA_VERSION);
        let summary = storage.usage_summary(0, i64::MAX).unwrap();
        assert_eq!(summary.request_count, 0);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn custom_provider_keeps_protocol_and_manual_models() {
        let dir = temp_dir("custom");
        let mut storage = Storage::open(&dir, &[4u8; 32]).unwrap();
        let provider = storage
            .create_custom_provider(
                "Relay",
                "openai_chat",
                "https://relay.example.com/v1",
                false,
                10,
            )
            .unwrap();
        assert_eq!(provider.kind, "custom");
        assert_eq!(provider.protocol.as_deref(), Some("openai_chat"));
        assert_eq!(
            provider.base_url.as_deref(),
            Some("https://relay.example.com/v1")
        );
        let stored = storage.find_provider(&provider.id).unwrap().unwrap();
        assert_eq!(stored, provider);
        let manual = [ModelRecord {
            provider_id: provider.id.clone(),
            model_id: "gpt-local".into(),
            display_name: "gpt-local".into(),
            supports_thinking: false,
            supports_images: false,
            context_token_limit: None,
            context_token_limit_max: None,
            price_milli: None,
            max_output_tokens: None,
            reasoning_levels: None,
            input_price_micros: None,
            output_price_micros: None,
            updated_at_ms: 10,
            enabled: true,
        }];
        storage.insert_models(&provider.id, &manual, 10).unwrap();
        storage.insert_models(&provider.id, &manual, 11).unwrap();
        let models = storage.list_models(&provider.id).unwrap();
        assert_eq!(models.len(), 1);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn message_usage_columns_survive_v3_migration() {
        let dir = temp_dir("usage");
        let mut storage = Storage::open(&dir, &[9u8; 32]).unwrap();
        let conversation = storage
            .create_conversation("provider-1", "claude-4-sonnet", "Hello", 10)
            .unwrap();
        storage
            .connection
            .execute_batch(
                "ALTER TABLE messages DROP COLUMN model_id;
                 ALTER TABLE messages DROP COLUMN duration_ms;
                 ALTER TABLE messages DROP COLUMN input_tokens;
                 ALTER TABLE messages DROP COLUMN output_tokens;
                 ALTER TABLE providers DROP COLUMN protocol;
                 ALTER TABLE providers DROP COLUMN base_url;
                 ALTER TABLE providers DROP COLUMN allow_insecure_http;
                 ALTER TABLE providers DROP COLUMN enabled;
                 ALTER TABLE providers DROP COLUMN plan_name;
                 ALTER TABLE models DROP COLUMN context_token_limit;
                 ALTER TABLE models DROP COLUMN context_token_limit_max;
                 ALTER TABLE models DROP COLUMN price_milli;
                 ALTER TABLE models DROP COLUMN max_output_tokens;
                 ALTER TABLE models DROP COLUMN reasoning_levels;
                 ALTER TABLE models DROP COLUMN input_price_micros;
                 ALTER TABLE models DROP COLUMN output_price_micros;
                 DROP TABLE cursor_blobs;
                 DROP TABLE cursor_checkpoints;
                 ALTER TABLE messages DROP COLUMN thinking;
                 ALTER TABLE messages DROP COLUMN thinking_duration_ms;
                 DROP TABLE usage_records;
                 PRAGMA user_version = 3;",
            )
            .unwrap();
        drop(storage);
        let mut storage = Storage::open(&dir, &[9u8; 32]).unwrap();
        assert_eq!(storage.schema_version().unwrap(), SCHEMA_VERSION);
        storage
            .append_message(&conversation.id, "user", "Hello", 11)
            .unwrap();
        let messages = storage.list_messages(&conversation.id).unwrap();
        assert_eq!(messages.len(), 1);
        assert!(messages[0].duration_ms.is_none());
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn cursor_state_round_trips_and_cascades() {
        let dir = temp_dir("cursor-state");
        let mut storage = Storage::open(&dir, &[4u8; 32]).unwrap();
        let conversation = storage
            .create_conversation("provider-1", "gpt-5", "Hello", 10)
            .unwrap();
        storage
            .save_cursor_state(
                &conversation.id,
                b"checkpoint",
                &[(b"blob".to_vec(), b"state".to_vec())],
                11,
            )
            .unwrap();
        let (checkpoint, blobs) = storage.load_cursor_state(&conversation.id).unwrap();
        assert_eq!(checkpoint, b"checkpoint");
        assert_eq!(blobs, vec![(b"blob".to_vec(), b"state".to_vec())]);
        storage
            .connection
            .execute(
                "DELETE FROM conversations WHERE id = ?1",
                params![conversation.id],
            )
            .unwrap();
        let (checkpoint, blobs) = storage.load_cursor_state(&conversation.id).unwrap();
        assert!(checkpoint.is_empty());
        assert!(blobs.is_empty());
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn migrates_v8_database_to_cursor_state() {
        let dir = temp_dir("migrate-v8");
        let storage = Storage::open(&dir, &[5u8; 32]).unwrap();
        storage
            .connection
            .execute_batch(
                "DROP TABLE cursor_blobs;
                 DROP TABLE cursor_checkpoints;
                 ALTER TABLE messages DROP COLUMN thinking;
                 ALTER TABLE messages DROP COLUMN thinking_duration_ms;
                 DROP TABLE usage_records;
                 PRAGMA user_version = 8;",
            )
            .unwrap();
        drop(storage);
        let storage = Storage::open(&dir, &[5u8; 32]).unwrap();
        assert_eq!(storage.schema_version().unwrap(), SCHEMA_VERSION);
        let (checkpoint, blobs) = storage.load_cursor_state("missing").unwrap();
        assert!(checkpoint.is_empty());
        assert!(blobs.is_empty());
        let _ = std::fs::remove_dir_all(dir);
    }
}
