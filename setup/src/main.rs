mod catalog;
mod selection;
mod system;
mod ui;
mod upgrade;

use std::env;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use catalog::Tree;
use selection::{Removal, Saved, Selection};
use ui::{App, Outcome, Picker};
use upgrade::Entry;

const USAGE: &str = "\
Usage: sh-setup [update | apply [--dry-run] | upgrade [--dry-run] [RECIPE...]] [--repo DIR]

Shows the recipes of the sh repository, applies the selected ones with comtrya.

  update       download the latest recipes to ~/.local/share/sh, and comtrya and sh-setup
  apply        apply the saved selection without showing the list
  upgrade      upgrade installed software: the given recipes, or those picked from a list
  --dry-run    with apply or upgrade, show what would change without changing it
  --repo DIR   checkout of the sh repository (default: ~/.local/share/sh)";

#[derive(PartialEq)]
enum Command {
    List,
    Apply,
    Update,
    Upgrade,
}

struct Args {
    command: Command,
    recipes: Vec<String>,
    repo: Option<PathBuf>,
    dry_run: bool,
}

fn parse_args(given: impl IntoIterator<Item = String>) -> Result<Args, String> {
    let mut args = Args {
        command: Command::List,
        recipes: Vec::new(),
        repo: None,
        dry_run: false,
    };
    let mut given = given.into_iter();
    while let Some(arg) = given.next() {
        let command = match arg.as_str() {
            "update" => Command::Update,
            "apply" | "--apply" => Command::Apply,
            "upgrade" => Command::Upgrade,
            "--repo" => {
                args.repo = Some(given.next().ok_or("--repo needs a directory")?.into());
                continue;
            }
            "--dry-run" => {
                args.dry_run = true;
                continue;
            }
            "-h" | "--help" => {
                println!("{USAGE}");
                std::process::exit(0);
            }
            recipe if args.command == Command::Upgrade && !recipe.starts_with('-') => {
                args.recipes.push(arg);
                continue;
            }
            other => return Err(format!("unknown argument {other}, see --help")),
        };
        if args.command != Command::List {
            return Err("give one command: update, apply or upgrade".into());
        }
        args.command = command;
    }
    if args.dry_run && !matches!(args.command, Command::Apply | Command::Upgrade) {
        return Err("--dry-run goes with apply or upgrade".into());
    }
    if args.repo.is_some() && args.command == Command::Update {
        return Err("update always downloads to ~/.local/share/sh, without --repo".into());
    }
    Ok(args)
}

fn write_config(repo: &Path, tree: &Tree, selection: &Selection) -> Result<PathBuf, String> {
    let config = system::comtrya_config_file();
    let backup = system::write_comtrya_config(
        &config,
        &repo.join("recipes"),
        &selection.manifests(tree),
        &selection.variables(tree),
    )?;
    if let Some(backup) = backup {
        println!("Moved the previous {} to {}", config.display(), backup.display());
    }
    Ok(config)
}

fn apply(
    repo: &Path,
    tree: &Tree,
    selection: &Selection,
    applied: &mut Vec<String>,
    dry_run: bool,
) -> Result<ExitCode, String> {
    let manifests = selection.manifests(tree);
    if manifests.is_empty() {
        return Err("nothing selected".into());
    }
    let removal = Removal::of(tree, applied, &manifests);
    let save = |applied: &[String]| {
        let saved = Saved {
            applied: applied.to_vec(),
            ..selection.to_saved(tree)
        };
        system::save_selection(&system::selection_file(), &saved)
    };
    save(applied)?;
    let config = write_config(repo, tree, selection)?;
    let dry = if dry_run { " (dry run)" } else { "" };
    if !dry_run {
        system::ask_for_sudo();
    }

    for (recipe, uninstall) in &removal.uninstall {
        println!("Removing {recipe}{dry}\n");
        let variable = format!("remove={recipe}");
        if !system::run_comtrya(&config, Some((uninstall, &variable)), dry_run)?.success() {
            return Ok(ExitCode::FAILURE);
        }
        if !dry_run {
            applied.retain(|a| a != recipe);
            save(applied)?;
        }
    }
    if !removal.kept.is_empty() {
        println!(
            "Left installed, as they have no uninstall recipe: {}",
            removal.kept.join(", ")
        );
    }

    println!("Applying {}{dry}\n", manifests.join(", "));
    if !dry_run {
        let new = manifests.iter().filter(|m| !applied.contains(m)).cloned();
        *applied = applied.iter().cloned().chain(new).collect();
        save(applied)?;
    }
    if !system::run_comtrya(&config, None, dry_run)?.success() {
        return Ok(ExitCode::FAILURE);
    }
    if !dry_run {
        *applied = manifests;
        save(applied)?;
    }
    Ok(ExitCode::SUCCESS)
}

fn upgrade(config: &Path, entries: &[Entry], dry_run: bool) -> ExitCode {
    let dry = if dry_run { " (dry run)" } else { "" };
    if !dry_run {
        system::ask_for_sudo();
    }
    let mut failed = Vec::new();
    for entry in entries {
        println!("Upgrading {}{dry}\n", entry.label);
        let variable = format!("upgrade={}", entry.recipe);
        match system::run_comtrya(config, Some((&entry.manifest, &variable)), dry_run) {
            Ok(status) if status.success() => {}
            Ok(_) => failed.push(entry.label.as_str()),
            Err(error) => {
                eprintln!("sh-setup: {error}");
                failed.push(entry.label.as_str());
            }
        }
        println!();
    }
    if failed.is_empty() {
        return ExitCode::SUCCESS;
    }
    eprintln!("Not upgraded, see the errors above: {}", failed.join(", "));
    ExitCode::FAILURE
}

