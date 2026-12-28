use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};

use serde::Deserialize;

#[derive(Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Item {
    pub id: Option<String>,
    pub label: Option<String>,
    pub note: Option<String>,
    pub manifest: Option<String>,
    pub variable: Option<String>,
    pub value: Option<String>,
    #[serde(default)]
    pub pick: Pick,
    #[serde(default)]
    pub default: bool,
    pub from: Option<String>,
    pub upgrade: Option<Upgrade>,
    #[serde(default)]
    pub os: Vec<String>,
    #[serde(default)]
    pub values: Vec<String>,
    #[serde(default)]
    pub children: Vec<Item>,
}

#[derive(Debug, Default, Deserialize, Clone)]
#[serde(default, deny_unknown_fields)]
pub struct Upgrade {
    pub label: Option<String>,
    pub note: Option<String>,
    pub always: bool,
    pub os: Vec<String>,
}

#[derive(Debug, Default, Deserialize, Clone, Copy, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Pick {
    #[default]
    Many,
    One,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Kind {
    Manifest(String),
    Group,
    Value(String),
}

#[derive(Debug)]
pub struct Node {
    pub id: String,
    pub label: String,
    pub note: Option<String>,
    pub kind: Kind,
    pub variable: Option<String>,
    pub pick_one: bool,
    pub default: bool,
    pub from: Option<String>,
    pub depth: usize,
    pub parent: Option<usize>,
    pub children: Vec<usize>,
    pub depends: Vec<usize>,
    pub uninstall: Option<String>,
    pub upgrade: Option<Upgrade>,
}

#[derive(Debug)]
pub struct Tree {
    pub nodes: Vec<Node>,
    pub roots: Vec<usize>,
}

impl Tree {
    pub fn load(repo: &Path, systems: &[&str]) -> Result<Tree, String> {
        let path = repo.join("catalog.yaml");
        let text = fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()))?;
        let items: Vec<Item> =
            serde_norway::from_str(&text).map_err(|e| format!("{}: {e}", path.display()))?;
        let recipes = repo.join("recipes");
        let mut tree = Tree::build(items, systems, |manifest| {
            let file = manifest_file(&recipes, manifest)
                .ok_or_else(|| format!("no manifest {manifest} in {}", recipes.display()))?;
            let text = fs::read_to_string(&file).map_err(|e| format!("{}: {e}", file.display()))?;
            Ok(parse_depends(&text))
        })?;
        for node in &mut tree.nodes {
            if let Kind::Manifest(manifest) = &node.kind {
                let uninstall = format!("{manifest}.uninstall");
                if manifest_file(&recipes, &uninstall).is_some() {
                    node.uninstall = Some(uninstall);
                }
                let upgrade = manifest_file(&recipes, &format!("{manifest}.upgrade"));
                if upgrade.is_some() {
                    node.upgrade.get_or_insert_default();
                } else if node.upgrade.is_some() {
                    return Err(format!("catalog: {} has upgrade but no upgrade recipe", node.id));
                }
                node.upgrade.take_if(|u| !includes(&u.os, systems));
            }
        }
        Ok(tree)
    }

    pub fn build(
        items: Vec<Item>,
        systems: &[&str],
        depends_of: impl Fn(&str) -> Result<Vec<String>, String>,
    ) -> Result<Tree, String> {
        let mut tree = Tree {
            nodes: Vec::new(),
            roots: Vec::new(),
        };
        for item in items {
            if let Some(index) = tree.add(item, None, systems)? {
                tree.roots.push(index);
            }
        }

        let mut ids = HashSet::new();
        if let Some(node) = tree.nodes.iter().find(|n| !ids.insert(n.id.as_str())) {
            return Err(format!("catalog: id {} is used twice", node.id));
        }

        let by_manifest: HashMap<String, usize> = tree
            .nodes
            .iter()
            .enumerate()
            .filter_map(|(i, n)| match &n.kind {
                Kind::Manifest(m) => Some((m.clone(), i)),
                _ => None,
            })
            .collect();
        for node in &mut tree.nodes {
            if let Kind::Manifest(manifest) = &node.kind {
                node.depends = depends_of(manifest)?
                    .iter()
                    .filter_map(|d| by_manifest.get(d.trim_start_matches("./")).copied())
                    .collect();
            }
        }
        Ok(tree)
    }

    fn add(&mut self, item: Item, parent: Option<usize>, systems: &[&str]) -> Result<Option<usize>, String> {
        if !includes(&item.os, systems) {
            return Ok(None);
        }
        let kind = match (&item.manifest, &item.value) {
            (Some(manifest), None) => Kind::Manifest(manifest.clone()),
            (None, Some(value)) => Kind::Value(value.clone()),
            (None, None) => Kind::Group,
            (Some(_), Some(_)) => {
                return Err(format!("catalog: {:?} has both a manifest and a value", item.id));
            }
        };
        if item.from.is_some() && item.manifest.is_none() {
            return Err(format!("catalog: {:?} has from but no manifest", item.id));
        }
        let parent_node = parent.map(|p| &self.nodes[p]);
        let id = match (&item.id, &kind, parent_node) {
            (Some(id), _, _) => id.clone(),
            (None, Kind::Value(value), Some(p)) => format!("{}.{value}", p.id),
            _ => {
                return Err(format!(
                    "catalog: an item under {:?} needs an id",
                    parent_node.map(|p| &p.id)
                ));
            }
        };
        if matches!(kind, Kind::Value(_)) && parent_node.is_none_or(|p| p.variable.is_none()) {
            return Err(format!("catalog: value {id} needs a parent with a variable"));
        }
        let label = item
            .label
            .clone()
            .or_else(|| item.value.clone())
            .unwrap_or_else(|| id.clone());
        let depth = parent_node.map_or(0, |p| p.depth + 1);
        let index = self.nodes.len();
        self.nodes.push(Node {
            id,
            label,
            note: item.note,
            kind,
            variable: item.variable,
            pick_one: item.pick == Pick::One,
            default: item.default,
            from: item.from,
            depth,
            parent,
            children: Vec::new(),
            depends: Vec::new(),
            uninstall: None,
            upgrade: item.upgrade,
        });
        if let Some(p) = parent {
            self.nodes[p].children.push(index);
        }
        for child in item.children {
            self.add(child, Some(index), systems)?;
        }
        for value in item.values {
            self.add(
                Item {
                    value: Some(value),
                    ..Item::default()
                },
                Some(index),
                systems,
            )?;
        }
        Ok(Some(index))
    }

    pub fn is_choice(&self, index: usize) -> bool {
        self.nodes[index].parent.is_some_and(|p| self.nodes[p].pick_one)
    }

    pub fn is_selectable(&self, index: usize) -> bool {
        match self.nodes[index].kind {
            Kind::Manifest(_) => true,
            Kind::Value(_) => !self.is_choice(index),
            Kind::Group => false,
        }
    }

    pub fn ancestors(&self, index: usize) -> impl Iterator<Item = usize> + '_ {
        std::iter::successors(self.nodes[index].parent, |&p| self.nodes[p].parent)
    }

    pub fn subtree(&self, index: usize) -> Vec<usize> {
        let mut found = vec![index];
        let mut next = 0;
        while next < found.len() {
            found.extend(&self.nodes[found[next]].children);
            next += 1;
        }
        found
    }

    pub fn members(&self, index: usize) -> Vec<usize> {
        self.subtree(index)
            .into_iter()
            .filter(|&i| i != index && self.is_selectable(i))
            .collect()
    }
}

