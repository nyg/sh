use crate::catalog::{Kind, Tree};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Entry {
    pub id: String,
    pub recipe: String,
    pub manifest: String,
    pub label: String,
    pub note: Option<String>,
}

pub fn entries(tree: &Tree, applied: &[String]) -> Vec<Entry> {
    let always = |i: &usize| tree.nodes[*i].upgrade.as_ref().is_some_and(|u| u.always);
    let (first, rest): (Vec<usize>, Vec<usize>) = (0..tree.nodes.len()).partition(always);
    let mut order = Vec::new();
    for index in first.into_iter().chain(rest) {
        add_after_dependencies(tree, index, &mut Vec::new(), &mut order);
    }
    order
        .into_iter()
        .filter_map(|i| entry(tree, i, applied))
        .collect()
}

fn add_after_dependencies(tree: &Tree, index: usize, path: &mut Vec<usize>, order: &mut Vec<usize>) {
    if order.contains(&index) || path.contains(&index) {
        return;
    }
    path.push(index);
    let node = &tree.nodes[index];
    for &needed in node.parent.iter().chain(&node.depends) {
        add_after_dependencies(tree, needed, path, order);
    }
    path.pop();
    order.push(index);
}

fn entry(tree: &Tree, index: usize, applied: &[String]) -> Option<Entry> {
    let node = &tree.nodes[index];
    let upgrade = node.upgrade.as_ref()?;
    let Kind::Manifest(recipe) = &node.kind else {
        return None;
    };
    (upgrade.always || applied.contains(recipe)).then(|| Entry {
        id: node.id.clone(),
        recipe: recipe.clone(),
        manifest: format!("{recipe}.upgrade"),
        label: upgrade.label.as_ref().unwrap_or(&node.label).clone(),
        note: upgrade.note.as_ref().or(node.note.as_ref()).cloned(),
    })
}

pub fn named(entries: Vec<Entry>, names: &[String]) -> Result<Vec<Entry>, String> {
    if let Some(name) = names.iter().find(|&n| entries.iter().all(|e| e.id != *n)) {
        let ids: Vec<&str> = entries.iter().map(|e| e.id.as_str()).collect();
        return Err(format!(
            "no upgrade for {name} here, choose from: {}",
            ids.join(", ")
        ));
    }
    Ok(entries.into_iter().filter(|e| names.contains(&e.id)).collect())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::Item;

    const CATALOG: &str = "
- id: gitdeck
  manifest: gitdeck
  upgrade: {}
- id: git
  manifest: git
- id: apt
  label: More apt packages
  manifest: apt
  upgrade:
    label: System packages
    always: true
- id: mise
  manifest: mise
  note: runtime version manager
  upgrade: {}
  children:
    - id: node
      manifest: node
      upgrade: {}
    - id: python
      manifest: python
      upgrade: {}
";

    fn tree() -> Tree {
        let items: Vec<Item> = serde_norway::from_str(CATALOG).unwrap();
        Tree::build(items, &["linux"], |m| {
            Ok(match m {
                "gitdeck" => vec!["git".into(), "node".into()],
                "node" | "python" => vec!["mise".into()],
                _ => Vec::new(),
            })
        })
        .unwrap()
    }

    fn strings(values: &[&str]) -> Vec<String> {
        values.iter().map(ToString::to_string).collect()
    }

    fn ids(entries: &[Entry]) -> Vec<&str> {
        entries.iter().map(|e| e.id.as_str()).collect()
    }

    #[test]
    fn offers_applied_recipes_after_what_they_depend_on() {
        // Given
        let applied = strings(&["git", "mise", "node", "gitdeck"]);

        // When
        let entries = entries(&tree(), &applied);

        // Then
        assert_eq!(ids(&entries), ["apt", "mise", "node", "gitdeck"]);
        assert_eq!(entries[1].manifest, "mise.upgrade");
        assert_eq!(entries[1].note.as_deref(), Some("runtime version manager"));
    }

    #[test]
    fn offers_the_system_packages_under_their_own_label_with_nothing_applied() {
        // When
        let entries = entries(&tree(), &[]);

        // Then
        assert_eq!(ids(&entries), ["apt"]);
        assert_eq!(entries[0].label, "System packages");
    }

    #[test]
    fn keeps_the_named_entries_in_order() {
        // Given
        let entries = entries(&tree(), &strings(&["mise", "node", "gitdeck"]));

        // When
        let named = named(entries, &strings(&["gitdeck", "node"])).unwrap();

        // Then
        assert_eq!(ids(&named), ["node", "gitdeck"]);
    }

    #[test]
    fn rejects_a_name_that_is_not_offered() {
        // Given
        let entries = entries(&tree(), &strings(&["mise"]));

        // When
        let error = named(entries, &strings(&["mise", "node"])).unwrap_err();

        // Then
        assert_eq!(error, "no upgrade for node here, choose from: apt, mise");
    }
}
