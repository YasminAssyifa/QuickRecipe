import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:quick_recipe/utils/constants.dart';

import 'package:quick_recipe/services/kitchen_repository.dart' show amountText;
import 'package:quick_recipe/widgets/shared_widgets.dart';
import 'package:quick_recipe/services/recipe_admin_repository.dart';

class AdminAddRecipeScreen extends StatefulWidget {
  const AdminAddRecipeScreen({super.key, this.recipe});

  /// The recipe to edit, or null to add a new one.
  final DocumentSnapshot<Map<String, dynamic>>? recipe;

  @override
  State<AdminAddRecipeScreen> createState() => _AdminAddRecipeScreenState();
}

class _AdminAddRecipeScreenState extends State<AdminAddRecipeScreen> {
  final _formKey = GlobalKey<FormState>();

  // Text controllers
  final _nameController = TextEditingController();
  final _imageController = TextEditingController();
  final _imageCreditController = TextEditingController();
  final _calController = TextEditingController();
  final _calNoteController = TextEditingController();
  final _timeController = TextEditingController();
  final _ingredientsNameController = TextEditingController();
  final _ingredientsAmountController = TextEditingController();
  final _stepController = TextEditingController();

  RecipeAdminRepository? _repo;
  late Future<List<String>> _categories;
  bool _saving = false;

  // Selected category
  String? selectedCategory;

  // Store selected tags and allergens
  final Set<String> selectedTags = {};
  final Set<String> selectedAllergens = {};

  bool get _editing => widget.recipe != null;

  /// Everything the form holds, to tell whether there are unsaved changes.
  String _snapshot() => [
    for (final controller in [
      _nameController,
      _imageController,
      _imageCreditController,
      _calController,
      _calNoteController,
      _timeController,
      _ingredientsNameController,
      _ingredientsAmountController,
      _stepController,
    ])
      controller.text,
    selectedCategory ?? '',
    (selectedTags.toList()..sort()).join(','),
    (selectedAllergens.toList()..sort()).join(','),
  ].join('|');
  late final String _initial;

