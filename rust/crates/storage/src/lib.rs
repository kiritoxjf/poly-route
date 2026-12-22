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
pub const SCHEMA_VERSION: u32 = 1;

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
    pub updated_at_ms: i64,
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
            created_at_ms: now_ms,
            updated_at_ms: now_ms,
        })
    }

    /// Lists providers ordered by creation time.
    pub fn list_providers(&self) -> Result<Vec<ProviderRecord>, StorageError> {
        let mut statement = self.connection.prepare(
            "SELECT id, kind, name, created_at_ms, updated_at_ms
             FROM providers ORDER BY created_at_ms ASC, id ASC",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(ProviderRecord {
                id: row.get(0)?,
                kind: row.get(1)?,
                name: row.get(2)?,
                created_at_ms: row.get(3)?,
                updated_at_ms: row.get(4)?,
            })
        })?;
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
                "SELECT id, kind, name, created_at_ms, updated_at_ms
                 FROM providers WHERE id = ?1",
                params![id],
                |row| {
                    Ok(ProviderRecord {
                        id: row.get(0)?,
                        kind: row.get(1)?,
                        name: row.get(2)?,
                        created_at_ms: row.get(3)?,
                        updated_at_ms: row.get(4)?,
                    })
                },
            )
            .optional()
            .map_err(Into::into)
    }

    fn find_provider_by_kind(&self, kind: &str) -> Result<Option<ProviderRecord>, StorageError> {
        self.connection
            .query_row(
                "SELECT id, kind, name, created_at_ms, updated_at_ms
                 FROM providers WHERE kind = ?1 LIMIT 1",
                params![kind],
                |row| {
                    Ok(ProviderRecord {
                        id: row.get(0)?,
                        kind: row.get(1)?,
                        name: row.get(2)?,
                        created_at_ms: row.get(3)?,
                        updated_at_ms: row.get(4)?,
                    })
                },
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

    /// Creates an account for a provider, moving an existing account to the
    /// new secret and deleting the old encrypted secret.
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
                "SELECT id FROM accounts WHERE provider_id = ?1 ORDER BY created_at_ms ASC LIMIT 1",
                params![provider_id],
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
                 supports_images, updated_at_ms) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    provider_id,
                    model.model_id,
                    model.display_name,
                    i64::from(model.supports_thinking),
                    i64::from(model.supports_images),
                    now_ms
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

    /// Lists cached models for a provider.
    pub fn list_models(&self, provider_id: &str) -> Result<Vec<ModelRecord>, StorageError> {
        let mut statement = self.connection.prepare(
            "SELECT provider_id, model_id, display_name, supports_thinking, supports_images,
             updated_at_ms FROM models WHERE provider_id = ?1 ORDER BY model_id ASC",
        )?;
        let rows = statement.query_map(params![provider_id], |row| {
            Ok(ModelRecord {
                provider_id: row.get(0)?,
                model_id: row.get(1)?,
                display_name: row.get(2)?,
                supports_thinking: row.get::<_, i64>(3)? != 0,
                supports_images: row.get::<_, i64>(4)? != 0,
                updated_at_ms: row.get(5)?,
            })
        })?;
        let mut models = Vec::new();
        for row in rows {
            models.push(row?);
        }
        Ok(models)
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
    Ok(())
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
    fn migration_opens_at_version_one_and_vault_round_trips() {
        let dir = temp_dir("vault");
        let mut storage = Storage::open(&dir, &[7u8; 32]).expect("open");
        assert_eq!(storage.schema_version().unwrap(), 1);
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
}