fn run() -> Result<ExitCode, String> {
    let args = parse_args(env::args().skip(1))?;
    if args.command == Command::Update {
        if !system::update()?.success() {
            return Ok(ExitCode::FAILURE);
        }
        println!(
            "\nRun sh-setup apply to apply the saved selection, sh-setup to change it, or sh-setup upgrade to upgrade installed software."
        );
        return Ok(ExitCode::SUCCESS);
    }
    let repo = args.repo.unwrap_or_else(system::default_repo);
    let repo = fs::canonicalize(&repo).map_err(|e| format!("{}: {e}", repo.display()))?;
    let tree = Tree::load(&repo, &system::systems())?;
    let saved = system::load_selection(&system::selection_file())?;
    let selection = match &saved {
        Some(saved) => Selection::from_saved(&tree, saved),
        None => Selection::defaults(&tree),
    };
    let mut applied = saved.map_or_default(|s| s.applied);
    if args.command == Command::Apply {
        return apply(&repo, &tree, &selection, &mut applied, args.dry_run);
    }
    if args.command == Command::Upgrade {
        let offered = upgrade::entries(&tree, &applied);
        if offered.is_empty() {
            println!("No applied recipe has something to upgrade.");
            return Ok(ExitCode::SUCCESS);
        }
        let entries = if args.recipes.is_empty() {
            let mut terminal = ratatui::try_init()
                .map_err(|e| format!("cannot use the terminal, name the recipes to upgrade: {e}"))?;
            let picked = Picker::new(offered, system::machine()).run(&mut terminal);
            ratatui::restore();
            picked.map_err(|e| e.to_string())?
        } else {
            upgrade::named(offered, &args.recipes)?
        };
        if entries.is_empty() {
            return Ok(ExitCode::SUCCESS);
        }
        let config = write_config(&repo, &tree, &selection)?;
        return Ok(upgrade(&config, &entries, args.dry_run));
    }

    let config = system::comtrya_config_file().display().to_string();
    let mut app = App::new(&tree, selection, applied.clone(), system::machine(), config);
    loop {
        let mut terminal = ratatui::try_init().map_err(|e| format!("cannot use the terminal: {e}"))?;
        let outcome = app.run(&mut terminal);
        ratatui::restore();
        match outcome.map_err(|e| e.to_string())? {
            Outcome::Quit => return Ok(ExitCode::SUCCESS),
            Outcome::Apply { dry_run: false } => {
                return apply(&repo, &tree, &app.selection, &mut applied, false);
            }
            Outcome::Apply { dry_run: true } => {
                let _ = apply(&repo, &tree, &app.selection, &mut applied, true)?;
                println!("\nPress enter to go back to the list, or q and enter to quit.");
                let mut answer = String::new();
                io::stdin().read_line(&mut answer).map_err(|e| e.to_string())?;
                if answer.trim() == "q" {
                    return Ok(ExitCode::SUCCESS);
                }
                app.back_to_list();
            }
        }
    }
}

fn main() -> ExitCode {
    run().unwrap_or_else(|e| {
        eprintln!("sh-setup: {e}");
        ExitCode::FAILURE
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(args: &[&str]) -> Result<Args, String> {
        parse_args(args.iter().map(ToString::to_string))
    }

    #[test]
    fn reads_commands_and_options() {
        // Given
        let cases = [
            (vec![], Command::List, false),
            (vec!["update"], Command::Update, false),
            (vec!["apply"], Command::Apply, false),
            (vec!["--apply"], Command::Apply, false),
            (vec!["apply", "--dry-run"], Command::Apply, true),
            (vec!["--dry-run", "apply", "--repo", "/tmp"], Command::Apply, true),
            (vec!["upgrade"], Command::Upgrade, false),
            (vec!["upgrade", "--dry-run"], Command::Upgrade, true),
        ];

        for (given, command, dry_run) in cases {
            // When
            let args = parse(&given).unwrap();

            // Then
            assert!(args.command == command, "{given:?}");
            assert_eq!(args.dry_run, dry_run, "{given:?}");
        }
    }

    #[test]
    fn reads_the_recipes_to_upgrade() {
        // When
        let args = parse(&["upgrade", "gitdeck", "--repo", "/tmp", "eza"]).unwrap();

        // Then
        assert_eq!(args.recipes, ["gitdeck", "eza"]);
    }

    #[test]
    fn rejects_options_that_do_not_fit_the_command() {
        // Given
        let cases = [
            vec!["update", "apply"],
            vec!["--dry-run"],
            vec!["update", "--dry-run"],
            vec!["update", "--repo", "/tmp"],
            vec!["install"],
            vec!["apply", "gitdeck"],
            vec!["upgrade", "--all"],
        ];

        for given in cases {
            // When
            let args = parse(&given);

            // Then
            assert!(args.is_err(), "{given:?}");
        }
    }
}
