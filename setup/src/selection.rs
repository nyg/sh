use std::collections::{BTreeMap, BTreeSet, HashMap, VecDeque};

use serde::{Deserialize, Serialize};

use crate::catalog::{Kind, Tree};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mark {
    Off,
    Explicit,
    Needed(usize),
}

impl Mark {
    pub fn is_on(self) -> bool {
        self != Mark::Off
    }
}

#[derive(Debug, Default, Serialize, Deserialize)]
pub struct Saved {
    #[serde(default)]
    pub selected: Vec<String>,
    #[serde(default)]
    pub choices: BTreeMap<String, String>,
    #[serde(default)]
    pub applied: Vec<String>,
    #[serde(default)]
    pub known: Vec<String>,
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct Removal {
    pub uninstall: Vec<(String, String)>,
    pub kept: Vec<String>,
}

impl Removal {
    pub fn of(tree: &Tree, applied: &[String], selected: &[String]) -> Removal {
        let mut removal = Removal::default();
        for node in tree.nodes.iter().rev() {
            let Kind::Manifest(manifest) = &node.kind else {
                continue;
            };
            if !applied.contains(manifest) || selected.contains(manifest) {
                continue;
            }
            match &node.uninstall {
                Some(uninstall) => removal.uninstall.push((manifest.clone(), uninstall.clone())),
                None => removal.kept.insert(0, node.label.clone()),
            }
        }
        removal
    }
}

#[derive(Debug, Clone)]
pub struct Selection {
    pub explicit: BTreeSet<usize>,
    pub choice: HashMap<usize, usize>,
}

impl Selection {
    pub fn defaults(tree: &Tree) -> Selection {
        let explicit = (0..tree.nodes.len())
            .filter(|&i| tree.nodes[i].default && tree.is_selectable(i))
            .collect();
        let choice = tree
            .nodes
            .iter()
            .enumerate()
            .filter(|(_, n)| n.pick_one && !n.children.is_empty())
            .map(|(i, n)| {
                let chosen = n.children.iter().copied().find(|&c| tree.nodes[c].default);
                (i, chosen.unwrap_or(n.children[0]))
            })
            .collect();
        Selection { explicit, choice }
    }

    pub fn from_saved(tree: &Tree, saved: &Saved) -> Selection {
        let mut selection = Selection::defaults(tree);
        let index_of = |id: &str| tree.nodes.iter().position(|n| n.id == id);
        selection.explicit = saved
            .selected
            .iter()
            .filter_map(|id| index_of(id))
            .filter(|&i| tree.is_selectable(i))
            .collect();
        selection
            .explicit
            .extend(tree.nodes.iter().enumerate().filter_map(|(i, n)| {
                let Kind::Manifest(manifest) = &n.kind else {
                    return None;
                };
                let from = n.from.as_ref()?;
                (saved.applied.contains(from) && !saved.known.contains(manifest)).then_some(i)
            }));
        for (parent_id, value) in &saved.choices {
            let Some(parent) = index_of(parent_id) else {
                continue;
            };
            let chosen = tree.nodes[parent]
                .children
                .iter()
                .copied()
                .find(|&c| tree.nodes[c].kind == Kind::Value(value.clone()));
            if let Some(child) = chosen {
                selection.choice.insert(parent, child);
            }
        }
        selection
    }

    pub fn to_saved(&self, tree: &Tree) -> Saved {
        Saved {
            selected: self.explicit.iter().map(|&i| tree.nodes[i].id.clone()).collect(),
            choices: self
                .choice
                .iter()
                .filter_map(|(&parent, &child)| match &tree.nodes[child].kind {
                    Kind::Value(value) => Some((tree.nodes[parent].id.clone(), value.clone())),
                    _ => None,
                })
                .collect(),
            applied: Vec::new(),
            known: tree
                .nodes
                .iter()
                .filter_map(|n| match &n.kind {
                    Kind::Manifest(m) => Some(m.clone()),
                    _ => None,
                })
                .collect(),
        }
    }

    pub fn marks(&self, tree: &Tree) -> Vec<Mark> {
        let mut marks = vec![Mark::Off; tree.nodes.len()];
        let mut queue: VecDeque<usize> = self.explicit.iter().copied().collect();
        for &i in &self.explicit {
            marks[i] = Mark::Explicit;
        }
        while let Some(i) = queue.pop_front() {
            let parents = tree
                .ancestors(i)
                .filter(|&a| matches!(tree.nodes[a].kind, Kind::Manifest(_)));
            for needed in parents.chain(tree.nodes[i].depends.iter().copied()) {
                if marks[needed] == Mark::Off {
                    marks[needed] = Mark::Needed(i);
                    queue.push_back(needed);
                }
            }
        }
        for (&parent, &child) in &self.choice {
            if marks[parent].is_on() {
                marks[child] = Mark::Needed(parent);
            }
        }
        marks
    }

