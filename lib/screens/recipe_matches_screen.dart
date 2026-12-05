import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:provider/provider.dart';
import 'package:quick_recipe/services/recipe_guide.dart';

import 'package:quick_recipe/utils/constants.dart';
import 'package:quick_recipe/screens/recipe_detail_screen.dart';
import 'package:quick_recipe/services/kitchen_repository.dart';
import 'package:quick_recipe/widgets/shared_widgets.dart';

class RecipeMatchesScreen extends StatefulWidget {
  const RecipeMatchesScreen({super.key, required this.fridge});
  final List<FridgeItem> fridge;
  @override
  State<RecipeMatchesScreen> createState() => _RecipeMatchesScreenState();
}

class _RecipeMatchesScreenState extends State<RecipeMatchesScreen> {
  late Future<List<FridgeSuggestion>> _future;
  late List<FridgeItem> _fridge = widget.fridge;
  StreamSubscription<List<FridgeItem>>? _watch;
  @override
  void initState() {
    super.initState();
    _future = _load();
    // Cooking a matched recipe can use up stock, so the list follows the fridge.
    _watch = context.read<KitchenRepository?>()!.watchFridge().listen((items) {
      if (_stock(items) == _stock(_fridge)) return;
      setState(() {
        _fridge = items;
        _future = _load();
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _watch?.cancel();
    super.dispose();
  }

  String _stock(List<FridgeItem> items) =>
      [for (final item in items) '${item.id}:${item.amount}'].join(',');

  /// Ranked like QuickRecipe AI's answers from the fridge, so both show the
  /// same recipes first.
  Future<List<FridgeSuggestion>> _load() async {
    final recipes = await context.read<KitchenRepository?>()!.recipes();
    final substitutes = SubstituteEntry.parse(
      await rootBundle.loadString('assets/ai/substitutes.json', cache: false),
    );
    return fridgeSuggestions(recipes, _fridge, substitutes);
  }

  void _reload() => setState(() {
    _future = _load();
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: kbackgroundColor,
    appBar: AppBar(
      backgroundColor: kbackgroundColor,
      title: const Text(
        "Recipes from your fridge",
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
    ),
    body: LoadPanel(
      future: _future,
      retry: _reload,
      builder: (ranked) {
        if (ranked.isEmpty) {
          return SingleChildScrollView(
            child: FeedbackPanel(
              title: 'No matching recipes yet',
              message: 'Add another ingredient to your fridge. Out-of-stock ingredients are excluded.',
              action: 'Back to fridge',
              onAction: () => Navigator.pop(context),
              icon: Icons.search_off,
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          children: [
            const Text(
              'Matches use the names of ingredients in stock. Check that you have enough before cooking.',
            ),
            const SizedBox(height: 16),
            ...ranked.map(
              (entry) => RecipeMatchCard(
                recipe: entry.recipe,
                available: entry.available,
                missing: entry.missing,
                swaps: entry.swaps,
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// White recipe card that opens the recipe detail. With [available] or
/// [missing] it shows which fridge ingredients match, otherwise the cooking
/// time and calories.
class RecipeMatchCard extends StatelessWidget {
  const RecipeMatchCard({
    super.key,
    required this.recipe,
    this.available = const [],
    this.missing = const [],
    this.swaps = const {},
  });
  final DocumentSnapshot<Map<String, dynamic>> recipe;
  final List<String> available, missing;

  /// Missing ingredients the fridge can replace, with what replaces them.
  final Map<String, List<String>> swaps;

  @override
  Widget build(BuildContext context) {
    final data = recipe.data() ?? const <String, dynamic>{};
    final fromFridge = available.isNotEmpty || missing.isNotEmpty;
    return Card(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            settings: const RouteSettings(name: '/recipe-detail'),
            builder: (_) => RecipeDetailScreen(documentSnapshot: recipe),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data['name']?.toString() ?? 'Recipe',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              if (fromFridge) ...[
                Text(
                  'Available: ${available.join(', ')}',
                  style: TextStyle(color: kBannerColor),
                ),
                Text(
                  missing.isEmpty
                      ? 'All ingredient types available'
                      : 'Still needed: ${missing.join(', ')}',
                ),
                if (swaps.isNotEmpty)
                  Text(
                    'Swap from your fridge: ${[for (final swap in swaps.entries) '${swap.key} with ${swap.value.join(' and ')}'].join(', ')}',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
              ] else
                Text(
                  '${data['time'] ?? '-'} Minutes • ${data['cal'] ?? '-'} Cal',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              const SizedBox(height: 8),
              const Text('View recipe →'),
            ],
          ),
        ),
      ),
    );
  }
}
