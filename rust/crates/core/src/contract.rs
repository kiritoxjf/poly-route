//! Contract version compatibility rules shared by Core and the FFI layer.

/// FFI contract version implemented by this Core build.
pub const CONTRACT_VERSION: &str = "1.16.0";

/// Parsed `major.minor.patch` contract version.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ContractVersion {
    pub major: u64,
    pub minor: u64,
    pub patch: u64,
}

impl ContractVersion {
    /// Parses a strict numeric `major.minor.patch` version.
    pub fn parse(raw: &str) -> Option<Self> {
        let mut parts = raw.split('.');
        let major = parts.next()?.parse().ok()?;
        let minor = parts.next()?.parse().ok()?;
        let patch = parts.next()?.parse().ok()?;
        if parts.next().is_some() {
            return None;
        }
        Some(Self {
            major,
            minor,
            patch,
        })
    }
}

/// A client is compatible when majors match and the client minor is not newer
/// than the Core minor (ffi-contract.md §3.2).
pub fn is_client_contract_compatible(client: &str, core: &str) -> bool {
    let (Some(client), Some(core)) = (ContractVersion::parse(client), ContractVersion::parse(core))
    else {
        return false;
    };
    client.major == core.major && client.minor <= core.minor
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_strict_semver() {
        assert_eq!(
            ContractVersion::parse("1.2.3"),
            Some(ContractVersion {
                major: 1,
                minor: 2,
                patch: 3
            })
        );
        assert!(ContractVersion::parse("1.2").is_none());
        assert!(ContractVersion::parse("1.2.3.4").is_none());
        assert!(ContractVersion::parse("1.x.0").is_none());
    }

    #[test]
    fn compatibility_matrix_matches_contract() {
        assert!(is_client_contract_compatible("1.0.0", "1.0.0"));
        assert!(is_client_contract_compatible("1.0.0", "1.2.0"));
        assert!(is_client_contract_compatible("1.2.0", "1.2.0"));
        assert!(!is_client_contract_compatible("1.3.0", "1.2.0"));
        assert!(!is_client_contract_compatible("2.0.0", "1.0.0"));
        assert!(!is_client_contract_compatible("0.9.0", "1.0.0"));
        assert!(!is_client_contract_compatible("invalid", "1.0.0"));
        assert!(!is_client_contract_compatible("1.0.0", "1.0"));
    }
}
