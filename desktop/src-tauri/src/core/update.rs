//! Controllo di una versione nuova: solo quando lo chiede l'utente.

const LATEST: &str = "https://api.github.com/repos/julesna888/vaikian/releases/latest";

/// La versione del tag (`v1.3.0`) se è più alta di quella attuale.
fn newer(tag: &str, current: &str) -> Option<String> {
    let numbers = |v: &str| -> Option<Vec<u32>> { v.split('.').map(|x| x.parse().ok()).collect() };
    let version = tag.strip_prefix('v')?;
    (numbers(version)? > numbers(current)?).then(|| version.to_string())
}

/// `Ok(None)`: sei aggiornato. `Err`: il controllo non è riuscito.
pub fn check_update(current: &str) -> Result<Option<String>, ()> {
    let agent: ureq::Agent = ureq::Agent::config_builder().timeout_global(Some(std::time::Duration::from_secs(15))).build().into();
    let body = agent.get(LATEST).header("User-Agent", "VAIKIAN").call().map_err(drop)?.body_mut().read_to_string().map_err(drop)?;
    let json: serde_json::Value = serde_json::from_str(&body).map_err(drop)?;
    Ok(newer(json["tag_name"].as_str().ok_or(())?, current))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_higher_versions() {
        assert_eq!(newer("v1.10.0", "1.9.0").as_deref(), Some("1.10.0"));
        assert_eq!(newer("v1.3.0", "1.3.0"), None);
        assert_eq!(newer("v1.2.0", "1.3.0"), None);
        assert_eq!(newer("desktop-v9.0.0", "1.3.0"), None);
    }
}
