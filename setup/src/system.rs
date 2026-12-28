use std::collections::BTreeMap;
use std::env;
use std::fs;
use std::os::unix::process::ExitStatusExt;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitStatus};

use serde::Serialize;

use crate::selection::Saved;

const HEADER: &str = "# Written by sh-setup, which replaces this file on each run.\n";

fn home() -> PathBuf {
    env::var_os("HOME").map_or_else(|| PathBuf::from("/"), PathBuf::from)
}

fn xdg(variable: &str, fallback: &str) -> PathBuf {
    env::var_os(variable)
        .filter(|v| !v.is_empty())
        .map_or_else(|| home().join(fallback), PathBuf::from)
}

pub fn default_repo() -> PathBuf {
    xdg("XDG_DATA_HOME", ".local/share").join("sh")
}

pub fn selection_file() -> PathBuf {
    xdg("XDG_CONFIG_HOME", ".config").join("sh/selection.yaml")
}

pub fn comtrya_config_file() -> PathBuf {
    if cfg!(target_os = "macos") {
        home().join("Library/Application Support/Comtrya.yaml")
    } else {
        xdg("XDG_CONFIG_HOME", ".config").join("Comtrya.yaml")
    }
}

pub fn load_selection(path: &Path) -> Result<Option<Saved>, String> {
    match fs::read_to_string(path) {
        Ok(text) => serde_norway::from_str(&text)
            .map(Some)
            .map_err(|e| format!("{}: {e}", path.display())),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(format!("{}: {e}", path.display())),
    }
}

pub fn save_selection(path: &Path, saved: &Saved) -> Result<(), String> {
    let text = serde_norway::to_string(saved).map_err(|e| e.to_string())?;
    write(path, &text)
}

#[derive(Serialize)]
struct ComtryaConfig<'a> {
    manifest_paths: Vec<String>,
    default_manifests: &'a [String],
    variables: BTreeMap<String, String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    package_provider: Option<&'static str>,
    disable_update_check: bool,
}

fn on_path(program: &str) -> bool {
    env::var_os("PATH").is_some_and(|paths| env::split_paths(&paths).any(|dir| dir.join(program).is_file()))
}

fn distribution() -> Option<&'static str> {
    if !cfg!(target_os = "linux") {
        None
    } else if on_path("apt-get") {
        Some("debian")
    } else if on_path("pacman") && Path::new("/usr/share/omarchy").is_dir() {
        Some("omarchy")
    } else {
        None
    }
}

pub fn systems() -> Vec<&'static str> {
    [env::consts::OS].into_iter().chain(distribution()).collect()
}

fn package_provider(distribution: &str) -> Option<&'static str> {
    match distribution {
        "debian" => Some("apt"),
        "omarchy" => Some("pacman"),
        _ => None,
    }
}

pub fn write_comtrya_config(
    path: &Path,
    recipes: &Path,
    manifests: &[String],
    variables: &BTreeMap<String, String>,
) -> Result<Option<PathBuf>, String> {
    let mut backup = None;
    if let Ok(current) = fs::read_to_string(path)
        && !current.starts_with(HEADER)
    {
        let moved = path.with_extension("yaml.bak");
        fs::rename(path, &moved).map_err(|e| format!("{}: {e}", path.display()))?;
        backup = Some(moved);
    }
    let distribution = distribution();
    let mut variables = variables.clone();
    variables.extend(distribution.map(|d| ("distribution".into(), d.into())));
    let config = ComtryaConfig {
        manifest_paths: vec![recipes.display().to_string()],
        default_manifests: manifests,
        variables,
        package_provider: distribution.and_then(package_provider),
        disable_update_check: true,
    };
    let text = serde_norway::to_string(&config).map_err(|e| e.to_string())?;
    write(path, &format!("{HEADER}{text}"))?;
    Ok(backup)
}

fn write(path: &Path, text: &str) -> Result<(), String> {
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    }
    fs::write(path, text).map_err(|e| format!("{}: {e}", path.display()))
}

