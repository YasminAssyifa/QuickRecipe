import 'package:flutter_test/flutter_test.dart';
import 'package:quick_recipe/services/kitchen_repository.dart';

import 'support/fake_kitchen.dart';

FridgeItem egg({double amount = 2}) => FridgeItem(
  id: 'egg',
  name: 'Telur',
  amount: amount,
  unit: 'pcs',
  categoryId: 'protein',
);
void main() {
  test('Stock usage validates quantities and preserves decimal precision', () {
    expect(
      remainingStock(
        egg(),
        const StockUse(itemId: 'egg', amount: 0.125, unit: 'pcs'),
      ),
      1.875,
    );
    expect(
      remainingStock(
        egg(),
        const StockUse(itemId: 'egg', amount: 2, unit: 'pcs'),
      ),
      0,
    );
    for (final amount in [0.0, -1.0, 3.0, double.nan]) {
      expect(
        () => remainingStock(
          egg(),
          StockUse(itemId: 'egg', amount: amount, unit: 'pcs'),
        ),
        throwsStateError,
      );
    }
    expect(
      () => remainingStock(
        egg(),
        const StockUse(itemId: 'egg', amount: 1, unit: 'g'),
      ),
      throwsStateError,
    );
    expect(positiveAmount('0.0001'), isNotNull);
    expect(positiveAmount('0', allowZero: true), isNull);
  });
  test('Repeated stock operation only deducts once', () async {
    final repo = FakeKitchen()..items = [egg()];
    const usage = [StockUse(itemId: 'egg', amount: 1, unit: 'pcs')];
    await repo.useStock('op', usage);
    await repo.useStock('op', usage);
    expect(repo.items.single.amount, 1);
  });
  for (final input in ['', '0', '-1', 'NaN', 'Infinity', 'text', '100001']) {
    test(
      'Quantity rejects "$input"',
      () => expect(positiveAmount(input), isNotNull),
    );
  }
  test('Quantity accepts decimal comma and positive number', () {
    expect(positiveAmount('1,5'), isNull);
    expect(positiveAmount('100'), isNull);
  });
  test('Names reject whitespace and oversized input', () {
    expect(requiredName('  '), isNotNull);
    expect(requiredName('a' * 61), isNotNull);
    expect(requiredName('Egg'), isNull);
  });
  test('Ingredient aliases normalize Indonesian and English', () {
    expect(ingredientKey(' TELUR '), 'egg');
    expect(ingredientKey('Bawang   putih'), 'garlic');
  });
  test('Fridge data roundtrip preserves quantity and ID relation', () {
    final item = egg();
    final restored = FridgeItem.fromMap(item.id, item.toMap());
    expect(restored.amount, 2);
    expect(item.toMap()['ingredientId'], 'egg');
    expect(restored.categoryId, 'protein');
  });
  test('Collection IDs are deduplicated on serialization', () {
    const folder = RecipeCollection(
      id: 'c',
      name: 'Dinner',
      recipeIds: ['r', 'r'],
    );
    expect(folder.toMap()['recipeIds'], ['r']);
  });
  test('Matching separates available and missing ingredients', () {
    final match = IngredientMatch(['Egg', 'Cooked rice'], [egg()]);
    expect(match.present, ['Egg']);
    expect(match.missing, ['Cooked rice']);
    expect(match.ratio, .5);
  });
  test('Pantry staples are neither available nor missing', () {
    final match = IngredientMatch([
      'Telur',
      'Air',
      'Garam',
      'Minyak',
      'Salt',
      'Cooking oil',
      'Tomat',
    ], [egg()]);
    expect(match.present, ['Telur']);
    expect(match.missing, ['Tomat']);
    expect(match.ratio, .5);
  });
  test('Empty stock does not contribute to a match', () {
    final match = IngredientMatch(['Egg'], [egg(amount: 0)]);
    expect(match.present, isEmpty);
    expect(match.ratio, 0);
  });
  test('Legacy dates are ignored and omitted on next save', () {
    final item = FridgeItem.fromMap('egg', {
      ...egg().toMap(),
      'expiry': '2020-01-01',
    });
    expect(item.inStock, true);
    expect(item.toMap().containsKey('expiry'), false);
  });
  test('Longer fridge names still match the main ingredient', () {
    FridgeItem item(String name) => FridgeItem(
      id: name,
      name: name,
      amount: 1,
      unit: 'pcs',
      categoryId: 'other',
    );
    final match = IngredientMatch(
      ['Telur', 'Bawang merah', 'Bawang putih'],
      [item('Telur ayam kampung'), item('Bawang merah besar')],
    );
    expect(match.present, ['Telur', 'Bawang merah']);
    expect(match.missing, ['Bawang putih']);
  });
  test(
    'Empty recipe match is finite',
    () => expect(IngredientMatch([], []).ratio, 0),
  );
}
