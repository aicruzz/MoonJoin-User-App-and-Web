import 'package:moonjoin/features/item/domain/models/item_model.dart';
import 'package:moonjoin/features/order/domain/models/order_details_model.dart' hide AddOn;

enum OrderLineIssueType {
  /// The menu no longer has it.
  unavailable,
  /// The menu has it, but not in a way that says for certain which one was ordered.
  unclear,
  /// A grocery-style variant always has something selected, so the customer confirms which.
  confirmChoice,
}

/// Something the customer ordered that the current menu cannot reproduce.
class OrderLineIssue {
  final OrderLineIssueType type;
  /// The option group; null for an extra or a variant.
  final String? group;
  /// What was ordered; null when the order does not say.
  final String? label;
  const OrderLineIssue(this.type, {this.group, this.label});

  String? get ordered => group != null && label != null ? '$group: $label' : label ?? group;
}

/// Customer Edit Order: what was chosen on an ordered line, carried over to the menu as
/// it is NOW. The vendor may have reordered, added, renamed or removed options since, so
/// positions mean nothing: options (which have no ids) are matched by exact group and
/// option name, as the server does, and extras by id. Whatever has no single match is
/// left unselected and listed in [issues]; the line cannot be saved until the customer
/// has dealt with each one.
class OrderLineSelection {
  final List<FoodVariation> _options;
  final String? _variant;
  final List<({int? id, String? name, int quantity})> _extras;

  OrderLineSelection(OrderDetailsModel line)
      : _options = List.of(line.foodVariation ?? const []),
        _variant = (line.variation?.isNotEmpty ?? false) ? line.variation!.first.type : null,
        _extras = [for (final e in line.addOns ?? const []) (id: e.id, name: e.name, quantity: e.quantity ?? 1)];

  final List<OrderLineIssue> issues = [];

  /// Required groups that nothing on the order answers: new ones, or ones whose choice is gone.
  final Set<String?> _unanswered = {};

  void resolve(OrderLineIssue issue) => issues.remove(issue);

  /// Picking a replacement in a choose-one group settles what was ordered there.
  void replaced(FoodVariation group) {
    if (!(group.multiSelect ?? false)) issues.removeWhere((i) => i.group != null && i.group == group.name);
  }

  void reset() {
    issues.clear();
    _unanswered.clear();
  }

  // ── Food options ──────────────────────────────────────────────────────────
  List<List<bool?>> matchOptions(Item item) {
    final List<FoodVariation> groups = item.foodVariations ?? [];
    final List<List<bool?>> selected = [
      for (final g in groups) List<bool?>.filled(g.variationValues?.length ?? 0, false, growable: true),
    ];

    for (final ordered in _options) {
      final List<String?> labels = [for (final v in ordered.variationValues ?? const <VariationValue>[]) v.level];
      if (labels.isEmpty && ordered.name != null) continue;
      void issue(OrderLineIssueType type, String? label) =>
          issues.add(OrderLineIssue(type, group: ordered.name, label: label));

      final List<int> at = [for (int i = 0; i < groups.length; i++) if (groups[i].name == ordered.name) i];
      final bool repeated = _options.where((o) => o.name == ordered.name).length > 1;
      if (ordered.name == null || at.length != 1 || repeated) {
        for (final label in labels.isEmpty ? [null] : labels) {
          issue(ordered.name != null && at.isEmpty ? OrderLineIssueType.unavailable : OrderLineIssueType.unclear, label);
        }
        continue;
      }

      final FoodVariation group = groups[at.single];
      final Map<int, String?> matched = {};
      for (final label in labels) {
        final List<int> values = [
          for (int i = 0; i < selected[at.single].length; i++) if (group.variationValues![i].level == label) i,
        ];
        values.length == 1
            ? matched[values.single] = label
            : issue(values.isEmpty ? OrderLineIssueType.unavailable : OrderLineIssueType.unclear, label);
      }

      // The group may now allow fewer choices than were ordered; which to keep is not ours to pick.
      final int limit = (group.multiSelect ?? false) ? (group.max ?? 0) : 1;
      if (limit > 0 && matched.length > limit) {
        for (final label in matched.values) {
          issue(OrderLineIssueType.unclear, label);
        }
      } else {
        for (final i in matched.keys) {
          selected[at.single][i] = true;
        }
      }
    }

    _unanswered.addAll(incompleteGroups(item, selected));
    return selected;
  }

