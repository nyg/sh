use std::collections::HashSet;
use std::io;

use ratatui::DefaultTerminal;
use ratatui::Frame;
use ratatui::crossterm::event::{self, Event, KeyCode, KeyEvent, KeyEventKind, KeyModifiers};
use ratatui::layout::{Constraint, Layout};
use ratatui::style::{Color, Modifier, Style, Stylize};
use ratatui::text::{Line, Span};
use ratatui::widgets::{Block, List, ListItem, ListState, Paragraph, Wrap};

use crate::catalog::{Kind, Tree};
use crate::selection::{Mark, Removal, Selection};
use crate::upgrade::Entry;

pub enum Outcome {
    Quit,
    Apply { dry_run: bool },
}

pub struct App<'a> {
    tree: &'a Tree,
    pub selection: Selection,
    applied: Vec<String>,
    machine: String,
    config: String,
    expanded: HashSet<usize>,
    list: ListState,
    reviewing: bool,
    message: Option<String>,
}

impl<'a> App<'a> {
    pub fn new(
        tree: &'a Tree,
        selection: Selection,
        applied: Vec<String>,
        machine: String,
        config: String,
    ) -> App<'a> {
        let expanded = (0..tree.nodes.len())
            .filter(|&i| {
                let node = &tree.nodes[i];
                !node.children.is_empty() && (node.variable.is_none() || node.pick_one)
            })
            .collect();
        App {
            tree,
            selection,
            applied,
            machine,
            config,
            expanded,
            list: ListState::default().with_selected(Some(0)),
            reviewing: false,
            message: None,
        }
    }

    pub fn back_to_list(&mut self) {
        self.reviewing = false;
    }

    pub fn run(&mut self, terminal: &mut DefaultTerminal) -> io::Result<Outcome> {
        loop {
            terminal.draw(|frame| self.draw(frame))?;
            if let Event::Key(key) = event::read()?
                && key.kind == KeyEventKind::Press
                && let Some(outcome) = self.on_key(key)
            {
                return Ok(outcome);
            }
        }
    }

    fn rows(&self) -> Vec<usize> {
        let mut rows = Vec::new();
        let mut stack: Vec<usize> = self.tree.roots.iter().rev().copied().collect();
        while let Some(i) = stack.pop() {
            rows.push(i);
            if self.expanded.contains(&i) {
                stack.extend(self.tree.nodes[i].children.iter().rev());
            }
        }
        rows
    }

    fn on_key(&mut self, key: KeyEvent) -> Option<Outcome> {
        self.message = None;
        if key.code == KeyCode::Char('c') && key.modifiers.contains(KeyModifiers::CONTROL) {
            return Some(Outcome::Quit);
        }
        if self.reviewing {
            match key.code {
                KeyCode::Enter => return Some(Outcome::Apply { dry_run: false }),
                KeyCode::Char('d') => return Some(Outcome::Apply { dry_run: true }),
                KeyCode::Esc | KeyCode::Backspace | KeyCode::Char('q') => self.reviewing = false,
                _ => {}
            }
            return None;
        }

        let rows = self.rows();
        let row = self.list.selected().unwrap_or(0).min(rows.len() - 1);
        let node = rows[row];
        let last = rows.len() - 1;
        match key.code {
            KeyCode::Char('q') | KeyCode::Esc => return Some(Outcome::Quit),
            KeyCode::Down | KeyCode::Char('j') => self.list.select(Some((row + 1).min(last))),
            KeyCode::Up | KeyCode::Char('k') => self.list.select(Some(row.saturating_sub(1))),
            KeyCode::PageDown => self.list.select(Some((row + 10).min(last))),
            KeyCode::PageUp => self.list.select(Some(row.saturating_sub(10))),
            KeyCode::Home | KeyCode::Char('g') => self.list.select(Some(0)),
            KeyCode::End | KeyCode::Char('G') => self.list.select(Some(last)),
            KeyCode::Char(' ') => self.message = self.selection.toggle(self.tree, node),
            KeyCode::Right | KeyCode::Char('l') => {
                if !self.tree.nodes[node].children.is_empty() {
                    self.expanded.insert(node);
                }
            }
            KeyCode::Left | KeyCode::Char('h') => {
                if self.expanded.contains(&node) {
                    self.expanded.remove(&node);
                } else if let Some(parent) = self.tree.nodes[node].parent {
                    self.list.select(rows.iter().position(|&r| r == parent));
                }
            }
            KeyCode::Enter => {
                if self.selection.manifests(self.tree).is_empty() {
                    self.message = Some("Nothing selected".into());
                } else {
                    self.reviewing = true;
                }
            }
            _ => {}
        }
        None
    }

    fn draw(&mut self, frame: &mut Frame) {
        let [header, body, message, help] = Layout::vertical([
            Constraint::Length(2),
            Constraint::Fill(1),
            Constraint::Length(1),
            Constraint::Length(1),
        ])
        .areas(frame.area());

        let count = self.selection.manifests(self.tree).len();
        frame.render_widget(
            Paragraph::new(Line::from(vec![
                " sh-setup ".bold().reversed(),
                format!("  {}", self.machine).into(),
                format!("  {count} recipes").dark_gray(),
            ])),
            header,
        );

        if self.reviewing {
            frame.render_widget(self.review(), body);
            frame.render_widget(
                Line::from(" enter apply   d dry run   esc back").dark_gray(),
                help,
            );
        } else {
            let marks = self.selection.marks(self.tree);
            let items: Vec<ListItem> = self
                .rows()
                .iter()
                .map(|&i| ListItem::new(self.row(i, &marks)))
                .collect();
            let list = List::new(items).highlight_style(Style::new().bg(Color::DarkGray));
            frame.render_stateful_widget(list, body, &mut self.list);
            frame.render_widget(
                Line::from(" ↑↓ move   space select   ←→ fold   enter review   q quit").dark_gray(),
                help,
            );
        }
        if let Some(text) = &self.message {
            frame.render_widget(Line::from(format!(" {text}")).yellow(), message);
        }
    }

    fn row(&self, i: usize, marks: &[Mark]) -> Line<'static> {
        let node = &self.tree.nodes[i];
        let fold = match (node.children.is_empty(), self.expanded.contains(&i)) {
            (true, _) => "  ",
            (false, true) => "▾ ",
            (false, false) => "▸ ",
        };
        let mut spans = vec![Span::raw(format!(" {}{fold}", "  ".repeat(node.depth)))];
        let mut reason = None;

        if let Some(parent) = node.parent.filter(|_| self.tree.is_choice(i)) {
            let chosen = self.selection.choice.get(&parent) == Some(&i);
            let style = if marks[parent].is_on() {
                Style::new().green()
            } else {
                Style::new().dark_gray()
            };
            spans.push(Span::styled(if chosen { "(•)" } else { "( )" }, style));
        } else if self.tree.is_selectable(i) {
            spans.push(match marks[i] {
                Mark::Explicit => Span::raw("[x]").green(),
                Mark::Needed(by) => {
                    reason = Some(format!("  needed by {}", self.tree.nodes[by].label));
                    Span::raw("[•]").yellow()
                }
                Mark::Off => {
                    if let Kind::Manifest(manifest) = &node.kind
                        && self.applied.contains(manifest)
                    {
                        reason = Some(if node.uninstall.is_some() {
                            "  will be removed".into()
                        } else {
                            "  stays installed, no uninstall recipe".into()
                        });
                    }
                    Span::raw("[ ]")
                }
            });
        } else {
            let members = self.tree.members(i);
            let on = members.iter().filter(|&&m| marks[m].is_on()).count();
            spans.push(match on {
                0 => Span::raw("[ ]"),
                n if n == members.len() => Span::raw("[x]").green(),
                _ => Span::raw("[-]").yellow(),
            });
            if node.variable.is_some() {
                reason = Some(format!("  {on}/{}", members.len()));
            }
        }

        let label = Span::raw(format!(" {}", node.label));
        spans.push(if marks[i].is_on() {
            label.add_modifier(Modifier::BOLD)
        } else {
            label
        });
        if let Some(note) = &node.note {
            spans.push(Span::raw(format!("  {note}")).dark_gray());
        }
        if let Some(reason) = reason {
            spans.push(Span::raw(reason).yellow().dim());
        }
        Line::from(spans)
    }

    fn review(&self) -> Paragraph<'static> {
        let manifests = self.selection.manifests(self.tree);
        let mut lines = vec![
            Line::from(""),
            Line::from(" Recipes to apply, with what they depend on:".bold()),
            Line::from(format!("   {}", manifests.join(", "))),
            Line::from(""),
        ];
        let removal = Removal::of(self.tree, &self.applied, &manifests);
        if !removal.uninstall.is_empty() {
            let names: Vec<&str> = removal
                .uninstall
                .iter()
                .map(|(recipe, _)| recipe.as_str())
                .collect();
            lines.push(Line::from(" Recipes to remove first:".bold()));
            lines.push(Line::from(format!("   {}", names.join(", "))).red());
            lines.push(Line::from(""));
        }
        if !removal.kept.is_empty() {
            lines.push(Line::from(
                " Unselected, but left installed as they have no uninstall recipe:".bold(),
            ));
            lines.push(Line::from(format!("   {}", removal.kept.join(", "))));
            lines.push(Line::from(""));
        }
        let variables: Vec<_> = self
            .selection
            .variables(self.tree)
            .into_iter()
            .filter(|(_, v)| !v.is_empty())
            .collect();
        if !variables.is_empty() {
            lines.push(Line::from(" Choices:".bold()));
            lines.extend(
                variables
                    .into_iter()
                    .map(|(k, v)| Line::from(format!("   {k} = {v}"))),
            );
            lines.push(Line::from(""));
        }
        lines.push(Line::from(" Selection saved to the comtrya config:".bold()));
        lines.push(Line::from(format!("   {}", self.config)));
        Paragraph::new(lines)
            .wrap(Wrap { trim: false })
            .block(Block::new())
    }
}

