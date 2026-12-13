mod catalog;
mod selection;
mod system;
mod ui;

use std::env;
use std::fs;
use std::io;
use std::path::PathBuf;
use std::process::ExitCode;

use catalog::Tree;
use selection::{Removal, Saved, Selection};
use ui::{App, Outcome};

const USAGE: &str = "\
Usage: sh-setup [--repo DIR] [--apply] [--dry-run]

Shows the recipes of the sh repository, applies the selected ones with comtrya.

  --repo DIR   checkout of the sh repository (default: ~/.local/share/sh)
  --apply      apply the saved selection without showing the list
  --dry-run    with --apply, show what would change without changing it";

struct Args {
    repo: PathBuf,
    apply: bool,
    dry_run: bool,
}

fn parse_args() -> Result<Args, String> {
    let mut args = Args {
        repo: system::default_repo(),
        apply: false,
        dry_run: false,
    };
    let mut given = env::args().skip(1);
    while let Some(arg) = given.next() {
        match arg.as_str() {
            "--repo" => args.repo = given.next().ok_or("--repo needs a directory")?.into(),
            "--apply" => args.apply = true,
            "--dry-run" => args.dry_run = true,
            "-h" | "--help" => {
                println!("{USAGE}");
                std::process::exit(0);
            }
            other => return Err(format!("unknown argument {other}, see --help")),
        }
    }
    args.repo = fs::canonicalize(&args.repo).map_err(|e| format!("{}: {e}", args.repo.display()))?;
    Ok(args)
}

fn apply(
    args: &Args,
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
    let config = system::comtrya_config_file();
    let backup = system::write_comtrya_config(
        &config,
        &args.repo.join("recipes"),
        &manifests,
        &selection.variables(tree),
    )?;
    if let Some(backup) = backup {
        println!("Moved the previous {} to {}", config.display(), backup.display());
    }
    let dry = if dry_run { " (dry run)" } else { "" };
    if !dry_run {
        system::ask_for_sudo();
    }

    for (recipe, uninstall) in &removal.uninstall {
        println!("Removing {recipe}{dry}\n");
        if !system::run_comtrya(&config, Some((recipe, uninstall)), dry_run)?.success() {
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
    if !system::run_comtrya(&config, None, dry_run)?.success() {
        return Ok(ExitCode::FAILURE);
    }
    if !dry_run {
        *applied = manifests;
        save(applied)?;
    }
    Ok(ExitCode::SUCCESS)
}

fn run() -> Result<ExitCode, String> {
    let args = parse_args()?;
    let tree = Tree::load(&args.repo, env::consts::OS)?;
    let saved = system::load_selection(&system::selection_file())?;
    let selection = match &saved {
        Some(saved) => Selection::from_saved(&tree, saved),
        None => Selection::defaults(&tree),
    };
    let mut applied = saved.map_or_default(|s| s.applied);
    if args.apply {
        return apply(&args, &tree, &selection, &mut applied, args.dry_run);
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
                return apply(&args, &tree, &app.selection, &mut applied, false);
            }
            Outcome::Apply { dry_run: true } => {
                let _ = apply(&args, &tree, &app.selection, &mut applied, true)?;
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
