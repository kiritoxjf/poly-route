//! M1 FFI API surface.
//!
//! The M1 skeleton exposes a handshake and a development echo stream so the
//! Flutter shell can verify the full Rust -> FRB -> Dart streaming path. The
//! full M0 contract in `docs/spec/ffi-contract.md` replaces these development
//! endpoints milestone by milestone.

use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::frb_generated::StreamSink;
use flutter_rust_bridge::frb;
use polyroute_core::{echo_chunks, handshake_info};

/// Handshake payload matching the M0 contract subset available in M1.
#[derive(Debug, Clone)]
pub struct HandshakeDto {
    pub contract_version: String,
    pub core_version: String,
    pub schema_version: u32,
    pub capabilities: Vec<String>,
    pub initialized_at_ms: i64,
}

/// Request for the M1 development echo stream.
#[derive(Debug, Clone)]
pub struct EchoRequestDto {
    pub text: String,
    pub chunk_size: u32,
    pub delay_ms: u32,
}

/// One event from the development echo stream.
#[derive(Debug, Clone)]
pub struct EchoEventDto {
    pub seq: u32,
    pub delta: String,
    pub done: bool,
}

/// Returns Core versions and capabilities without touching persistent storage.
#[frb(sync)]
pub fn core_handshake() -> HandshakeDto {
    let info = handshake_info();
    let initialized_at_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| i64::try_from(duration.as_millis()).unwrap_or(i64::MAX))
        .unwrap_or(0);

    HandshakeDto {
        contract_version: info.contract_version,
        core_version: info.core_version,
        schema_version: info.schema_version,
        capabilities: info.capabilities,
        initialized_at_ms,
    }
}

/// Streams `request.text` back in UTF-8 safe chunks, followed by a final
/// `done = true` event with an empty delta.
///
/// This is a development harness for M1 only; it performs no network or
/// storage access and is replaced by the real run stream in M2/M3.
pub fn echo_stream(request: EchoRequestDto, sink: StreamSink<EchoEventDto>) {
    let chunks = echo_chunks(&request.text, request.chunk_size as usize);
    let delay = Duration::from_millis(u64::from(request.delay_ms));

    thread::spawn(move || {
        let mut seq = 1u32;

        for chunk in chunks {
            if !delay.is_zero() {
                thread::sleep(delay);
            }
            let _ = sink.add(EchoEventDto {
                seq,
                delta: chunk,
                done: false,
            });
            seq = seq.saturating_add(1);
        }

        let _ = sink.add(EchoEventDto {
            seq,
            delta: String::new(),
            done: true,
        });
    });
}