pub struct Picker {
    entries: Vec<(Entry, bool)>,
    machine: String,
    list: ListState,
    message: Option<&'static str>,
}

impl Picker {
    pub fn new(entries: Vec<Entry>, machine: String) -> Picker {
        Picker {
            entries: entries.into_iter().map(|e| (e, true)).collect(),
            machine,
            list: ListState::default().with_selected(Some(0)),
            message: None,
        }
    }

    pub fn run(mut self, terminal: &mut DefaultTerminal) -> io::Result<Vec<Entry>> {
        loop {
            terminal.draw(|frame| self.draw(frame))?;
            if let Event::Key(key) = event::read()?
                && key.kind == KeyEventKind::Press
                && let Some(picked) = self.on_key(key)
            {
                return Ok(picked);
            }
        }
    }

    fn picked(&self) -> Vec<Entry> {
        let on = self.entries.iter().filter(|(_, on)| *on);
        on.map(|(entry, _)| entry.clone()).collect()
    }

    fn on_key(&mut self, key: KeyEvent) -> Option<Vec<Entry>> {
        self.message = None;
        if key.code == KeyCode::Char('c') && key.modifiers.contains(KeyModifiers::CONTROL) {
            return Some(Vec::new());
        }
        let last = self.entries.len() - 1;
        let row = self.list.selected().unwrap_or(0).min(last);
        match key.code {
            KeyCode::Char('q') | KeyCode::Esc => return Some(Vec::new()),
            KeyCode::Down | KeyCode::Char('j') => self.list.select(Some((row + 1).min(last))),
            KeyCode::Up | KeyCode::Char('k') => self.list.select(Some(row.saturating_sub(1))),
            KeyCode::Char(' ') => self.entries[row].1 = !self.entries[row].1,
            KeyCode::Char('a') => {
                let on = !self.entries.iter().all(|(_, on)| *on);
                self.entries.iter_mut().for_each(|e| e.1 = on);
            }
            KeyCode::Enter => {
                let picked = self.picked();
                if !picked.is_empty() {
                    return Some(picked);
                }
                self.message = Some(" Nothing selected");
            }
            _ => {}
        }
        None
    }