fn find_comtrya() -> Option<PathBuf> {
    env::var_os("PATH")
        .map_or_default(|paths| env::split_paths(&paths).collect::<Vec<_>>())
        .into_iter()
        .chain([home().join(".local/bin")])
        .map(|dir| dir.join("comtrya"))
        .find(|path| path.is_file())
}

pub fn run_comtrya(config: &Path, only: Option<(&str, &str)>, dry_run: bool) -> Result<ExitStatus, String> {
    let comtrya = find_comtrya().ok_or("comtrya is not installed, run install.sh first")?;
    let mut command = Command::new(&comtrya);
    command.arg("-c").arg(config).arg("apply");
    if let Some((manifest, variable)) = only {
        command.args(["-m", manifest, "-D", variable]);
    }
    if dry_run {
        command.arg("--dry-run");
    }
    if cfg!(target_os = "macos") {
        let current = env::var_os("PATH").unwrap_or_default();
        let homebrew = ["/opt/homebrew/bin", "/usr/local/bin"].map(PathBuf::from);
        let paths = homebrew.into_iter().chain(env::split_paths(&current));
        command.env("PATH", env::join_paths(paths).map_err(|e| e.to_string())?);
    }
    let status = command
        .status()
        .map_err(|e| format!("{}: {e}", comtrya.display()))?;
    check_not_killed(status)
}

fn check_not_killed(status: ExitStatus) -> Result<ExitStatus, String> {
    if status.signal().is_some() {
        return Err(format!("comtrya was killed by {status}"));
    }
    Ok(status)
}

const UPDATE: &str = r#"set -eu
script=$(mktemp)
trap 'rm -f "$script"' EXIT
if command -v curl >/dev/null 2>&1; then
    curl -fsSL -o "$script" "$1"
elif command -v wget >/dev/null 2>&1; then
    wget -q -O "$script" "$1"
else
    echo "sh-setup: curl or wget is needed" >&2
    exit 1
fi
SH_INSTALL_ONLY=1 sh "$script""#;

pub fn update() -> Result<ExitStatus, String> {
    let branch = env::var("SH_BRANCH").unwrap_or_else(|_| "master".into());
    let url = format!("https://raw.githubusercontent.com/nyg/sh/{branch}/install.sh");
    Command::new("sh")
        .args(["-c", UPDATE, "sh", &url])
        .status()
        .map_err(|e| format!("sh: {e}"))
}

pub fn ask_for_sudo() {
    let root = output("id", &["-u"]).is_some_and(|id| id == "0");
    if !root {
        println!("Packages and the login shell need sudo, which asks for your password once.");
        let _ = Command::new("sudo").arg("-v").status();
    }
}

fn output(program: &str, args: &[&str]) -> Option<String> {
    let out = Command::new(program).args(args).output().ok()?;
    Some(String::from_utf8_lossy(&out.stdout).trim().to_string()).filter(|s| !s.is_empty())
}

pub fn machine() -> String {
    let host = output("uname", &["-n"]).unwrap_or_else(|| "this machine".into());
    let system = if cfg!(target_os = "macos") {
        output("sw_vers", &["-productVersion"]).map(|v| format!("macOS {v}"))
    } else {
        fs::read_to_string("/etc/os-release").ok().and_then(|text| {
            text.lines()
                .find_map(|l| l.strip_prefix("PRETTY_NAME="))
                .map(|v| v.trim_matches('"').to_string())
        })
    };
    let system = system.unwrap_or_else(|| env::consts::OS.into());
    format!("{host} · {system} · {}", env::consts::ARCH)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reports_the_signal_that_killed_comtrya() {
        // Given
        let killed = ExitStatus::from_raw(4);

        // When
        let error = check_not_killed(killed).unwrap_err();

        // Then
        assert!(error.starts_with("comtrya was killed by signal: 4"), "{error}");
    }

    #[test]
    fn leaves_an_exit_code_to_the_caller() {
        // Given
        let failed = ExitStatus::from_raw(1 << 8);

        // When
        let status = check_not_killed(failed).unwrap();

        // Then
        assert_eq!(status.code(), Some(1));
    }
}
