import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:quick_recipe/utils/constants.dart';

import 'package:quick_recipe/widgets/shared_widgets.dart';
import 'package:quick_recipe/services/recipe_admin_repository.dart';
import 'package:quick_recipe/screens/admin_add_recipe_screen.dart';

/// Which recipes the list shows when it is opened from a dashboard insight.
class RecipeListFilter {
  const RecipeListFilter(
    this.title, {
    this.category,
    this.recipeIds,
    this.incomplete = false,
  });
  final String title;
  final String? category;
  final Set<String>? recipeIds;

  /// Only recipes that still miss something, with what they miss.
  final bool incomplete;
}

class AdminRecipeListScreen extends StatefulWidget {
  const AdminRecipeListScreen({super.key, this.filter});
  final RecipeListFilter? filter;

  @override
  State<AdminRecipeListScreen> createState() => _AdminRecipeListScreenState();
}

class _AdminRecipeListScreenState extends State<AdminRecipeListScreen> {
  RecipeAdminRepository? _repo;
  late Future<List<DocumentSnapshot<Map<String, dynamic>>>> _recipes;
  final Set<String> _deleting = {};
  String _query = '';
  List<String> _categoryNames = const [];

  @override
  void initState() {
    super.initState();
    _repo = context.read<RecipeAdminRepository?>();
    _recipes = _load();
  }

  Future<List<DocumentSnapshot<Map<String, dynamic>>>> _load() async {
    final repo = _repo;
    if (repo == null) {
      throw StateError('Sign in as an admin to manage recipes.');
    }
    final filter = widget.filter;
    if (filter == null) return repo.recipes();
    // Checked again on every load, so a recipe that was just fixed leaves
    // the list of incomplete recipes.
    if (filter.incomplete) _categoryNames = await repo.categories();
    return [
      for (final recipe in await repo.recipes())
        if ((filter.category == null ||
                recipe.data()?['category'] == filter.category) &&
            (filter.recipeIds?.contains(recipe.id) ?? true) &&
            (!filter.incomplete || _missing(recipe).isNotEmpty))
          recipe,
    ];
  }

  List<String> _missing(DocumentSnapshot<Map<String, dynamic>> recipe) =>
      recipeMissing(recipe.data() ?? const {}, _categoryNames);

  void _reload() => setState(() {
    _recipes = _load();
  });

  // Open the form and refresh the list after a save
  Future<void> _openForm([
    DocumentSnapshot<Map<String, dynamic>>? recipe,
  ]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => AdminAddRecipeScreen(recipe: recipe),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  Future<void> _delete(DocumentSnapshot<Map<String, dynamic>> recipe) async {
    final repo = _repo;
    final name = '${recipe.data()?['name'] ?? 'this recipe'}';
    if (repo == null || _deleting.contains(recipe.id)) return;
    if (!await confirmRemoval(context, name)) return;
    setState(() => _deleting.add(recipe.id));
    try {
      await repo.delete(recipe.id);
      if (!mounted) return;
      showMessage(context, 'Recipe deleted.');
      _reload();
    } catch (error) {
      if (mounted) showMessage(context, messageFor(error), isError: true);
    } finally {
      if (mounted) setState(() => _deleting.remove(recipe.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kbackgroundColor,
      appBar: AppBar(
        backgroundColor: kbackgroundColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: Colors.black,
        title: Text(
          widget.filter?.title ?? 'Recipe List',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'Add Recipe',
            onPressed: () => _openForm(),
            icon: const Icon(
              Icons.add_circle_outline,
              color: kprimaryColor,
              size: 28,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),

      body: LoadPanel<List<DocumentSnapshot<Map<String, dynamic>>>>(
        future: _recipes,
        retry: _reload,
        builder: (recipes) {
          if (recipes.isEmpty) {
            return SingleChildScrollView(
              child: FeedbackPanel(
                title: widget.filter == null
                    ? 'No recipes yet'
                    : 'Nothing to review',
                message: widget.filter == null
                    ? 'Add the first recipe to start the catalog.'
                    : 'There are no recipes in this list right now.',
                action: 'Add recipe',
                onAction: () => _openForm(),
                icon: Icons.menu_book_outlined,
              ),
            );
          }
          final shown = [
            for (final recipe in recipes)
              if ('${recipe.data()?['name'] ?? ''}'.toLowerCase().contains(
                _query,
              ))
                recipe,
          ];
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: TextField(
                  decoration: fieldStyle('Search recipes'),
                  onChanged: (query) =>
                      setState(() => _query = query.trim().toLowerCase()),
                ),
              ),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'No recipes match your search.',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    _reload();
                    try {
                      await _recipes;
                    } catch (_) {
                      // The error is shown by the panel after the refresh.
                    }
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    itemCount: shown.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final recipe = shown[index];
                      final data = recipe.data() ?? const <String, dynamic>{};
                      return Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 4,
                            ),
                            onTap: () => _openForm(recipe),
                            title: Text(
                              '${data['name'] ?? 'Untitled recipe'}',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              widget.filter?.incomplete ?? false
                                  ? 'Missing: ${_missing(recipe).join(', ')}'
                                  : '${data['category'] ?? '-'} • ${data['time'] ?? '-'} min',
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                            trailing: _deleting.contains(recipe.id)
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : IconButton(
                                    tooltip: 'Delete recipe',
                                    onPressed: () => _delete(recipe),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
