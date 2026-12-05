import 'package:flutter_test/flutter_test.dart';
import 'package:quick_recipe/utils/recipe_rows.dart';

void main() {
  final recipes = [for (var i = 0; i < 12; i++) i];
  final rows = <bool Function(int)>[
    (_) => true,
    (recipe) => recipe < 10,
    (recipe) => recipe.isEven,
    (recipe) => recipe > 1,
  ];

  test('Rows open with different recipes', () {
    final spread = spreadRows(recipes, rows, seed: 7);
    final fronts = [for (final row in spread) ...row.take(3)];
    expect(fronts.toSet(), hasLength(fronts.length));
  });

  test('Every row keeps all of its recipes', () {
    final spread = spreadRows(recipes, rows, seed: 7);
    for (var i = 0; i < rows.length; i++) {
      expect(spread[i].toSet(), recipes.where(rows[i]).toSet());
      expect(spread[i], hasLength(recipes.where(rows[i]).length));
    }
  });

  test('The same seed gives the same order and another seed changes it', () {
    expect(
      spreadRows(recipes, rows, seed: 7),
      spreadRows(recipes, rows, seed: 7),
    );
    expect(
      spreadRows(recipes, rows, seed: 7).first,
      isNot(spreadRows(recipes, rows, seed: 8).first),
    );
  });

  test('A small category still fills every row', () {
    final spread = spreadRows([1, 2], rows, seed: 3);
    expect(spread[0], unorderedEquals([1, 2]));
    expect(spread[1], unorderedEquals([1, 2]));
  });
}
