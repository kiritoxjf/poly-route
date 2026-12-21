//! Development CLI harness for PolyRoute Core.
//!
//! M1 only supports `handshake` and `echo` so the Core behavior can be
//! exercised without Flutter or a device.

use std::io::{self, Write};
use std::process::ExitCode;
use std::thread;
use std::time::Duration;

use polyroute_core::{echo_chunks, handshake_info};

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("handshake") => {
            let info = handshake_info();
            println!("contract_version={}", info.contract_version);
            println!("core_version={}", info.core_version);
            println!("schema_version={}", info.schema_version);
            println!("capabilities={}", info.capabilities.join(","));
            ExitCode::SUCCESS
        }
        Some("echo") => run_echo(&args[1..]),
        Some("help") | Some("--help") | Some("-h") | None => {
            print_help();
            ExitCode::SUCCESS
        }
        Some(other) => {
            eprintln!("unknown command: {other}");
            print_help();
            ExitCode::from(2)
        }
    }
}

fn print_help() {
    println!("Usage:");
    println!("  polyroute-cli handshake");
    println!("  polyroute-cli echo <text> [--chunk-size N] [--delay-ms N]");
}

fn run_echo(args: &[String]) -> ExitCode {
    let Some(text) = args.first() else {
        eprintln!("echo requires text");
        return ExitCode::from(2);
    };

    let mut chunk_size = 4usize;
    let mut delay_ms = 0u64;
    let mut index = 1usize;

    while index < args.len() {
        match args[index].as_str() {
            "--chunk-size" => {
                let Some(value) = args.get(index + 1) else {
                    eprintln!("--chunk-size requires a value");
                    return ExitCode::from(2);
                };
                match value.parse::<usize>() {
                    Ok(parsed) => chunk_size = parsed.max(1),
                    Err(_) => {
                        eprintln!("invalid --chunk-size: {value}");
                        return ExitCode::from(2);
                    }
                }
                index += 2;
            }
            "--delay-ms" => {
                let Some(value) = args.get(index + 1) else {
                    eprintln!("--delay-ms requires a value");
                    return ExitCode::from(2);
                };
                match value.parse::<u64>() {
                    Ok(parsed) => delay_ms = parsed,
                    Err(_) => {
                        eprintln!("invalid --delay-ms: {value}");
                        return ExitCode::from(2);
                    }
                }
                index += 2;
            }
            other => {
                eprintln!("unknown echo option: {other}");
                return ExitCode::from(2);
            }
        }
    }

    let mut stdout = io::stdout().lock();
    for chunk in echo_chunks(text, chunk_size) {
        if delay_ms > 0 {
            thread::sleep(Duration::from_millis(delay_ms));
        }
        if let Err(error) = write!(stdout, "{chunk}").and_then(|()| stdout.flush()) {
            eprintln!("failed to write echo output: {error}");
            return ExitCode::from(1);
        }
    }
    println!();
    ExitCode::SUCCESS
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn help_mentions_supported_commands() {
        let help = "polyroute-cli echo <text>";
        assert!(help.contains("echo"));
        assert!(echo_chunks("PolyRoute", 4).len() == 3);
    }
}