    fn draw(&mut self, frame: &mut Frame) {
        let [header, body, message, help] = Layout::vertical([
            Constraint::Length(2),
            Constraint::Fill(1),
            Constraint::Length(1),
            Constraint::Length(1),
        ])
        .areas(frame.area());

        let title = Line::from(vec![
            " sh-setup upgrade ".bold().reversed(),
            format!("  {}", self.machine).into(),
            format!("  {}/{}", self.picked().len(), self.entries.len()).dark_gray(),
        ]);
        frame.render_widget(Paragraph::new(title), header);
        let items = self.entries.iter().map(|(entry, on)| {
            let mark = if *on { "[x]".green() } else { "[ ]".into() };
            let label = Span::raw(format!(" {}", entry.label));
            let note = entry.note.as_ref().map(|n| format!("  {n}").dark_gray());
            let label = if *on { label.bold() } else { label };
            ListItem::new(Line::from_iter([" ".into(), mark, label].into_iter().chain(note)))
        });
        let list = List::new(items).highlight_style(Style::new().bg(Color::DarkGray));
        frame.render_stateful_widget(list, body, &mut self.list);
        if let Some(text) = self.message {
            frame.render_widget(Line::from(text).yellow(), message);
        }
        frame.render_widget(
            Line::from(" ↑↓ move   space select   a all or none   enter upgrade   q quit").dark_gray(),
            help,
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn picker() -> Picker {
        let entry = |id: &str| Entry {
            id: id.into(),
            recipe: id.into(),
            manifest: format!("{id}.upgrade"),
            label: id.into(),
            note: None,
        };
        Picker::new(vec![entry("mise"), entry("node")], String::new())
    }

    fn press(picker: &mut Picker, code: KeyCode) -> Option<Vec<String>> {
        let chosen = picker.on_key(KeyEvent::from(code));
        chosen.map(|entries| entries.into_iter().map(|e| e.id).collect())
    }

    #[test]
    fn upgrades_everything_but_what_was_unticked() {
        // Given
        let mut picker = picker();

        // When
        press(&mut picker, KeyCode::Down);
        press(&mut picker, KeyCode::Char(' '));
        let chosen = press(&mut picker, KeyCode::Enter);

        // Then
        assert_eq!(chosen.unwrap(), ["mise"]);
    }

    #[test]
    fn stays_open_with_nothing_ticked() {
        // Given
        let mut picker = picker();
        press(&mut picker, KeyCode::Char('a'));

        // When
        let chosen = press(&mut picker, KeyCode::Enter);

        // Then
        assert_eq!(chosen, None);
        assert_eq!(picker.message, Some(" Nothing selected"));
    }

    #[test]
    fn quits_without_upgrading() {
        // Given
        let mut picker = picker();

        // When
        let chosen = press(&mut picker, KeyCode::Char('q'));

        // Then
        assert_eq!(chosen.unwrap(), Vec::<String>::new());
    }
}