    pub fn toggle(&mut self, tree: &Tree, index: usize) -> Option<String> {
        let node = &tree.nodes[index];
        if let Some(parent) = node.parent.filter(|_| tree.is_choice(index)) {
            self.choice.insert(parent, index);
            if !self.marks(tree)[parent].is_on() {
                self.explicit.insert(parent);
            }
            return None;
        }
        if tree.is_selectable(index) {
            if !self.explicit.contains(&index) {
                self.explicit.insert(index);
                return None;
            }
            for i in tree.subtree(index) {
                self.explicit.remove(&i);
            }
            return match self.marks(tree)[index] {
                Mark::Needed(by) => Some(format!("{} stays: {} needs it", node.label, tree.nodes[by].label)),
                _ => None,
            };
        }
        let members = tree.members(index);
        if members.iter().all(|m| self.explicit.contains(m)) {
            for m in members {
                self.explicit.remove(&m);
            }
        } else {
            self.explicit.extend(members);
        }
        None
    }

    pub fn manifests(&self, tree: &Tree) -> Vec<String> {
        let marks = self.marks(tree);
        tree.nodes
            .iter()
            .zip(marks)
            .filter_map(|(n, mark)| match &n.kind {
                Kind::Manifest(m) if mark.is_on() => Some(m.clone()),
                _ => None,
            })
            .collect()
    }