  /// Leaving with unsaved changes asks first, so typed data is not lost by
  /// an accidental back press.
  Future<void> _leave() async {
    if (_snapshot() != _initial &&
        !await confirmRemoval(
          context,
          'changes',
          title: 'Discard changes?',
          message: 'Your changes to this recipe have not been saved.',
          action: 'Discard',
        )) {
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  void initState() {
    super.initState();
    _repo = context.read<RecipeAdminRepository?>();
    _categories = _loadCategories();
    final data = widget.recipe?.data();
    if (data != null) {
      final draft = RecipeDraft.fromMap(data);
      _nameController.text = draft.name;
      _imageController.text = draft.image;
      _imageCreditController.text = draft.imageAttribution;
      _calController.text = draft.calories > 0 ? '${draft.calories}' : '';
      _calNoteController.text = draft.calorieNote;
      _timeController.text = draft.minutes > 0 ? '${draft.minutes}' : '';
      _ingredientsNameController.text = draft.ingredients.join('\n');
      _ingredientsAmountController.text = draft.amounts
          .map((amount) => amountText(amount.toDouble()))
          .join('\n');
      _stepController.text = draft.steps.join('\n');
      selectedCategory = draft.category.isEmpty ? null : draft.category;
      selectedTags.addAll(draft.tags.where(recipeTags.contains));
      selectedAllergens.addAll(draft.allergens.where(recipeAllergens.contains));
    }
    _initial = _snapshot();
  }

  Future<List<String>> _loadCategories() async {
    final repo = _repo;
    if (repo == null) {
      throw StateError('Sign in as an admin to manage recipes.');
    }
    final names = await repo.categories();
    final current = selectedCategory ?? widget.recipe?.data()?['category'];
    return [
      ...names,
      if (current is String && current.isNotEmpty && !names.contains(current))
        current,
    ];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _imageController.dispose();
    _imageCreditController.dispose();
    _calController.dispose();
    _calNoteController.dispose();
    _timeController.dispose();
    _ingredientsNameController.dispose();
    _ingredientsAmountController.dispose();
    _stepController.dispose();
    super.dispose();
  }

  // Category picker in the same popup style as the fridge ingredient group.
  Widget _buildCategoryField(List<String> categories) {
    return FormField<String>(
      initialValue: selectedCategory,
      validator: (value) {
        if (value == null) {
          return 'Please select a category.';
        }
        return null;
      },
      builder: (FormFieldState<String> state) {
        final selectedValue = state.value;

        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _saving
              ? null
              : () async {
                  final RenderBox button =
                      state.context.findRenderObject() as RenderBox;

                  final RenderBox overlay =
                      Overlay.of(context).context.findRenderObject()
                          as RenderBox;

                  final position = RelativeRect.fromRect(
                    Rect.fromPoints(
                      button.localToGlobal(Offset.zero, ancestor: overlay),
                      button.localToGlobal(
                        button.size.bottomRight(Offset.zero),
                        ancestor: overlay,
                      ),
                    ),
                    Offset.zero & overlay.size,
                  );

                  final value = await showMenu<String>(
                    context: context,
                    position: position,
                    constraints: BoxConstraints(
                      minWidth: button.size.width,
                      maxWidth: button.size.width,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    color: Colors.white,
                    elevation: 8,
                    items: categories.map((category) {
                      return PopupMenuItem<String>(
                        value: category,
                        child: Text(
                          category,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                  );

                  if (value != null) {
                    state.didChange(value);

                    setState(() {
                      selectedCategory = value;
                    });
                  }
                },
          child: InputDecorator(
            decoration: fieldStyle('Category').copyWith(
              errorText: state.errorText,
              suffixIcon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
            isEmpty: false,
            child: Text(
              selectedValue ?? 'Select category',
              style: TextStyle(
                fontSize: 16,
                color:
                    selectedValue == null
                        ? Colors.grey.shade600
                        : Colors.black87,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTextField({
    required String label,
    required TextEditingController controller,
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType:
          keyboardType ??
          (maxLines > 1 ? TextInputType.multiline : TextInputType.text),
      decoration: fieldStyle(label, hint: hint),
      validator:
          validator ??
          (value) {
            if (value == null || value.trim().isEmpty) {
              return '$label is required.';
            }
            return null;
          },
    );
  }

  // Convert multiline input into a list
  List<String> _getLines(String value) {
    return value
        .split('\n')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }

  // Validate recipe name
  String? _validateName(String? value) {
    final name = (value ?? '').trim();
    if (name.isEmpty) return 'Recipe name is required.';
    if (name.length < 2 || name.length > 60) {
      return 'Use 2 to 60 characters.';
    }
    return null;
  }

  // Validate a whole number within a range
  String? Function(String?) _validateNumber(String label, int max) {
    return (value) {
      if (value == null || value.trim().isEmpty) return '$label is required.';
      final number = int.tryParse(value.trim());
      if (number == null) return '$label must be a whole number.';
      if (number <= 0 || number > max) {
        return '$label must be between 1 and $max.';
      }
      return null;
    };
  }

  // Validate image URL
  String? _validateImage(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Image URL is required.';
    }
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !uri.hasScheme ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return 'Please enter a valid image URL.';
    }
    if (value.trim().length > 500) return 'Use a shorter image URL.';
    return null;
  }

  // Validate optional short text
  String? _validateOptional(String? value) =>
      (value ?? '').trim().length > 200 ? 'Use at most 200 characters.' : null;

  // Validate ingredient names
  String? _validateIngredients(String? value) {
    final ingredients = _getLines(value ?? '');
    if (ingredients.length < 2) {
      return 'A recipe must have at least 2 ingredients.';
    }
    if (ingredients.length > 40) return 'Use at most 40 ingredients.';
    return null;
  }

  // Validate amounts in grams, one per ingredient
  String? _validateAmounts(String? value) {
    final amounts = _getLines(value ?? '');
    final ingredients = _getLines(_ingredientsNameController.text);
    if (amounts.length != ingredients.length) {
      return 'The number of ingredients and amounts must match.';
    }
    for (final amount in amounts) {
      final grams = num.tryParse(amount.replaceAll(',', '.'));
      if (grams == null || grams <= 0) {
        return 'Write each amount in grams as a number, for example 120.';
      }
    }
    return null;
  }

  // Validate cooking steps
  String? _validateSteps(String? value) {
    final steps = _getLines(value ?? '');
    if (steps.isEmpty) return 'Cooking steps are required.';
    if (steps.length > 30) return 'Use at most 30 steps.';
    return null;
  }

  // Chips used for tags and allergens
  Widget _buildChipSection({
    required String title,
    required String description,
    required Map<String, String> labels,
    required Set<String> selected,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          description,
          style: const TextStyle(color: Colors.grey, fontSize: 13),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: labels.entries.map((entry) {
            final isSelected = selected.contains(entry.key);
            return FilterChip(
              label: Text(entry.value),
              selected: isSelected,
              selectedColor: kprimaryColor.withValues(alpha: 0.2),
              checkmarkColor: kprimaryColor,
              onSelected: (value) {
                setState(() {
                  if (value) {
                    selected.add(entry.key);
                  } else {
                    selected.remove(entry.key);
                  }
                });
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  RecipeDraft _draft() => RecipeDraft(
    name: _nameController.text,
    category: selectedCategory!,
    image: _imageController.text,
    calories: int.parse(_calController.text.trim()),
    minutes: int.parse(_timeController.text.trim()),
    ingredients: _getLines(_ingredientsNameController.text),
    amounts: [
      for (final amount in _getLines(_ingredientsAmountController.text))
        num.parse(amount.replaceAll(',', '.')),
    ],
    steps: _getLines(_stepController.text),
    tags: recipeTags.where(selectedTags.contains).toList(),
    allergens: recipeAllergens.where(selectedAllergens.contains).toList(),
    imageAttribution: _imageCreditController.text,
    calorieNote: _calNoteController.text,
  );

  // Save recipe form
  Future<void> _saveRecipe() async {
    final repo = _repo;
    if (_saving || repo == null) return;
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final draft = _draft();
    setState(() => _saving = true);
    try {
      if (await repo.imageInUse(draft.image, exceptId: widget.recipe?.id)) {
        if (mounted) {
          showMessage(
            context,
            'Another recipe already uses this image URL.',
            isError: true,
          );
        }
        return;
      }
      if (_editing) {
        await repo.update(widget.recipe!.id, draft);
      } else {
        await repo.create(draft);
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger.showSnackBar(
        messageSnackBar(_editing ? 'Recipe updated.' : 'Recipe added.'),
      );
    } catch (error) {
      if (mounted) showMessage(context, messageFor(error), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _leave();
      },
      child: Scaffold(
        backgroundColor: kbackgroundColor,
        appBar: AppBar(
          backgroundColor: kbackgroundColor,
          elevation: 0,
          scrolledUnderElevation: 0,
          foregroundColor: Colors.black,
          title: Text(
            _editing ? 'Edit Recipe' : 'Add Recipe',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
        ),
        body: LoadPanel<List<String>>(
          future: _categories,
          retry: () => setState(() {
            _categories = _loadCategories();
          }),
          builder: (categories) => Form(
            key: _formKey,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Recipe Information',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),

                  // Recipe name
                  _buildTextField(
                    label: 'Recipe Name',
                    controller: _nameController,
                    hint: 'Enter recipe name',
                    validator: _validateName,
                  ),
                  const SizedBox(height: 16),

                  _buildCategoryField(categories),
                  const SizedBox(height: 16),

                  // Image URL
                  _buildTextField(
                    label: 'Image',
                    controller: _imageController,
                    hint: 'Enter image URL',
                    keyboardType: TextInputType.url,
                    validator: _validateImage,
                  ),
                  // Preview of the photo at the URL, so a wrong link shows
                  // before the recipe is saved.
                  ListenableBuilder(
                    listenable: _imageController,
                    builder: (context, _) {
                      final url = _imageController.text.trim();
                      if (!url.startsWith('http')) return const SizedBox();
                      return Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: RecipePhoto(
                          image: NetworkImage(url),
                          height: 140,
                          radius: 12,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),

                  // Image credit
                  _buildTextField(
                    label: 'Image Credit (optional)',
                    controller: _imageCreditController,
                    hint: 'e.g. Photo by the team',
                    validator: _validateOptional,
                  ),
                  const SizedBox(height: 16),

                  // Calories and cooking time
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _buildTextField(
                          label: 'Calories (cal)',
                          controller: _calController,
                          hint: 'e.g. 250',
                          keyboardType: TextInputType.number,
                          validator: _validateNumber('Calories', 5000),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _buildTextField(
                          label: 'Cooking Time (min)',
                          controller: _timeController,
                          hint: 'e.g. 30',
                          keyboardType: TextInputType.number,
                          validator: _validateNumber('Cooking time', 1440),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Calorie note
                  _buildTextField(
                    label: 'Calorie Note (optional)',
                    controller: _calNoteController,
                    hint: 'e.g. Estimated per serving',
                    validator: _validateOptional,
                  ),
                  const SizedBox(height: 28),

                  // Ingredients section
                  const Text(
                    'Ingredients',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Amounts are in grams for one serving, in the same order as the ingredients.',
                    style: TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                  const SizedBox(height: 16),

                  _buildTextField(
                    label: 'Ingredients Name',
                    controller: _ingredientsNameController,
                    hint: 'Enter ingredients, one per line',
                    maxLines: 4,
                    validator: _validateIngredients,
                  ),
                  const SizedBox(height: 16),

                  _buildTextField(
                    label: 'Ingredients Amount (g)',
                    controller: _ingredientsAmountController,
                    hint: 'Enter amounts, one per line',
                    maxLines: 4,
                    validator: _validateAmounts,
                  ),
                  const SizedBox(height: 28),

                  // Cooking instructions
                  const Text(
                    'Cooking Instructions',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),

                  _buildTextField(
                    label: 'Cooking Steps',
                    controller: _stepController,
                    hint: 'Write cooking instructions, one step per line',
                    maxLines: 5,
                    validator: _validateSteps,
                  ),
                  const SizedBox(height: 28),

                  // Recipe tags
                  _buildChipSection(
                    title: 'Recipe Tags',
                    description: 'Select tags that describe this recipe.',
                    labels: recipeTagLabels,
                    selected: selectedTags,
                  ),
                  const SizedBox(height: 28),

                  // Allergens
                  _buildChipSection(
                    title: 'Allergens',
                    description: 'Select every allergen this recipe contains.',
                    labels: recipeAllergenLabels,
                    selected: selectedAllergens,
                  ),
                  const SizedBox(height: 28),

                  PrimaryAction(
                    label: 'Save Recipe',
                    busy: _saving,
                    onPressed: _saveRecipe,
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