fn includes(os: &[String], systems: &[&str]) -> bool {
    os.is_empty() || os.iter().any(|o| systems.contains(&o.as_str()))
}

pub fn manifest_file(recipes: &Path, name: &str) -> Option<PathBuf> {
    let base = recipes.join(name.replace('.', "/"));
    ["yaml", "yml"]
        .iter()
        .flat_map(|ext| [base.with_extension(ext), base.join(format!("main.{ext}"))])
        .find(|path| path.is_file())
}

pub fn parse_depends(manifest: &str) -> Vec<String> {
    let clean = |s: &str| s.trim().trim_matches(['"', '\'']).to_string();
    let mut lines = manifest.lines();
    while let Some(line) = lines.next() {
        let Some(rest) = line.strip_prefix("depends:") else {
            continue;
        };
        if let Some(inline) = rest.trim().strip_prefix('[').and_then(|r| r.strip_suffix(']')) {
            return inline.split(',').map(clean).filter(|d| !d.is_empty()).collect();
        }
        return lines
            .by_ref()
            .map(str::trim)
            .take_while(|l| l.starts_with("- "))
            .map(|l| clean(&l[2..]))
            .collect();
    }
    Vec::new()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_block_and_inline_depends() {
        // Given
        let block = "version: 2\ndepends:\n  - git\n  - \"node\"\nactions: []\n";
        let inline = "depends: [mise, './sh']\nactions: []\n";

        // When
        let from_block = parse_depends(block);
        let from_inline = parse_depends(inline);

        // Then
        assert_eq!(from_block, ["git", "node"]);
        assert_eq!(from_inline, ["mise", "./sh"]);
    }

    #[test]
    fn hides_items_of_another_os_and_names_values_after_their_parent() {
        // Given
        let items: Vec<Item> = serde_norway::from_str(
            "- id: brew\n  manifest: brew\n  os: [macos]\n- id: tools\n  manifest: tools\n  variable: extra\n  values: [jq]\n",
        )
        .unwrap();

        // When
        let tree = Tree::build(items, &["linux"], |_| Ok(Vec::new())).unwrap();

        // Then
        let ids: Vec<&str> = tree.nodes.iter().map(|n| n.id.as_str()).collect();
        assert_eq!(ids, ["tools", "tools.jq"]);
    }

    #[test]
    fn loads_the_catalog_of_this_repository_on_each_system() {
        // Given
        let repo = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();

        // When
        let trees =
            [&["linux", "debian"][..], &["linux", "omarchy"], &["macos"]].map(|s| Tree::load(repo, s));

        // Then
        for tree in trees {
            assert!(tree.unwrap().nodes.iter().any(|n| n.id == "zsh"));
        }
    }

    #[test]
    fn leaves_to_omarchy_what_it_ships_and_upgrades() {
        // Given
        let repo = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();

        // When
        let [debian, omarchy] =
            ["debian", "omarchy"].map(|distribution| Tree::load(repo, &["linux", distribution]).unwrap());

        // Then
        let ids = |tree: &Tree| tree.nodes.iter().map(|n| n.id.clone()).collect::<HashSet<_>>();
        let mut hidden: Vec<String> = ids(&debian).difference(&ids(&omarchy)).cloned().collect();
        hidden.retain(|id| !id.starts_with("apt."));
        hidden.sort();
        assert_eq!(hidden, ["apt", "curl", "eza", "jq", "unzip"]);
        assert!(ids(&omarchy).is_subset(&ids(&debian)));
        let upgraded = |tree: &Tree| tree.nodes.iter().any(|n| n.id == "mise" && n.upgrade.is_some());
        assert!(upgraded(&debian));
        assert!(!upgraded(&omarchy));
    }
}