    pub fn variables(&self, tree: &Tree) -> BTreeMap<String, String> {
        let value_of = |i: usize| match &tree.nodes[i].kind {
            Kind::Value(value) => Some(value.as_str()),
            _ => None,
        };
        tree.nodes
            .iter()
            .enumerate()
            .filter_map(|(i, n)| {
                let variable = n.variable.clone()?;
                let value = if n.pick_one {
                    self.choice
                        .get(&i)
                        .and_then(|&c| value_of(c))
                        .unwrap_or_default()
                        .to_string()
                } else {
                    let chosen: Vec<&str> = n
                        .children
                        .iter()
                        .filter(|c| self.explicit.contains(c))
                        .filter_map(|&c| value_of(c))
                        .collect();
                    chosen.join(" ")
                };
                Some((variable, value))
            })
            .collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::Item;

    const CATALOG: &str = "
- id: git
  manifest: git
- id: brew
  manifest: brew
  children:
    - id: formulae
      variable: brew_formulae
      values: [jq, tree, wget]
- id: mise
  manifest: mise
  children:
    - id: node
      manifest: node
    - id: java
      manifest: java
      variable: java_version
      pick: one
      children:
        - value: temurin-21
        - value: temurin-25
          default: true
- id: gitdeck
  manifest: gitdeck
- id: sh
  manifest: sh
- id: bash
  manifest: bash
  from: sh
";

    fn tree() -> Tree {
        let items: Vec<Item> = serde_norway::from_str(CATALOG).unwrap();
        Tree::build(items, &["linux"], |m| {
            Ok(match m {
                "gitdeck" => vec!["git".into(), "node".into()],
                "node" | "java" => vec!["mise".into()],
                "bash" => vec!["sh".into()],
                _ => Vec::new(),
            })
        })
        .unwrap()
    }

    fn index(tree: &Tree, id: &str) -> usize {
        tree.nodes.iter().position(|n| n.id == id).unwrap()
    }

    fn empty() -> Selection {
        Selection {
            explicit: BTreeSet::new(),
            choice: Selection::defaults(&tree()).choice,
        }
    }

    #[test]
    fn selecting_a_recipe_marks_what_it_depends_on() {
        // Given
        let tree = tree();
        let mut selection = empty();

        // When
        selection.toggle(&tree, index(&tree, "gitdeck"));

        // Then
        let marks = selection.marks(&tree);
        assert_eq!(marks[index(&tree, "git")], Mark::Needed(index(&tree, "gitdeck")));
        assert_eq!(marks[index(&tree, "node")], Mark::Needed(index(&tree, "gitdeck")));
        assert_eq!(marks[index(&tree, "mise")], Mark::Needed(index(&tree, "node")));
        assert_eq!(selection.manifests(&tree), ["git", "mise", "node", "gitdeck"]);
    }

    #[test]
    fn unselecting_a_needed_recipe_keeps_it_and_says_why() {
        // Given
        let tree = tree();
        let mut selection = empty();
        selection.toggle(&tree, index(&tree, "gitdeck"));
        selection.toggle(&tree, index(&tree, "git"));

        // When
        let message = selection.toggle(&tree, index(&tree, "git"));

        // Then
        assert_eq!(message.as_deref(), Some("git stays: gitdeck needs it"));
        assert!(selection.marks(&tree)[index(&tree, "git")].is_on());
    }

    #[test]
    fn unselecting_a_parent_unselects_its_children() {
        // Given
        let tree = tree();
        let mut selection = empty();
        selection.toggle(&tree, index(&tree, "mise"));
        selection.toggle(&tree, index(&tree, "node"));

        // When
        selection.toggle(&tree, index(&tree, "mise"));

        // Then
        assert_eq!(selection.manifests(&tree), [] as [std::string::String; 0]);
    }

    #[test]
    fn choosing_a_version_selects_its_recipe() {
        // Given
        let tree = tree();
        let mut selection = empty();

        // When
        selection.toggle(&tree, index(&tree, "java.temurin-21"));

        // Then
        assert_eq!(selection.manifests(&tree), ["mise", "java"]);
        assert_eq!(selection.variables(&tree)["java_version"], "temurin-21");
    }

    #[test]
    fn a_group_selects_all_its_values_then_none() {
        // Given
        let tree = tree();
        let mut selection = empty();
        selection.toggle(&tree, index(&tree, "formulae.tree"));

        // When
        selection.toggle(&tree, index(&tree, "formulae"));
        let all = selection.variables(&tree)["brew_formulae"].clone();
        selection.toggle(&tree, index(&tree, "formulae"));
        let none = selection.variables(&tree)["brew_formulae"].clone();

        // Then
        assert_eq!(all, "jq tree wget");
        assert_eq!(none, "");
        assert_eq!(selection.manifests(&tree), Vec::<String>::new());
    }

    #[test]
    fn unselected_recipes_are_uninstalled_dependents_first_or_kept_without_an_uninstall_recipe() {
        // Given
        let mut tree = tree();
        for id in ["mise", "node"] {
            let i = index(&tree, id);
            tree.nodes[i].uninstall = Some(format!("{id}.uninstall"));
        }
        let applied: Vec<String> = ["git", "mise", "node", "gitdeck"].map(String::from).to_vec();

        // When
        let removal = Removal::of(&tree, &applied, &["git".to_string()]);

        // Then
        assert_eq!(
            removal.uninstall,
            [
                ("node".into(), "node.uninstall".into()),
                ("mise".into(), "mise.uninstall".into())
            ]
        );
        assert_eq!(removal.kept, ["gitdeck"]);
    }

    #[test]
    fn a_saved_selection_comes_back_the_same() {
        // Given
        let tree = tree();
        let mut selection = empty();
        selection.toggle(&tree, index(&tree, "formulae.jq"));
        selection.toggle(&tree, index(&tree, "java.temurin-21"));

        // When
        let saved = serde_norway::to_string(&selection.to_saved(&tree)).unwrap();
        let restored = Selection::from_saved(&tree, &serde_norway::from_str(&saved).unwrap());

        // Then
        assert_eq!(restored.manifests(&tree), selection.manifests(&tree));
        assert_eq!(restored.variables(&tree), selection.variables(&tree));
    }

    fn older_selection(applied: &[&str]) -> Saved {
        Saved {
            selected: vec!["git".into()],
            applied: applied.iter().map(ToString::to_string).collect(),
            ..Saved::default()
        }
    }

    #[test]
    fn a_recipe_split_from_an_applied_one_comes_on_in_an_older_selection() {
        // Given
        let tree = tree();
        let older = older_selection(&["git", "sh"]);

        // When
        let selection = Selection::from_saved(&tree, &older);

        // Then
        assert_eq!(selection.manifests(&tree), ["git", "sh", "bash"]);
    }

    #[test]
    fn a_split_recipe_unselected_once_stays_off() {
        // Given
        let tree = tree();
        let older = older_selection(&["git", "sh"]);
        let mut selection = Selection::from_saved(&tree, &older);
        selection.toggle(&tree, index(&tree, "bash"));

        // When
        let saved = Saved {
            applied: older.applied.clone(),
            ..selection.to_saved(&tree)
        };
        let restored = Selection::from_saved(&tree, &saved);

        // Then
        assert_eq!(restored.manifests(&tree), ["git"]);
    }

    #[test]
    fn a_recipe_split_from_one_never_applied_stays_off() {
        // Given
        let tree = tree();
        let older = older_selection(&["git"]);

        // When
        let selection = Selection::from_saved(&tree, &older);

        // Then
        assert_eq!(selection.manifests(&tree), ["git"]);
    }
}
