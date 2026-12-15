//! Lightweight diagnostics for developer TSF smoke testing.
//!
//! Off unless `KHMERIME_TSF_LOG=1`: log lines can hold what the user typed, so a normal
//! install must never write them.

use std::fs::OpenOptions;
use std::io::Write;
use std::path::Path;
use std::sync::OnceLock;

pub const LOG_PATH: &str = "C:\\Temp\\khmerime-tsf.log";
pub const LOG_ENV: &str = "KHMERIME_TSF_LOG";

/// The only way to write the log. The variable is read once per process, so a host app must
/// start after it is set.
pub fn log(message: impl AsRef<str>) {
    static SETTING: OnceLock<Option<String>> = OnceLock::new();
    let setting = SETTING.get_or_init(|| std::env::var(LOG_ENV).ok());
    log_to(Path::new(LOG_PATH), setting.as_deref(), message.as_ref());
}

fn log_to(path: &Path, setting: Option<&str>, message: &str) {
    if setting != Some("1") {
        return;
    }
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(path) {
        let _ = writeln!(file, "[{}] {}", timestamp_millis(), message.replace(['\r', '\n'], " "));
    }
}

fn timestamp_millis() -> u128 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|duration| duration.as_millis())
        .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    /// A log path in its own folder that does not exist yet.
    fn fresh_log(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("khmerime-tsf-log-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        dir.join("tsf.log")
    }

    #[test]
    fn writes_nothing_unless_the_variable_is_one() {
        for (name, setting) in [("unset", None), ("empty", Some("")), ("zero", Some("0"))] {
            let path = fresh_log(name);
            log_to(&path, setting, "[refine] ran raw=khnhom");
            let dir = path.parent().unwrap();
            let created = dir.exists();
            let _ = std::fs::remove_dir_all(dir);
            assert!(!created, "{LOG_ENV} {name} must not create a log file or folder");
        }
    }

    #[test]
    fn writes_one_line_per_message_when_the_variable_is_one() {
        let path = fresh_log("one");
        log_to(&path, Some("1"), "first\r\nline");
        log_to(&path, Some("1"), "second");
        let text = std::fs::read_to_string(&path).unwrap();
        let _ = std::fs::remove_dir_all(path.parent().unwrap());
        let lines: Vec<&str> = text.lines().collect();
        assert_eq!(lines.len(), 2);
        assert!(lines[0].ends_with("] first  line"));
        assert!(lines[1].ends_with("] second"));
    }
}
