import 'dart:math';

/// Fixed for one app launch, so the Home order stays put while scrolling or
/// searching and changes the next time the app opens.
final int homeShuffleSeed = DateTime.now().millisecondsSinceEpoch;

/// Shuffles [recipes] once with [seed] and fills each row in that order.
/// A recipe already among the first [front] cards of an earlier row moves to
/// the back of later rows, so the rows do not open with the same dishes.
List<List<T>> spreadRows<T>(
  List<T> recipes,
  List<bool Function(T recipe)> rows, {
  required int seed,
  int front = 3,
}) {
  final order = List.of(recipes)..shuffle(Random(seed));
  final shown = <T>{};
  return [
    for (final belongs in rows)
      () {
        final row = order.where(belongs).toList();
        final ordered = [
          ...row.where((recipe) => !shown.contains(recipe)),
          ...row.where(shown.contains),
        ];
        shown.addAll(ordered.take(front));
        return ordered;
      }(),
  ];
}
