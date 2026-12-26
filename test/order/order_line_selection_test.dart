// What was ordered, carried over to today's menu: by name or id, never by position, and
// never guessed when there is no single match.

import 'package:flutter_test/flutter_test.dart';
import 'package:moonjoin/features/item/domain/models/item_model.dart';
import 'package:moonjoin/features/order/domain/models/order_details_model.dart' hide AddOn;
import 'package:moonjoin/features/order/domain/models/order_details_model.dart' as order show AddOn;
import 'package:moonjoin/features/order/domain/models/order_line_selection.dart';

FoodVariation _group(String? name, List<String> labels, {bool multi = false, int max = 0, bool required = true}) => FoodVariation(
  name: name, multiSelect: multi, min: 0, max: max, required: required,
  variationValues: [for (final l in labels) VariationValue(level: l, optionPrice: 0)],
);
Item _menu(List<FoodVariation> groups) => Item(id: 1, foodVariations: groups);
OrderLineSelection _ordered(List<FoodVariation> groups) => OrderLineSelection(OrderDetailsModel(foodVariation: groups));
List<(OrderLineIssueType, String?)> _issues(OrderLineSelection s) => [for (final i in s.issues) (i.type, i.ordered)];

void main() {
  const unavailable = OrderLineIssueType.unavailable, unclear = OrderLineIssueType.unclear, confirm = OrderLineIssueType.confirmChoice;

  group('food options', () {
    test('two groups with the same name cannot be told apart', () {
      final s = _ordered([_group('Size', ['Large'])]);
      expect(s.matchOptions(_menu([_group('Size', ['Large']), _group('Size', ['Large'])])), [[false], [false]]);
      expect(_issues(s), [(unclear, 'Size: Large')]);
    });
    test('neither can two options with the same name', () {
      final s = _ordered([_group('Size', ['Large'])]);
      expect(s.matchOptions(_menu([_group('Size', ['Large', 'Large'])])), [[false, false]]);
      expect(_issues(s), [(unclear, 'Size: Large')]);
    });
    test('a group that now allows fewer choices does not keep some at random', () {
      final s = _ordered([_group('Protein', ['Beef', 'Fish'], multi: true, max: 2)]);
      expect(s.matchOptions(_menu([_group('Protein', ['Beef', 'Fish'])])), [[false, false]]);
      expect(_issues(s), [(unclear, 'Protein: Beef'), (unclear, 'Protein: Fish')]);
    });
    test('a renamed group is a missing one', () {
      final s = _ordered([_group('Size', ['Large'])]);
      final Item menu = _menu([_group('Portion', ['Large'])]);
      final selected = s.matchOptions(menu);
      expect(_issues(s), [(unavailable, 'Size: Large')]);
      expect(s.unansweredGroups(menu, selected), ['Portion']);
    });
    test('an order that does not say what was chosen is not passed over', () {
      final s = _ordered([FoodVariation()]);
      s.matchOptions(_menu([_group('Size', ['Large'])]));
      expect(_issues(s), [(unclear, null)]);
    });
    test('the item lost all its options', () {
      final s = _ordered([_group('Size', ['Large'])]);
      expect(s.matchOptions(_menu([])), isEmpty);
      expect(_issues(s), [(unavailable, 'Size: Large')]);
    });
  });

  group('variants', () {
    Item menu(List<List<String>> choices) => Item(id: 1, choiceOptions: [for (final c in choices) ChoiceOptions(name: 'c', title: 't', options: c)]);
    OrderLineSelection ordered(String? type) => OrderLineSelection(OrderDetailsModel(variation: type == null ? [] : [Variation(type: type)]));

    test('match by name whatever the order of options or attributes', () {
      for (final (type, choices, expected) in [
        ('Red-L', [['Blue', 'Red'], ['L', 'M']], [1, 0]),
        ('Red-L', [['M', 'L'], ['Red', 'Blue']], [1, 0]),
        ('DarkRed-X-L', [['Blue', 'Dark Red'], ['L', 'X-L']], [1, 1]),
      ]) {
        final s = ordered(type);
        expect(s.matchVariant(menu(choices)), expected, reason: type);
        expect(s.issues, isEmpty, reason: type);
      }
    });
    test('a missing or ambiguous one has to be confirmed', () {
      for (final (type, choices) in [
        ('Red-L', [['Blue'], ['L', 'M']]),
        ('Red-L', [['Red', 'Red'], ['L']]),
        ('Red', [['Red'], ['L', 'M']]),
      ]) {
        final s = ordered(type);
        expect(s.matchVariant(menu(choices)), [0, 0]);
        expect(_issues(s), [(confirm, type)]);
      }
      final s = ordered(null);
      s.matchVariant(menu([['L', 'M']]));
      expect(_issues(s), [(confirm, null)], reason: 'the item had no variants when it was ordered');
    });
    test('the item no longer has variants', () {
      final s = ordered('Red-L');
      expect(s.matchVariant(menu([])), isEmpty);
      expect(_issues(s), [(unavailable, 'Red-L')]);
    });
    test('an item without variants needs nothing', () {
      final s = ordered(null);
      expect(s.matchVariant(menu([])), isEmpty);
      expect(s.issues, isEmpty);
    });
  });

  test('extras match by id through renames and reordering, by name only without an id', () {
    final s = OrderLineSelection(OrderDetailsModel(addOns: [
      order.AddOn(id: 2, name: 'Stew', quantity: 4), order.AddOn(name: 'Plantain', quantity: 2), order.AddOn(id: 9, name: 'Egg', quantity: 1),
    ]));
    final m = s.matchExtras(Item(id: 1, addOns: [AddOns(id: 3, name: 'Plantain'), AddOns(id: 7, name: 'Egg'), AddOns(id: 2, name: 'Pepper stew')]));
    expect(m.active, [true, false, true]);
    expect(m.quantity, [2, 1, 4]);
    expect(_issues(s), [(unavailable, 'Egg')], reason: 'another extra that happens to share the name is not the one ordered');
  });

  test('matching again (a retry) starts over', () {
    final s = _ordered([_group('Size', ['Large'])]);
    s.matchOptions(_menu([]));
    s.reset();
    s.matchOptions(_menu([_group('Size', ['Large'])]));
    expect(s.issues, isEmpty);
  });
}