  /// Required groups still short of a selection.
  static List<String?> incompleteGroups(Item item, List<List<bool?>> selected) => [
    for (int i = 0; i < (item.foodVariations?.length ?? 0) && i < selected.length; i++)
      if ((item.foodVariations![i].required ?? false) && selected[i].where((s) => s == true).length < _least(item.foodVariations![i]))
        item.foodVariations![i].name,
  ];

  static int _least(FoodVariation group) =>
      (group.multiSelect ?? false) && (group.min ?? 0) > 1 ? group.min! : 1;

  /// Those the order could not answer, to point out as soon as the page opens.
  List<String?> unansweredGroups(Item item, List<List<bool?>> selected) =>
      incompleteGroups(item, selected).where(_unanswered.contains).toList();

  // ── Variants (choice options) ─────────────────────────────────────────────
  /// A variant is stored as its option names joined ("Red-L"), so it is matched by
  /// those names in any order.
  List<int> matchVariant(Item item) {
    final List<ChoiceOptions> choices = item.choiceOptions ?? [];
    final String? ordered = (_variant ?? '').isEmpty ? null : _plain(_variant!);
    if (choices.isEmpty) {
      if (ordered != null) issues.add(OrderLineIssue(OrderLineIssueType.unavailable, label: _variant));
      return [];
    }

    List<List<int>> picks = [[]];
    for (final choice in choices) {
      picks = [for (final p in picks) for (int i = 0; i < (choice.options?.length ?? 0); i++) [...p, i]];
    }
    final List<List<int>> matches = ordered == null ? [] : [
      for (final p in picks)
        if (_joins([for (int c = 0; c < p.length; c++) _plain(choices[c].options![p[c]])], ordered)) p,
    ];
    if (matches.length == 1) return matches.single;

    issues.add(OrderLineIssue(OrderLineIssueType.confirmChoice, label: _variant));
    return List<int>.filled(choices.length, 0, growable: true);
  }

  static String _plain(String text) => text.replaceAll(' ', '');

  /// Whether [names], each used once in some order and joined by '-', spell [whole].
  static bool _joins(List<String> names, String whole) {
    if (names.length == 1) return names.single == whole;
    for (int i = 0; i < names.length; i++) {
      if (whole.startsWith('${names[i]}-') &&
          _joins([...names]..removeAt(i), whole.substring(names[i].length + 1))) {
        return true;
      }
    }
    return false;
  }

  // ── Extras ────────────────────────────────────────────────────────────────
  ({List<bool> active, List<int?> quantity}) matchExtras(Item item) {
    final List<AddOns> extras = item.addOns ?? [];
    final List<bool> active = List<bool>.filled(extras.length, false, growable: true);
    final List<int?> quantity = List<int?>.filled(extras.length, 1, growable: true);
    for (final ordered in _extras) {
      final bool hasId = (ordered.id ?? 0) != 0;
      final List<int> at = [
        for (int i = 0; i < extras.length; i++)
          if (hasId ? extras[i].id == ordered.id : extras[i].name == ordered.name) i,
      ];
      if (at.length == 1 && !active[at.single]) {
        active[at.single] = true;
        quantity[at.single] = ordered.quantity;
      } else {
        issues.add(OrderLineIssue(at.isEmpty ? OrderLineIssueType.unavailable : OrderLineIssueType.unclear, label: ordered.name));
      }
    }
    return (active: active, quantity: quantity);
  }
}
