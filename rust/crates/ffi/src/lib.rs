//! Thin Flutter-Rust Bridge surface for PolyRoute Core.
//!
//! Business rules live in `polyroute-core`; this crate only maps DTOs and
//! adapts streaming/cancellation boundaries. The generated bridge module is
//! produced by `flutter_rust_bridge_codegen generate` and must not be edited
//! by hand.

// The generated FFI entrypoints are invoked by FRB's runtime, which upholds
// their raw-pointer safety contract; silence the macro's false positive.
#![allow(clippy::not_unsafe_ptr_arg_deref)]

pub mod api;
pub mod frb_generated;
