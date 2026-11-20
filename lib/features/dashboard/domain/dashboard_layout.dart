import 'dart:convert';

/// Dashboard sections that exist today. Later phases append new ids; saved
/// layouts that predate them get the new sections added at the end.
class DashboardSection {
  const DashboardSection._();
  static const balance = 'balance';
  static const quickActions = 'quick_actions';
  static const cashFlow = 'cash_flow';
  static const spending = 'spending';
  static const accounts = 'accounts';
  static const recent = 'recent';
  static const budgets = 'budgets';
  static const goals = 'goals';
  static const upcoming = 'upcoming';
  static const insights = 'insights';

  static const defaultOrder = [
    balance,
    quickActions,
    insights,
    upcoming,
    cashFlow,
    spending,
    budgets,
    goals,
    accounts,
    recent,
  ];

  static const titles = {
    insights: 'Financial insights',
    upcoming: 'Upcoming obligations',
    budgets: 'Budget progress',
    goals: 'Savings goals',
    balance: 'Balance overview',
    quickActions: 'Quick actions',
    cashFlow: 'Cash flow',
    spending: 'Spending categories',
    accounts: 'Accounts',
    recent: 'Recent transactions',
  };
}

class SectionConfig {
  const SectionConfig(this.id, {this.visible = true});
  final String id;
  final bool visible;
  SectionConfig copyWith({bool? visible}) =>
      SectionConfig(id, visible: visible ?? this.visible);
}

class DashboardLayout {
  const DashboardLayout({required this.sections, this.compact = false});

  factory DashboardLayout.defaults() => DashboardLayout(
    sections: [
      for (final id in DashboardSection.defaultOrder) SectionConfig(id),
    ],
  );

  final List<SectionConfig> sections;
  final bool compact;

  List<String> get visibleIds => [
    for (final s in sections.where((s) => s.visible)) s.id,
  ];

  DashboardLayout copyWith({List<SectionConfig>? sections, bool? compact}) =>
      DashboardLayout(
        sections: sections ?? this.sections,
        compact: compact ?? this.compact,
      );

  String encode() => jsonEncode({
    'compact': compact,
    'sections': [
      for (final s in sections) {'id': s.id, 'visible': s.visible},
    ],
  });

  /// Tolerant decoding: unknown ids are dropped, missing ones appended, and
  /// corrupt input falls back to the defaults.
  static DashboardLayout decode(String? raw) {
    if (raw == null) return DashboardLayout.defaults();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final known = DashboardSection.defaultOrder.toSet();
      final seen = <String>{};
      final list = <SectionConfig>[];
      for (final e in (map['sections'] as List)) {
        final id = (e as Map)['id'] as String;
        if (known.contains(id) && seen.add(id)) {
          list.add(SectionConfig(id, visible: e['visible'] as bool? ?? true));
        }
      }
      for (final id in DashboardSection.defaultOrder) {
        if (!seen.contains(id)) list.add(SectionConfig(id));
      }
      return DashboardLayout(
        sections: list,
        compact: map['compact'] as bool? ?? false,
      );
    } catch (_) {
      return DashboardLayout.defaults();
    }
  }
}
