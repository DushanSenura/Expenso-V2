import '../../../core/database/app_database.dart';

/// Read-only view of the (at most two level) category hierarchy.
///
/// Transactions may be filed under a parent or under a subcategory. Reports
/// and budgets for a parent include its subcategories; each transaction is
/// counted exactly once because it carries exactly one category id.
class CategoryTree {
  CategoryTree(Iterable<Category> all)
    : _byId = {for (final c in all) c.id: c} {
    for (final c in _byId.values) {
      final p = c.parentId;
      if (p != null && _byId.containsKey(p)) {
        (_children[p] ??= []).add(c);
      }
    }
    for (final list in _children.values) {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
  }

  final Map<String, Category> _byId;
  final Map<String, List<Category>> _children = {};

  Category? byId(String? id) => id == null ? null : _byId[id];

  /// Subcategories of [id], sorted by name (includes archived ones).
  List<Category> childrenOf(String id) => _children[id] ?? const [];

  bool hasChildren(String id) => (_children[id] ?? const []).isNotEmpty;

  /// The top-level category of [id] (itself when it is top-level or unknown).
  String rootOf(String id) {
    final p = _byId[id]?.parentId;
    return p != null && _byId.containsKey(p) ? p : id;
  }

  /// `child id -> parent id` for every subcategory, for roll-up aggregation.
  Map<String, String> get parentOf => {
    for (final c in _byId.values)
      if (c.parentId != null && _byId.containsKey(c.parentId))
        c.id: c.parentId!,
  };

  /// [id] together with all of its subcategories.
  Set<String> idsUnder(String id) => {id, ...childrenOf(id).map((c) => c.id)};

  /// "Parent › Child" for a subcategory, the plain name otherwise.
  String label(String id) {
    final c = _byId[id];
    if (c == null) return 'Category';
    final p = c.parentId == null ? null : _byId[c.parentId];
    return p == null ? c.name : '${p.name} › ${c.name}';
  }

  /// Categories of [kind] in display order: each parent followed by its
  /// subcategories. Archived entries are left out unless [includeArchived].
  /// A subcategory whose parent is archived is hidden with it.
  List<Category> ordered({String? kind, bool includeArchived = false}) {
    bool keep(Category c) =>
        (kind == null || c.kind == kind) && (includeArchived || !c.isArchived);
    final tops =
        _byId.values
            .where(
              (c) => (c.parentId == null || !_byId.containsKey(c.parentId)),
            )
            .where(keep)
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return [
      for (final t in tops) ...[t, ...childrenOf(t.id).where(keep)],
    ];
  }
}
