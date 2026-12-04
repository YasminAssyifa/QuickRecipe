import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;

import 'package:quick_recipe/services/chat_repository.dart';
import 'package:quick_recipe/services/intent_classifier.dart';
import 'package:quick_recipe/services/kitchen_repository.dart';

const quickMinutes = 30;
const fewIngredients = 5;
const lowCalories = 400;
const maxSuggestions = 3;
const maxSwaps = 2;
const _catalogLifetime = Duration(minutes: 5);

/// QuickRecipe AI without a language model: the trained intent model picks
/// what the user wants, and the answer is built from the recipe catalog, the
/// user's fridge and the substitution table.
class RecipeGuideRepository extends FirestoreChatRepository {
  RecipeGuideRepository(
    super.uid,
    this.kitchen, {
    Future<RecipeGuide> Function()? loader,
  }) : _loader = loader ?? RecipeGuide.load;
  final KitchenRepository kitchen;
  final Future<RecipeGuide> Function() _loader;
  Future<RecipeGuide>? _guide;
  List<DocumentSnapshot<Map<String, dynamic>>>? _catalog;
  DateTime? _catalogTime;
  final ChatMemory _memory = ChatMemory();
  List<ChatExchange> _saved = const [];
  bool _restored = false;

  @override
  Future<List<ChatExchange>> history() async => _saved = await super.history();

  @override
  Future<void> clear() async {
    await super.clear();
    _saved = const [];
    _memory
      ..shown = []
      ..plan = []
      ..search = null
      ..searchPreference = MealPreference.none;
  }

  @override
  Future<AiReply> reply(
    List<ChatMessage> conversation, {
    MealPreference preference = MealPreference.none,
  }) async {
    final question = conversation.lastWhere(
      (message) => message.fromUser,
      orElse: () => throw StateError('Type a question first.'),
    );
    final RecipeGuide guide;
    try {
      guide = await (_guide ??= _loader());
    } catch (_) {
      _guide = null;
      throw StateError(
        'QuickRecipe AI is not available right now. Try again later.',
      );
    }
    final recipes = await _recipes();
    // After the app is opened again, the memory starts empty; it is rebuilt
    // once from the saved chat so follow-up questions keep working.
    if (!_restored) {
      _restored = true;
      guide.restore(_memory, _saved, recipes);
    }
    final reply = await guide.answer(
      question.text,
      recipes: recipes,
      fridge: _fridge,
      preference: preference,
      memory: _memory,
    );
    return reply;
  }

  Future<List<DocumentSnapshot<Map<String, dynamic>>>> _recipes() async {
    final time = _catalogTime;
    if (_catalog != null &&
        time != null &&
        DateTime.now().difference(time) < _catalogLifetime) {
      return _catalog!;
    }
    try {
      _catalog = await kitchen.recipes();
      _catalogTime = DateTime.now();
      return _catalog!;
    } catch (_) {
      throw StateError(
        'Recipes could not be loaded. Check your connection and try again.',
      );
    }
  }

  Future<List<FridgeItem>> _fridge() async {
    try {
      return await kitchen.fridge();
    } catch (_) {
      throw StateError(
        'Your fridge could not be loaded. Check your connection and try again.',
      );
    }
  }
}

/// What the chat remembers between questions while the AI screen is open:
/// the recipes shown last, the last meal plan and the last recipe search.
class ChatMemory {
  List<String> shown = [];
  List<List<String>> plan = [];
  String? search;
  MealPreference searchPreference = MealPreference.none;
}

/// A short cooking tip, found by the phrases in [words].
class CookingTip {
  const CookingTip({
    required this.topic,
    required this.words,
    required this.text,
  });
  final String topic, text;
  final List<String> words;

  static List<CookingTip> parse(String source) => [
    for (final item
        in (jsonDecode(source) as Map<String, dynamic>)['items'] as List)
      CookingTip(
        topic: item['topic'] as String,
        words: List<String>.from(item['words'] as List),
        text: item['text'] as String,
      ),
  ];
}

class SubstituteOption {
  const SubstituteOption(this.text, {this.uses = const []});
  factory SubstituteOption.fromJson(Object? json) => json is String
      ? SubstituteOption(json)
      : SubstituteOption(
          (json as Map<String, dynamic>)['text'] as String,
          uses: List<String>.from(json['uses'] ?? const []),
        );
  final String text;

  /// Ingredients this option needs, used to check the user's fridge.
  final List<String> uses;
}

class SubstituteEntry {
  const SubstituteEntry({
    required this.label,
    required this.names,
    required this.options,
    this.note = '',
  });
  factory SubstituteEntry.fromJson(Map<String, dynamic> json) =>
      SubstituteEntry(
        label: json['label'] as String,
        names: List<String>.from(json['names'] as List),
        options: [
          for (final option in json['options'] as List)
            SubstituteOption.fromJson(option),
        ],
        note: json['note'] as String? ?? '',
      );
  final String label;
  final List<String> names;
  final List<SubstituteOption> options;
  final String note;

  static List<SubstituteEntry> parse(String source) =>
      ((jsonDecode(source) as Map<String, dynamic>)['items'] as List)
          .map((item) => SubstituteEntry.fromJson(item as Map<String, dynamic>))
          .toList();
}

/// Ingredient keys of the fridge items in stock.
Set<String> _stockKeys(List<FridgeItem> fridge) => {
  for (final item in fridge)
    if (item.inStock) ...fridgeKeys(item.name),
};

/// How an ingredient is named in answers: in Indonesian when the catalog
/// uses an English name.
String _display(String ingredient) =>
    _indonesianNames[_ingredient(ingredient)] ?? ingredient.toLowerCase();

String _capitalize(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Shallots, garlic and onion are in almost every kitchen, so they make a
/// weak reason on their own.
const _aromatics = {'bawang merah', 'shallot', 'garlic', 'onion'};

bool _isStaple(String ingredient) =>
    pantryStaples.contains(ingredientKey(ingredient));

/// A recipe from the fridge with the substitutes that cover missing items.
SubstituteEntry? _entryIn(
  List<SubstituteEntry> substitutes,
  String ingredient,
) {
  final key = ingredientKey(ingredient);
  for (final entry in substitutes) {
    if (entry.names.any((name) => ingredientKey(name) == key)) return entry;
  }
  return null;
}

bool _canUse(SubstituteOption option, Set<String> stock) =>
    option.uses.isNotEmpty &&
    option.uses.every(
      (use) => _isStaple(use) || stock.contains(ingredientKey(use)),
    );

/// A substitute for [ingredient] that the user can make from the fridge.
SubstituteOption? _swapIn(
  List<SubstituteEntry> substitutes,
  String ingredient,
  Set<String> stock,
) {
  for (final option in _entryIn(substitutes, ingredient)?.options ?? const []) {
    if (_canUse(option, stock)) return option;
  }
  return null;
}

/// Recipes that use something from the fridge, best first: those that can
/// be cooked now, counting substitutes from the fridge, then by how much of
/// the recipe is already there.
List<_FridgeMatch> _rankFridge(
  List<_Recipe> recipes,
  List<FridgeItem> fridge,
  List<SubstituteEntry> substitutes,
) {
  final stock = _stockKeys(fridge);
  final ranked = <_FridgeMatch>[];
  for (final recipe in recipes) {
    final match = IngredientMatch(recipe.ingredients, fridge);
    if (match.present.isEmpty) continue;
    // The ingredients in a recipe's name are what makes the dish, so they
    // are never swapped for something else.
    ranked.add(
      _FridgeMatch(recipe, match, {
        for (final name in match.missing)
          if (!recipe.nameForms.contains(_form(name)))
            name: ?_swapIn(substitutes, name, stock),
      }),
    );
  }
  return ranked..sort((a, b) {
    if (a.ready != b.ready) return a.ready ? -1 : 1;
    final byRatio = b.match.ratio.compareTo(a.match.ratio);
    if (byRatio != 0) return byRatio;
    final byUnsolved = a.unsolved.length.compareTo(b.unsolved.length);
    return byUnsolved != 0
        ? byUnsolved
        : a.recipe.order.compareTo(b.recipe.order);
  });
}

/// A recipe for the Find recipes screen, ranked the same way QuickRecipe AI
/// suggests recipes from the fridge.
class FridgeSuggestion {
  const FridgeSuggestion({
    required this.recipe,
    required this.available,
    required this.missing,
    required this.swaps,
  });
  final DocumentSnapshot<Map<String, dynamic>> recipe;
  final List<String> available;

  /// Missing ingredients without a substitute in the fridge.
  final List<String> missing;

  /// Missing ingredients the fridge can replace, with what replaces them.
  final Map<String, List<String>> swaps;
}

List<FridgeSuggestion> fridgeSuggestions(
  List<DocumentSnapshot<Map<String, dynamic>>> recipes,
  List<FridgeItem> fridge,
  List<SubstituteEntry> substitutes,
) {
  final catalog = [
    for (var i = 0; i < recipes.length; i++)
      _Recipe(recipes[i])..order = i.toDouble(),
  ];
  return [
    for (final entry in _rankFridge(catalog, fridge, substitutes))
      FridgeSuggestion(
        recipe: entry.recipe.doc,
        available: entry.match.present,
        missing: entry.unsolved,
        swaps: {
          for (final swap in entry.swaps.entries)
            _display(swap.key): swap.value.uses,
        },
      ),
  ];
}

class _FridgeMatch {
  _FridgeMatch(this.recipe, this.match, this.swaps)
    : unsolved = [
        for (final name in match.missing)
          if (!swaps.containsKey(name)) name,
      ];
  final _Recipe recipe;
  final IngredientMatch match;
  final Map<String, SubstituteOption> swaps;
  final List<String> unsolved;

  /// Cookable now: every missing item has a substitute in the fridge, at
  /// most [maxSwaps] are needed, and at least half the ingredients are there.
  bool get ready =>
      unsolved.isEmpty &&
      swaps.length <= maxSwaps &&
      match.present.length * 2 >= match.present.length + match.missing.length;
}

class RecipeGuide {
  RecipeGuide({
    required this.classifier,
    required this.substitutes,
    this.tips = const [],
    math.Random? random,
  }) : _random = random ?? math.Random();
  final IntentClassifier classifier;
  final List<SubstituteEntry> substitutes;
  final List<CookingTip> tips;
  final math.Random _random;

  /// The intent model is parsed in a background isolate so opening the
  /// chat does not freeze the screen.
  static Future<RecipeGuide> load() async => RecipeGuide(
    classifier: await compute(
      IntentClassifier.parse,
      await rootBundle.loadString('assets/ai/intent_model.json'),
    ),
    substitutes: SubstituteEntry.parse(
      await rootBundle.loadString('assets/ai/substitutes.json'),
    ),
    tips: CookingTip.parse(await rootBundle.loadString('assets/ai/tips.json')),
  );

  /// Rebuilds what the chat remembers from saved questions and answers, so
  /// "yang lain dong" or "hari 3" still work after the app is opened again.
  /// Newer exchanges win.
  void restore(
    ChatMemory memory,
    List<ChatExchange> history,
    List<DocumentSnapshot<Map<String, dynamic>>> recipes,
  ) {
    final catalog = recipes.map(_Recipe.new).toList();
    for (final exchange in history.reversed) {
      final text = _Text(classifier.normalize(exchange.question));
      final followUp = text.tokens.length <= 4 && text.hasAny(_moreWords);
      if (memory.search == null && !followUp) {
        final intent = classifier.predict(exchange.question).intent;
        if (intent == 'cari_resep' || intent == 'pakai_kulkas') {
          memory.search = exchange.question;
        }
      }
      if (memory.plan.isEmpty && exchange.answer.startsWith('Menu ')) {
        memory.plan = _planIn(exchange.answer, catalog);
      }
      if (memory.shown.isEmpty) {
        memory.shown = [
          for (final recipe in _recipesIn(exchange.answer, catalog))
            recipe.doc.id,
        ];
      }
    }
  }

  /// Recipes named in an answer, in the order they appear. Longer names are
  /// found first, so "Nasi Goreng Telur" is not also read as a shorter name.
  List<_Recipe> _recipesIn(String answer, List<_Recipe> catalog) {
    final lower = answer.toLowerCase();
    final found = <(int, _Recipe)>[];
    final taken = <(int, int)>[];
    final byLength = [...catalog]
      ..sort((a, b) => b.name.length.compareTo(a.name.length));
    for (final recipe in byLength) {
      final name = recipe.name.toLowerCase();
      if (name.isEmpty) continue;
      for (
        var at = lower.indexOf(name);
        at >= 0;
        at = lower.indexOf(name, at + 1)
      ) {
        final end = at + name.length;
        if (taken.any((span) => at < span.$2 && end > span.$1)) continue;
        taken.add((at, end));
        found.add((at, recipe));
        break;
      }
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final entry in found) entry.$2];
  }

  /// The recipe ids per day of a meal plan answer.
  List<List<String>> _planIn(String answer, List<_Recipe> catalog) {
    final byName = {
      for (final recipe in catalog) recipe.name.toLowerCase(): recipe,
    };
    final days = <List<String>>[];
    for (final line in answer.split('\n')) {
      if (RegExp(r'^Hari \d+$').hasMatch(line.trim())) {
        days.add([]);
      } else if (days.isNotEmpty &&
          line.startsWith('   ') &&
          line.contains(': ')) {
        final name = line.split(': ')[1].split(' (').first.trim();
        final recipe = byName[name.toLowerCase()];
        if (recipe != null) days.last.add(recipe.doc.id);
      }
    }
    return [
      for (final day in days)
        if (day.isNotEmpty) day,
    ];
  }

  Future<AiReply> answer(
    String question, {
    required List<DocumentSnapshot<Map<String, dynamic>>> recipes,
    required Future<List<FridgeItem>> Function() fridge,
    MealPreference preference = MealPreference.none,
    ChatMemory? memory,
  }) async {
    memory ??= ChatMemory();
    final recent = memory.shown.toSet();
    final catalog = recipes.map(_Recipe.new).toList();
    for (final recipe in catalog) {
      recipe.order =
          _random.nextDouble() + (recent.contains(recipe.doc.id) ? 1 : 0);
    }
    var asked = question;
    var filter = preference;
    var text = _read(asked, catalog);
    var request = _Request.read(text, catalog, filter);
    // "yang lain dong" repeats the last recipe search. Recipes shown last
    // are ranked after the others, so the answer brings new ones.
    final previous = memory.search;
    if (previous != null &&
        text.tokens.length <= 4 &&
        text.hasAny(_moreWords) &&
        !request.hasCriteria) {
      asked = previous;
      filter = memory.searchPreference;
      text = _read(asked, catalog);
      request = _Request.read(text, catalog, filter);
    }
    final prediction = classifier.predict(asked);
    var intent = prediction.intent;
    if (!prediction.confident) {
      // Unsure about the intent, but the question names an ingredient,
      // a recipe or a filter: searching recipes is the safest answer.
      if (!request.hasCriteria && text.namedRecipes(catalog).isEmpty) {
        return const AiReply(_unclear);
      }
      intent = 'cari_resep';
    }
    intent = _route(intent, text, catalog);

    List<FridgeItem>? items;
    Future<List<FridgeItem>> stock() async => items ??= await fridge();
    // The fridge only adds hints to these answers, so they still work when
    // it cannot be loaded.
    Future<Set<String>?> stockIfAvailable() async {
      try {
        return _stockKeys(await stock());
      } catch (_) {
        return null;
      }
    }

    final AiReply reply;
    switch (intent) {
      case 'cari_resep' when request.fridge:
      case 'pakai_kulkas':
        reply = _fromFridge(request, catalog, await stock());
      case 'cari_resep':
        reply = _find(request, text, catalog, await stockIfAvailable());
      case 'info_resep':
        reply = _info(text, request, catalog);
      case 'substitusi_bahan':
        reply = _substitute(text, catalog, await stockIfAvailable());
      case 'daftar_belanja':
        reply = _shopping(
          text,
          request,
          catalog,
          await stockIfAvailable(),
          memory,
        );
      case 'rencana_menu':
        reply = _plan(text, request, catalog, await stockIfAvailable());
      case 'tips_masak':
        reply = _tips(text, request, catalog);
      case 'bantuan':
        reply = AiReply(text.hasAny(_thanks) ? _welcome : _help);
      default:
        reply = const AiReply(_outOfScope);
    }
    if (intent == 'cari_resep' || intent == 'pakai_kulkas') {
      memory
        ..search = asked
        ..searchPreference = filter;
    }
    if (reply.recipes.isNotEmpty) {
      memory.shown = [for (final card in reply.recipes) card.recipe.id];
    }
    if (reply.plan.isNotEmpty) memory.plan = reply.plan;
    return reply.text.length <= answerLimit
        ? reply
        : AiReply(
            reply.text.substring(0, answerLimit),
            recipes: reply.recipes,
            plan: reply.plan,
          );
  }

  /// The question as tokens, with small typos in ingredient and recipe
  /// words fixed, such as "ayamm" or "tempee". Words the intent model saw
  /// in training are kept, so a real word like "tahun" stays "tahun".
  _Text _read(String question, List<_Recipe> catalog) {
    final targets = _entityWords(catalog);
    return _Text([
      for (final word in classifier.normalize(question, keepNumbers: true))
        if (_Text._withoutNya(word) case final token)
          token.length < 4 ||
                  targets.contains(token) ||
                  _generalWords.contains(token) ||
                  classifier.knows(token) ||
                  int.tryParse(token) != null
              ? token
              : _closest(token, targets) ?? token,
    ]);
  }

  /// Corrects intents that the wording makes clear: a question about one
  /// named dish is about that recipe, a menu without days is a search, and
  /// "apa bedanya" or a tip word without a dish asks for cooking knowledge.
  String _route(String intent, _Text text, List<_Recipe> catalog) {
    final aboutDish =
        text.namedRecipes(catalog).isNotEmpty ||
        text.dishNamedRecipes(catalog).isNotEmpty;
    if ((intent == 'cari_resep' || intent == 'daftar_belanja') &&
        aboutDish &&
        !text.hasAny(_buyWords) &&
        text.hasAny(_detailWords)) {
      return 'info_resep';
    }
    if (intent == 'rencana_menu' && !text.hasAny(_planWords)) {
      return 'cari_resep';
    }
    if (const [
          'cari_resep',
          'info_resep',
          'substitusi_bahan',
        ].contains(intent) &&
        text.hasAny(_differenceWords)) {
      return 'tips_masak';
    }
    if (intent == 'info_resep' && !aboutDish && text.hasAny(_tipWords)) {
      return 'tips_masak';
    }
    return intent;
  }

  AiReply _find(
    _Request request,
    _Text text,
    List<_Recipe> catalog,
    Set<String>? stock,
  ) {
    if (catalog.isEmpty) return const AiReply('Katalog resep masih kosong.');
    final named = text.namedRecipes(catalog);
    if (named.isNotEmpty) {
      final fitting = named.where(request.fits).toList();
      if (fitting.isEmpty) return AiReply(request.nothingFound());
      return _list(
        'Ini resep yang paling cocok dengan yang kamu cari:',
        fitting.take(maxSuggestions).toList(),
        request,
        stock,
      );
    }
    if (request.ingredients.isEmpty && request.unknownIngredients.isNotEmpty) {
      return AiReply(
        'Belum ada resep dengan ${_join(request.unknownIngredients)} di katalog. '
        'Coba bahan lain, misalnya telur, tahu, atau ayam.',
      );
    }
    final fitting = catalog.where(request.fits).toList();
    final partly = text.partlyNamedRecipes(catalog);
    if (!request.hasCriteria && partly.isNotEmpty) {
      return _list(
        'Ini resep yang namanya mirip dengan yang kamu cari:',
        _rank(partly, request).take(maxSuggestions).toList(),
        request,
        stock,
      );
    }
    if (!request.hasCriteria && text.hasUnknownWords(catalog)) {
      return const AiReply(_notFound);
    }
    if (!request.hasCriteria) {
      fitting.sort((a, b) => a.order.compareTo(b.order));
      return _list(
        'Ini beberapa ide masakan. Sebutkan bahan, waktu, atau jenis makanan '
        'supaya hasilnya lebih pas.',
        fitting.take(maxSuggestions).toList(),
        request,
        stock,
      );
    }
    final all = fitting.where((r) => r.hasAll(request.ingredients)).toList();
    final missingDish = text.missingDish(catalog);
    if (all.isNotEmpty) {
      return _list(
        missingDish == null
            ? 'Ini resep untuk ${request.describe()}:'
            : 'Belum ada resep ${_capitalizeWords(missingDish)} di katalog. '
                  'Ini resep lain untuk ${request.describe()}:',
        _rank(all, request).take(maxSuggestions).toList(),
        request,
        stock,
      );
    }
    final some = request.ingredients.length < 2
        ? <_Recipe>[]
        : fitting.where((r) => r.countOf(request.ingredients) > 0).toList();
    if (some.isEmpty) return AiReply(request.nothingFound());
    return _list(
      'Belum ada resep yang memakai semua bahan itu sekaligus. '
      'Ini yang memakai sebagian:',
      _rank(some, request).take(maxSuggestions).toList(),
      request,
      stock,
    );
  }

  List<_Recipe> _rank(List<_Recipe> recipes, _Request request) =>
      recipes..sort((a, b) {
        final byMatch = b
            .countOf(request.ingredients)
            .compareTo(a.countOf(request.ingredients));
        return byMatch != 0 ? byMatch : a.order.compareTo(b.order);
      });

  AiReply _list(
    String intro,
    List<_Recipe> recipes,
    _Request request,
    Set<String>? stock,
  ) {
    final lines = [
      intro,
      for (final recipe in recipes)
        '• ${recipe.summary(request)}${_reason(recipe, recipes, request, stock)}',
      if (request.notes.isNotEmpty || request.servings != null) '',
      ...request.notes,
      if (request.servings != null) _servingsNote,
    ];
    return AiReply(
      lines.join('\n'),
      recipes: [for (final recipe in recipes) RecipeSuggestion(recipe.doc)],
    );
  }

  /// One short reason per suggestion, taken from the fridge, the question,
  /// or how the recipe compares with the other suggestions.
  String _reason(
    _Recipe recipe,
    List<_Recipe> shown,
    _Request request,
    Set<String>? stock,
  ) {
    String pick() {
      final have = [
        for (final name in recipe.ingredients)
          if (stock != null &&
              !_isStaple(name) &&
              !_aromatics.contains(ingredientKey(name)) &&
              stock.contains(ingredientKey(name)))
            _display(name),
      ];
      if (have.isNotEmpty) {
        return '${_join(have.take(2).toList())} sudah ada di kulkasmu';
      }
      final wanted = [
        for (final name in recipe.ingredients)
          if (request.ingredients.contains(_ingredient(name))) _display(name),
      ];
      if (wanted.isNotEmpty) return 'memakai ${_join(wanted.take(2).toList())}';
      if (shown.length > 1) {
        final fastest = shown.reduce(
          (a, b) => (b.minutes ?? 9999) < (a.minutes ?? 9999) ? b : a,
        );
        if (identical(fastest, recipe)) return 'paling cepat';
        final lightest = shown.reduce(
          (a, b) => (b.calories ?? 99999) < (a.calories ?? 99999) ? b : a,
        );
        if (identical(lightest, recipe)) return 'paling rendah kalori';
      }
      final main = recipe.ingredients.where((name) => !_isStaple(name)).length;
      if (main <= 4) return 'cuma $main bahan utama';
      for (final tag in ['vegetarian', 'bekal', 'ramah-anak', 'hemat']) {
        if (recipe.tags.contains(tag)) return _tagNames[tag]!;
      }
      final category = _categoryNames[recipe.category.toLowerCase()];
      return category == null ? '' : 'cocok untuk $category';
    }

    final reason = pick();
    return reason.isEmpty ? '' : ': $reason';
  }

  SubstituteOption? _swapFor(String ingredient, Set<String> stock) =>
      _swapIn(substitutes, ingredient, stock);

  String _swapLine(String missing, SubstituteOption option) =>
      '   Kurang ${_display(missing)}, tapi kamu punya '
      '${_join(option.uses)}: ${option.text.toLowerCase()}.';

  AiReply _fromFridge(
    _Request request,
    List<_Recipe> catalog,
    List<FridgeItem> fridge,
  ) {
    if (!fridge.any((item) => item.inStock)) {
      return const AiReply(
        'Kulkasmu masih kosong atau stoknya habis. Tambahkan bahan di menu '
        'Fridge dulu, lalu tanya lagi.',
      );
    }
    final ranked = _rankFridge(
      [
        for (final recipe in catalog)
          if (request.fits(recipe) && recipe.hasAll(request.ingredients))
            recipe,
      ],
      fridge,
      substitutes,
    );
    final filters = request.describe();
    final suffix = filters.isEmpty ? '' : ' ($filters)';
    if (ranked.isEmpty) {
      return AiReply(
        'Belum ada resep yang cocok dengan isi kulkasmu$suffix. '
        'Coba tambah bahan lain di menu Fridge.',
      );
    }
    final top = ranked.take(maxSuggestions).toList();
    final ready = top.where((entry) => entry.ready).toList();
    final later = top.where((entry) => !entry.ready).toList();
    var number = 0;
    final explained = <String>{};
    List<String> describe(_FridgeMatch entry) {
      number++;
      final total = entry.match.present.length + entry.match.missing.length;
      return [
        entry.ready
            ? '$number. ${entry.recipe.name}: '
                  '${entry.match.missing.isEmpty ? 'semua bahan utama sudah ada' : '${entry.match.present.length} dari $total bahan utama sudah ada'}.'
            : '$number. ${entry.recipe.name}: tinggal beli '
                  '${_join([for (final name in entry.unsolved) _display(name)])}.',
        for (final swap in entry.swaps.entries)
          explained.add(ingredientKey(swap.key))
              ? _swapLine(swap.key, swap.value)
              : '   Kurang ${_display(swap.key)}: pakai pengganti yang sama.',
      ];
    }

    final lines = [
      ready.isNotEmpty
          ? 'Ada ${ready.length} resep yang bisa kamu masak sekarang juga$suffix:'
          : 'Belum ada resep yang semua bahannya ada di kulkasmu$suffix. '
                'Ini yang paling dekat:',
      for (final entry in ready) ...describe(entry),
      if (ready.isNotEmpty && later.isNotEmpty) ...[
        '',
        'Kalau mau belanja sedikit:',
      ],
      for (final entry in later) ...describe(entry),
      '',
      'Cek jumlah bahannya dulu sebelum memasak.',
      ...request.notes,
    ];
    return AiReply(
      lines.join('\n'),
      recipes: [
        for (final entry in top)
          RecipeSuggestion(
            entry.recipe.doc,
            available: entry.match.present,
            missing: entry.match.missing,
          ),
      ],
    );
  }

  AiReply _info(_Text text, _Request request, List<_Recipe> catalog) {
    var named = text.namedRecipes(catalog);
    if (named.isEmpty) named = text.dishNamedRecipes(catalog);
    if (named.isEmpty && text.hasUnknownWords(catalog)) {
      return const AiReply(_notInCatalog);
    }
    if (named.isEmpty) {
      return const AiReply(
        'Resep mana yang kamu maksud? Sebutkan namanya, misalnya '
        '"Tempe Orek berapa kalori?".',
      );
    }
    if (named.length > 1) {
      final options = named.take(maxSuggestions).toList();
      return AiReply(
        'Ada beberapa resep yang mirip: ${_join([for (final r in options) r.name])}. '
        'Sebutkan nama lengkapnya supaya aku bisa jawab dengan tepat.',
        recipes: [for (final r in options) RecipeSuggestion(r.doc)],
      );
    }
    final recipe = named.single;
    var calories = text.hasAny(_calorieWords);
    var time = text.hasAny(_timeWords);
    final steps = text.hasAny(_stepWords);
    var ingredients = text.hasAny(_ingredientWords);
    final servings = request.servings;
    if (servings != null) ingredients = true;
    if (!(calories || time || steps || ingredients)) {
      calories = time = ingredients = true;
    }
    final lines = <String>[
      '${recipe.name}:',
      if (calories)
        recipe.calories == null
            ? '• Kalori: belum ada datanya.'
            : '• Kalori: sekitar ${recipe.calories} kkal per porsi.',
      if (time)
        recipe.minutes == null
            ? '• Waktu masak: belum ada datanya.'
            : '• Waktu masak: ${recipe.minutes} menit.',
      if (ingredients)
        servings != null && servings > 1
            ? '• Bahan untuk $servings porsi: '
                  '${recipe.ingredientList(servings)}.'
            : '• Bahan per porsi: ${recipe.ingredientList(1)}.',
      if (steps) ...[
        'Langkah:',
        for (var i = 0; i < recipe.steps.length; i++)
          '${i + 1}. ${recipe.steps[i]}',
        if (recipe.steps.isEmpty) 'Belum ada langkah untuk resep ini.',
      ],
      if (servings != null) ...['', _servingsNote],
    ];
    return AiReply(lines.join('\n'), recipes: [RecipeSuggestion(recipe.doc)]);
  }

  /// A cooking tip from the tips list, or an honest answer when there is no
  /// tip for the question. Both point to recipes with the dish or
  /// ingredient the question is about.
  AiReply _tips(_Text text, _Request request, List<_Recipe> catalog) {
    CookingTip? tip;
    var tipLength = 0;
    for (final entry in tips) {
      for (final words in entry.words) {
        final phrase = classifier.normalize(words).join(' ');
        if (phrase.length > tipLength && text.has(phrase)) {
          tip = entry;
          tipLength = phrase.length;
        }
      }
    }
    var related = text.namedRecipes(catalog);
    if (related.isEmpty) related = text.dishNamedRecipes(catalog);
    if (related.isEmpty) {
      related = _rank([
        for (final recipe in catalog)
          if (request.ingredients.any(
            (key) =>
                recipe.nameForms.contains(key) ||
                recipe.nameForms.contains(_form(key.split(' ').first)),
          ))
            recipe,
      ], request);
    }
    final shown = related.take(maxSuggestions).toList();
    final topics = [
      for (final entry in tips.take(6)) entry.topic.toLowerCase(),
    ];
    return AiReply(
      [
        if (tip != null) ...['${tip.topic}:', tip.text, ''],
        if (tip == null && topics.isNotEmpty)
          'Aku belum punya tips untuk itu. Tips yang ada antara lain: '
              '${_join(topics)}.',
        if (tip == null && topics.isEmpty)
          'Aku belum bisa menjawab tips memasak umum, seperti cara merebus, '
              'menggoreng, atau menyimpan bahan.',
        if (shown.isNotEmpty)
          'Langkah memasak ${_join([for (final r in shown) r.name])} '
              'bisa kamu lihat di halaman resepnya.',
        if (tip == null)
          'Yang bisa aku bantu: mencari resep, info resep, bahan pengganti, '
              'daftar belanja, dan rencana menu.',
      ].join('\n').trim(),
      recipes: [for (final r in shown) RecipeSuggestion(r.doc)],
    );
  }

  AiReply _substitute(_Text text, List<_Recipe> catalog, Set<String>? stock) {
    SubstituteEntry? found;
    var foundAt = -1, foundLength = 0;
    for (final entry in substitutes) {
      for (final name in entry.names) {
        final phrase = classifier.normalize(name).join(' ');
        final at = text.indexOf(phrase);
        if (at < 0) continue;
        if (foundAt < 0 ||
            at < foundAt ||
            (at == foundAt && phrase.length > foundLength)) {
          found = entry;
          foundAt = at;
          foundLength = phrase.length;
        }
      }
    }
    if (found != null) {
      final known = stock != null && stock.isNotEmpty;
      final usable = [
        for (final option in found.options)
          stock != null && stock.isNotEmpty && _canUse(option, stock),
      ];
      return AiReply(
        [
          'Pengganti ${found.label.toLowerCase()}:',
          for (var i = 0; i < found.options.length; i++)
            '• ${found.options[i].text}${usable[i] ? ' (ada di kulkasmu)' : ''}',
          if (found.note.isNotEmpty) found.note,
          if (known && !usable.contains(true)) 'Kamu belum punya bahan penggantinya di kulkas, jadi perlu beli salah satunya.',
          'Rasa dan teksturnya bisa sedikit berbeda, jadi tambahkan sedikit demi sedikit.',
        ].join('\n'),
      );
    }
    final known = _join([for (final e in substitutes) e.label.toLowerCase()]);
    final mentioned = _Request.mentions(text, catalog).$1.values.toList();
    return AiReply(
      mentioned.isEmpty
          ? 'Bahan apa yang mau diganti? Contoh: "santan bisa diganti apa?". '
                'Aku punya daftar pengganti untuk: $known.'
          : 'Aku belum punya data pengganti untuk ${_join(mentioned)}. '
                'Yang tersedia: $known.',
    );
  }

  /// Ingredients to buy for [recipes], grouped by ingredient with the grams
  /// added up. Pantry staples and ingredients in the fridge are left out.
  ({List<String> lines, List<String> have}) _toBuy(
    List<_Recipe> recipes,
    Set<String>? stock, {
    bool withSwaps = true,
    int servings = 1,
  }) {
    final rows = <String, ({String name, List<num> grams})>{};
    final have = <String>{};
    for (final recipe in recipes) {
      for (var i = 0; i < recipe.ingredients.length; i++) {
        final name = recipe.ingredients[i];
        if (_isStaple(name)) continue;
        final key = ingredientKey(name);
        if (stock != null && stock.contains(key)) {
          have.add(_display(name));
          continue;
        }
        final row = rows.putIfAbsent(key, () => (name: name, grams: <num>[]));
        final amount = i < recipe.amounts.length ? recipe.amounts[i] : null;
        if (amount != null) row.grams.add(amount * servings);
      }
    }
    String grams(num value) => '${amountText(value.toDouble())} g';
    return (
      lines: [
        for (final row in rows.values)
          [
            '• ${_capitalize(_display(row.name))}',
            if (row.grams.isNotEmpty)
              ': ${grams(row.grams.reduce((a, b) => a + b))}',
            if (row.grams.length > 1) ' (${row.grams.map(grams).join(' + ')})',
            if (withSwaps && stock != null)
              if (_swapFor(row.name, stock) case final option?)
                ' (bisa diganti ${_join(option.uses)} dari kulkasmu)',
          ].join(),
      ],
      have: have.toList(),
    );
  }

  /// Recipes a shopping question points at: names in the question, a day of
  /// the last meal plan, a numbered suggestion, or the last suggestions.
  List<_Recipe> _shoppingTargets(
    _Text text,
    List<_Recipe> catalog,
    ChatMemory memory,
  ) {
    final named = text.mentionedRecipes(catalog);
    if (named.isNotEmpty) return named;
    final dishes = text.dishNamedRecipes(catalog);
    if (dishes.isNotEmpty && dishes.length <= maxSuggestions) return dishes;
    final byId = {for (final recipe in catalog) recipe.doc.id: recipe};
    List<_Recipe> pick(Iterable<String> ids) => [
      for (final id in ids) ?byId[id],
    ];
    final day = _numberAfter(text, ['hari', 'hari ke', 'day']);
    if (day != null && day >= 1 && day <= memory.plan.length) {
      return pick(memory.plan[day - 1]);
    }
    final position = _numberAfter(text, [
      'nomor',
      'no',
      'yang ke',
      'ke',
      'yang',
    ]);
    if (position != null && position >= 1 && position <= memory.shown.length) {
      return pick([memory.shown[position - 1]]);
    }
    if (memory.plan.isNotEmpty &&
        text.hasAny(['menu', 'rencana', 'plan', 'seminggu', 'meal plan'])) {
      return pick(memory.plan.expand((ids) => ids));
    }
    // A question that names a dish outside the catalog is not about the
    // recipes shown before.
    return text.hasUnknownWords(catalog) ? [] : pick(memory.shown);
  }

  AiReply _shopping(
    _Text text,
    _Request request,
    List<_Recipe> catalog,
    Set<String>? stock,
    ChatMemory memory,
  ) {
    final targets = _shoppingTargets(text, catalog, memory);
    if (targets.isEmpty && text.hasUnknownWords(catalog)) {
      return const AiReply(_notInCatalog);
    }
    if (targets.isEmpty) {
      return const AiReply(
        'Resep mana yang mau dibelanjakan? Sebutkan namanya, misalnya '
        '"mau masak Tempe Orek, belanja apa aja?", atau minta rencana menu dulu.',
      );
    }
    final names = _join([for (final recipe in targets) recipe.name]);
    final servings = request.servings ?? 1;
    final list = _toBuy(targets, stock, servings: servings);
    final lines = [
      if (list.lines.isEmpty)
        'Semua bahan utama untuk $names sudah ada di kulkasmu. Selamat memasak!'
      else ...[
        'Daftar belanja untuk $names:',
        ...list.lines,
      ],
      if (list.have.isNotEmpty) ...[
        '',
        'Sudah ada di kulkas: ${_join(list.have)}.',
      ],
      '',
      if (stock == null)
        'Isi kulkas tidak bisa dimuat, jadi semua bahan dicantumkan.',
      'Takaran untuk $servings porsi per resep. Aku hanya mencocokkan jenis '
          'bahan, jadi cek juga jumlah stokmu.',
    ];
    return AiReply(
      lines.join('\n'),
      recipes: [
        for (final recipe in targets.take(9)) RecipeSuggestion(recipe.doc),
      ],
    );
  }

  AiReply _plan(
    _Text text,
    _Request request,
    List<_Recipe> catalog,
    Set<String>? stock,
  ) {
    final days =
        (_numberBefore(text, ['hari', 'day', 'days']) ??
                (text.hasAny(_weekWords)
                    ? 7
                    : text.hasAny(['hari ini', 'besok', 'today', 'tomorrow'])
                    ? 1
                    : 3))
            .clamp(1, 7);
    final available = {
      for (final recipe in catalog) recipe.category.toLowerCase(),
    };
    final wanted = request.category != null
        ? [request.category!]
        : ['breakfast', 'lunch', 'dinner'];
    final slots = wanted.where(available.contains).toList();
    final notes = [
      for (final slot in wanted)
        if (!available.contains(slot))
          '${_slotNames[slot]} belum ada karena katalog belum punya resep ${_categoryNames[slot]}.',
    ];
    if (slots.isEmpty) return AiReply(notes.join('\n'));

    final have = {...?stock};
    final planned = <String>{};
    final used = <String>{};
    final short = <String>{};
    final plan = <List<(String, _Recipe)>>[];
    for (var day = 0; day < days; day++) {
      final mains = <String>{};
      final meals = <(String, _Recipe)>[];
      for (final slot in slots) {
        _Recipe? best;
        var bestScore = -2.0;
        for (final recipe in catalog) {
          if (recipe.category.toLowerCase() != slot ||
              used.contains(recipe.doc.id) ||
              !request.fits(recipe, checkCategory: false)) {
            continue;
          }
          final keys = recipe.mainKeys;
          final covered = keys
              .where((key) => have.contains(key) || planned.contains(key))
              .length;
          var score = keys.isEmpty ? 0.0 : covered / keys.length;
          if (recipe.leads.any(mains.contains)) score -= 1;
          if (score > bestScore ||
              (score == bestScore && recipe.order < best!.order)) {
            best = recipe;
            bestScore = score;
          }
        }
        if (best == null) {
          short.add(slot);
          continue;
        }
        used.add(best.doc.id);
        planned.addAll(best.mainKeys);
        mains.addAll(best.leads);
        meals.add((slot, best));
      }
      if (meals.isNotEmpty) plan.add(meals);
    }
    if (plan.isEmpty) return AiReply(request.nothingFound());

    final recipes = [
      for (final day in plan)
        for (final meal in day) meal.$2,
    ];
    final filters = request.describe();
    String status(_Recipe recipe) {
      if (stock == null) return '';
      final missing = [
        for (final name in recipe.ingredients)
          if (!_isStaple(name) && !stock.contains(ingredientKey(name)))
            _display(name),
      ];
      if (missing.isEmpty) return ' (semua bahan ada)';
      final shown = missing.take(3).toList();
      return ' (beli ${_join(shown)}${missing.length > 3 ? ', dll.' : ''})';
    }

    final list = _toBuy(recipes, stock);
    final repeated = <String, int>{};
    for (final recipe in recipes) {
      for (final key in recipe.mainKeys) {
        if (have.contains(key)) repeated[key] = (repeated[key] ?? 0) + 1;
      }
    }
    final lines = [
      'Menu ${plan.length} hari${stock != null && stock.isNotEmpty ? ' dari isi kulkasmu' : ''}'
          '${filters.isEmpty ? '' : ' ($filters)'}:',
      for (var day = 0; day < plan.length; day++) ...[
        '',
        'Hari ${day + 1}',
        for (final (slot, recipe) in plan[day])
          '   ${_slotNames[slot]}: ${recipe.name}${status(recipe)}',
      ],
      '',
      if (list.lines.isEmpty)
        'Semua bahan utama sudah ada di kulkasmu.'
      else ...[
        'Belanja sekali untuk ${plan.length} hari:',
        ...list.lines,
      ],
      for (final slot in short)
        'Resep ${_categoryNames[slot]} di katalog tidak cukup untuk ${plan.length} hari tanpa mengulang.',
      ...notes,
      ...request.notes,
      if (repeated.values.any((times) => times > 1)) 'Beberapa bahan dari kulkas dipakai lebih dari sekali, jadi cek jumlahnya.',
    ];
    return AiReply(
      lines.join('\n'),
      recipes: [
        for (final recipe in recipes.take(9)) RecipeSuggestion(recipe.doc),
      ],
      plan: [
        for (final day in plan) [for (final meal in day) meal.$2.doc.id],
      ],
    );
  }
}

const _numberWords = {
  'satu': 1,
  'dua': 2,
  'tiga': 3,
  'empat': 4,
  'lima': 5,
  'enam': 6,
  'tujuh': 7,
  'pertama': 1,
  'kedua': 2,
  'ketiga': 3,
  'keempat': 4,
  'kelima': 5,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'first': 1,
  'second': 2,
  'third': 3,
};

int? _number(String word) => int.tryParse(word) ?? _numberWords[word];

/// The number right after one of [words], as in "hari 3" or "nomor dua".
int? _numberAfter(_Text text, List<String> words) {
  for (final word in words) {
    final match = RegExp(' $word ([a-z0-9]+) ').firstMatch(text.padded);
    final value = match == null ? null : _number(match.group(1)!);
    if (value != null) return value;
  }
  return null;
}

/// The number right before one of [words], as in "3 hari".
int? _numberBefore(_Text text, List<String> words) {
  for (final word in words) {
    final match = RegExp(' ([a-z0-9]+) $word ').firstMatch(text.padded);
    final value = match == null ? null : _number(match.group(1)!);
    if (value != null) return value;
  }
  return null;
}

/// Everyday words of a recipe request that carry no ingredient or recipe.
const _generalWords = {
  'yang',
  'ada',
  'apa',
  'dong',
  'aku',
  'saya',
  'kamu',
  'kita',
  'mau',
  'ingin',
  'bisa',
  'boleh',
  'minta',
  'tolong',
  'kasih',
  'cari',
  'cariin',
  'buat',
  'untuk',
  'dengan',
  'pakai',
  'sama',
  'dan',
  'atau',
  'tidak',
  'saja',
  'lagi',
  'juga',
  'hari',
  'ini',
  'itu',
  'besok',
  'nanti',
  'sekarang',
  'pagi',
  'siang',
  'sore',
  'malam',
  'makan',
  'makanan',
  'masak',
  'masakan',
  'memasak',
  'resep',
  'menu',
  'ide',
  'saran',
  'rekomendasi',
  'enak',
  'gampang',
  'mudah',
  'praktis',
  'bingung',
  'kira',
  'sesuatu',
  'yuk',
  'bagaimana',
  'coba',
  'dulu',
  'punya',
  'bahan',
  'orang',
  'porsi',
  'sahur',
  'harus',
  'sebaiknya',
  'kalau',
  'jadi',
  'what',
  'should',
  'can',
  'could',
  'cook',
  'cooking',
  'make',
  'recipe',
  'recipes',
  'meal',
  'meals',
  'idea',
  'ideas',
  'suggest',
  'give',
  'some',
  'something',
  'please',
  'today',
  'tonight',
  'tomorrow',
  'for',
  'with',
  'the',
  'and',
  'have',
  'want',
  'eat',
  'food',
  'dish',
  'any',
  'good',
  'easy',
  'you',
};

/// Words that never identify a recipe on their own.
const _commonWords = {
  'resep',
  'masak',
  'masakan',
  'menu',
  'bikin',
  'buat',
  'membuat',
  'mau',
  'ingin',
  'tolong',
  'kasih',
  'cari',
  'cariin',
  'yang',
  'untuk',
  'dengan',
  'pakai',
  'bisa',
  'apa',
  'saja',
  'enak',
  'gampang',
  'mudah',
  'cara',
  'bagaimana',
  'berapa',
  'kalori',
  'lama',
  'menit',
  'bahan',
  'langkah',
  'recipe',
  'recipes',
  'cook',
  'make',
  'with',
  'what',
  'show',
  'please',
  'goreng',
  'tumis',
  'kuah',
  'bakar',
  'sayur',
  'manis',
  'pedas',
};

const _moreWords = [
  'yang lain',
  'lainnya',
  'lain',
  'resep lain',
  'opsi lain',
  'ada lagi',
  'other',
  'more',
  'another',
  'something else',
];
const _weekWords = [
  'seminggu',
  'sepekan',
  'mingguan',
  'minggu ini',
  'minggu depan',
  'week',
  'weekly',
];
const _slotNames = {
  'breakfast': 'Sarapan',
  'lunch': 'Siang',
  'dinner': 'Malam',
  'snack': 'Camilan',
  'dessert': 'Pencuci mulut',
};

String _capitalizeWords(String text) =>
    text.split(' ').map(_capitalize).join(' ');

String _join(List<String> items) => items.length < 2
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} dan ${items.last}';

const _unclear =
    'Aku belum yakin maksudmu. Coba tanya seperti "masak apa pakai telur?", '
    '"santan bisa diganti apa?", atau "isi kulkasku bisa jadi apa?".';
const _notFound =
    'Aku belum menemukan bahan atau nama resep di pertanyaanmu. '
    'Coba sebut bahannya, misalnya "resep pakai ayam".';
const _outOfScope =
    'Maaf, aku hanya bisa bantu soal resep di QuickRecipe: mencari resep, '
    'memakai isi kulkas, info resep, dan bahan pengganti.';
const _welcome = 'Sama-sama! Selamat memasak.';
const _help =
    'Halo! Aku bisa bantu:\n'
    '• Cari resep dari bahan, waktu, atau jenis makanan. Contoh: "masak apa pakai telur?"\n'
    '• Cari resep dari isi kulkasmu. Contoh: "isi kulkasku bisa jadi apa?"\n'
    '• Info resep: kalori, waktu, bahan, dan langkah. Contoh: "tempe orek berapa kalori?"\n'
    '• Bahan pengganti. Contoh: "santan bisa diganti apa?"\n'
    '• Daftar belanja. Contoh: "mau masak tempe orek, belanja apa aja?"\n'
    '• Rencana menu beberapa hari. Contoh: "buatin menu 3 hari dari isi kulkas"\n'
    '• Tips dasar memasak. Contoh: "berapa lama merebus telur?"\n'
    'Kamu juga bisa minta resep vegetarian, tidak pedas, hemat, untuk bekal, '
    'ramah anak, atau tanpa bahan tertentu, misalnya "resep tanpa telur".\n'
    'Menu Meal preference di bawah bisa dipakai sebagai filter yang terus aktif.';

const _notInCatalog =
    'Resep itu belum ada di katalog QuickRecipe. Coba tanya resep lain, '
    'misalnya "bahan rendang apa aja?".';
const _servingsNote =
    'Takaran resep ditulis untuk 1 porsi. Atur jumlah porsi di halaman '
    'resep, takaran bahannya ikut menyesuaikan.';

/// Words that ask about one recipe: its calories, time, ingredients or steps.
const _detailWords = [
  ..._calorieWords,
  'berapa lama',
  'berapa menit',
  'bahan',
  'bumbu',
  'komposisi',
  'takaran',
  'cara',
  'langkah',
  'urutan',
  'porsi',
  'ingredients',
  'steps',
  'how long',
  'how to',
];
const _buyWords = [
  'beli',
  'dibeli',
  'belanja',
  'belanjaan',
  'keranjang',
  'pasar',
  'buy',
  'shopping',
  'grocery',
];

/// Words that make a menu question a plan over days.
const _planWords = [
  ..._weekWords,
  'hari',
  'harian',
  'minggu',
  'pekan',
  'jadwal',
  'rencana',
  'rotasi',
  'senin',
  'plan',
  'meal prep',
  'day',
  'days',
  'schedule',
];

/// Words of a cooking-tip question that is not about one dish.
const _tipWords = [
  'tips',
  'trik',
  'suhu',
  'api',
  'biar',
  'supaya',
  'agar',
  'awet',
  'empuk',
  'renyah',
  'simpan',
  'menyimpan',
];
const _differenceWords = [
  'beda',
  'bedanya',
  'perbedaan',
  'membedakan',
  'difference',
];

/// Cooking methods and dish words that, next to an ingredient, name a
/// dish, as in "ayam goreng".
const _methodWords = {
  'goreng',
  'bakar',
  'rebus',
  'kukus',
  'panggang',
  'tumis',
  'balado',
  'geprek',
  'penyet',
  'crispy',
  'rica',
  'kari',
  'kare',
  'opor',
  'semur',
  'pepes',
  'sup',
  'sop',
  'soto',
  'kecap',
  'saus',
  'teriyaki',
  'katsu',
};

const _thanks = ['makasih', 'terima kasih', 'thanks', 'thank you', 'thx'];
const _calorieWords = [
  'kalori',
  'kalorinya',
  'kkal',
  'kcal',
  'calorie',
  'calories',
  'cal',
];
const _timeWords = [
  'berapa lama',
  'lama',
  'menit',
  'waktu',
  'how long',
  'minutes',
  'time',
];
const _stepWords = [
  'cara',
  'langkah',
  'step',
  'steps',
  'urutan',
  'how to',
  'how do i make',
  'bagaimana',
  'make',
];
const _ingredientWords = [
  'bahan',
  'bahannya',
  'bumbu',
  'ingredients',
  'ingredient',
  'need',
];
const _quickWords = [
  'cepat',
  'kilat',
  'sebentar',
  'singkat',
  'buru buru',
  'instan',
  'quick',
  'fast',
];
const _fewWords = [
  'bahan sedikit',
  'sedikit bahan',
  'bahannya sedikit',
  'minim bahan',
  'simple',
  'simpel',
  'sederhana',
  'tidak ribet',
  'few ingredients',
];
const _lowCalorieWords = [
  'rendah kalori',
  'diet',
  'ringan',
  'tidak gendut',
  'low calorie',
  'low cal',
  'light',
];
const _categoryWords = {
  'sarapan': 'breakfast',
  'makan pagi': 'breakfast',
  'breakfast': 'breakfast',
  'makan siang': 'lunch',
  'lunch': 'lunch',
  'makan malam': 'dinner',
  'malam ini': 'dinner',
  'dinner': 'dinner',
  'tonight': 'dinner',
  'camilan': 'snack',
  'ngemil': 'snack',
  'snack': 'snack',
  'snacks': 'snack',
  'dessert': 'dessert',
  'buka puasa': 'dessert',
  'takjil': 'dessert',
  'kue': 'dessert',
  'cake': 'dessert',
  'pencuci mulut': 'dessert',
  'makanan penutup': 'dessert',
  'manis': 'dessert',
  'sweet': 'dessert',
};
const _categoryNames = {
  'breakfast': 'sarapan',
  'lunch': 'makan siang',
  'dinner': 'makan malam',
  'snack': 'camilan',
  'dessert': 'pencuci mulut',
};

/// Indonesian and English words for ingredients, so questions match recipes
/// written in either language. Names from the catalog are added at runtime.
const _ingredientTerms = [
  'telur',
  'telur ayam',
  'ayam',
  'daging ayam',
  'tahu',
  'tempe',
  'nasi',
  'nasi putih',
  'beras',
  'mie',
  'mi',
  'bakmi',
  'bayam',
  'kangkung',
  'wortel',
  'tomat',
  'kentang',
  'jagung',
  'kol',
  'kubis',
  'susu',
  'pisang',
  'tepung',
  'tepung terigu',
  'roti',
  'mentega',
  'gula',
  'minyak',
  'minyak goreng',
  'kecap asin',
  'kecap manis',
  'bawang putih',
  'bawang merah',
  'bawang bombay',
  'cabai',
  'cabai merah',
  'garam',
  'merica',
  'lada',
  'keju',
  'santan',
  'egg',
  'eggs',
  'chicken',
  'tofu',
  'tempeh',
  'rice',
  'cooked rice',
  'noodles',
  'noodle',
  'spinach',
  'carrot',
  'carrots',
  'tomato',
  'tomatoes',
  'potato',
  'potatoes',
  'corn',
  'sweet corn',
  'cabbage',
  'milk',
  'banana',
  'bananas',
  'flour',
  'bread',
  'butter',
  'sugar',
  'cooking oil',
  'soy sauce',
  'sweet soy sauce',
  'garlic',
  'shallot',
  'onion',
  'onions',
  'chili',
  'salt',
  'pepper',
  'cheese',
  'coconut milk',
];

/// Extra aliases on top of [ingredientKey] so both languages share one key.
const _sameIngredient = {
  'sweet corn': 'corn',
  'rice': 'cooked rice',
  'nasi putih': 'cooked rice',
  'telur ayam': 'egg',
  'daging ayam': 'chicken',
  'bawang merah': 'shallot',
  'bawang bombay': 'onion',
  'onions': 'onion',
  'cabai': 'chili',
  'cabai merah': 'chili',
  'garam': 'salt',
  'merica': 'pepper',
  'lada': 'pepper',
  'kubis': 'cabbage',
  'noodle': 'noodles',
  'bakmi': 'noodles',
  'potatoes': 'potato',
  'tomatoes': 'tomato',
  'carrots': 'carrot',
  'bananas': 'banana',
  'tepung terigu': 'flour',
  'minyak goreng': 'cooking oil',
  'keju': 'cheese',
  'santan': 'coconut milk',
};
const _ignoredIngredients = {'water'};

/// Indonesian names used when an answer repeats an ingredient the user asked
/// for, so "eggs" is answered as "telur".
const _indonesianNames = {
  'egg': 'telur',
  'chicken': 'ayam',
  'tofu': 'tahu',
  'tempeh': 'tempe',
  'cooked rice': 'nasi',
  'rice': 'beras',
  'noodles': 'mie',
  'spinach': 'bayam',
  'carrot': 'wortel',
  'tomato': 'tomat',
  'potato': 'kentang',
  'corn': 'jagung',
  'cabbage': 'kol',
  'milk': 'susu',
  'banana': 'pisang',
  'flour': 'tepung',
  'bread': 'roti',
  'butter': 'mentega',
  'sugar': 'gula',
  'cooking oil': 'minyak',
  'soy sauce': 'kecap asin',
  'sweet soy sauce': 'kecap manis',
  'garlic': 'bawang putih',
  'shallot': 'bawang merah',
  'onion': 'bawang bombay',
  'chili': 'cabai',
  'salt': 'garam',
  'pepper': 'merica',
  'cheese': 'keju',
  'coconut milk': 'santan',
};

/// Words that ask for a recipe tag. Checked in order, and a matched phrase is
/// removed so "anak kos" is not also read as "anak".
const _tagWords = [
  ('anak kos', 'hemat'),
  ('akhir bulan', 'hemat'),
  ('ramah anak', 'ramah-anak'),
  ('kid friendly', 'ramah-anak'),
  ('anak', 'ramah-anak'),
  ('balita', 'ramah-anak'),
  ('kids', 'ramah-anak'),
  ('vegetarian', 'vegetarian'),
  ('vegan', 'vegetarian'),
  ('tanpa daging', 'vegetarian'),
  ('meatless', 'vegetarian'),
  ('hemat', 'hemat'),
  ('murah', 'hemat'),
  ('irit', 'hemat'),
  ('budget', 'hemat'),
  ('cheap', 'hemat'),
  ('bekal', 'bekal'),
  ('lunchbox', 'bekal'),
  ('pack for lunch', 'bekal'),
  ('pedas', 'pedas'),
  ('pedes', 'pedas'),
  ('spicy', 'pedas'),
];
const _notSpicyWords = [
  'tidak pedas',
  'tanpa pedas',
  'not spicy',
  'no spicy',
  'non spicy',
  'mild',
];
const _tagNames = {
  'vegetarian': 'vegetarian',
  'pedas': 'pedas',
  'hemat': 'hemat',
  'bekal': 'cocok untuk bekal',
  'ramah-anak': 'ramah anak',
};

/// Words for each allergen, read after "tanpa", "alergi", "bebas", "no" or
/// "without", or before "free".
const _allergenWords = {
  'telur': 'telur',
  'egg': 'telur',
  'eggs': 'telur',
  'susu': 'susu',
  'milk': 'susu',
  'dairy': 'susu',
  'keju': 'susu',
  'kacang': 'kacang',
  'kacang tanah': 'kacang',
  'peanut': 'kacang',
  'peanuts': 'kacang',
  'nuts': 'kacang',
  'seafood': 'seafood',
  'udang': 'seafood',
  'ikan': 'seafood',
  'cumi': 'seafood',
  'shrimp': 'seafood',
  'prawn': 'seafood',
  'fish': 'seafood',
  'gluten': 'gluten',
  'terigu': 'gluten',
  'tepung terigu': 'gluten',
  'wheat': 'gluten',
};
const _allergenIngredients = {
  'telur': {'egg'},
  'susu': {'milk', 'cheese', 'butter'},
  'kacang': <String>{},
  'seafood': <String>{},
  'gluten': {'flour', 'bread', 'noodles'},
};
const _negations = ['tanpa', 'alergi', 'bebas', 'no', 'without', 'tidak pakai'];

/// Words before an ingredient the user does not want, as in "tidak pakai
/// minyak". Slang such as "ga pake" is normalised to "tidak pakai".
const _ingredientNegations = [
  ..._negations,
  'tidak mau',
  'tidak suka',
  'kecuali',
  'except',
];

/// Phrases where an ingredient word means something else ("tidak tahu" is
/// "don't know", not tofu).
const _notIngredients = ['tidak tahu', 'belum tahu', 'mau tahu', 'ingin tahu'];

String _ingredient(String name) {
  final key = ingredientKey(name);
  return _sameIngredient[key] ?? key;
}

/// Comparable form of a word in a recipe name: Indonesian and English
/// ingredient words share one form and simple English plurals are dropped.
String _form(String word) {
  final key = _ingredient(_nameAliases[word] ?? word);
  return key.length > 3 && key.endsWith('s') && !key.endsWith('ss')
      ? key.substring(0, key.length - 1)
      : key;
}

/// Spellings of the same word in recipe names.
const _nameAliases = {'sop': 'sup', 'soup': 'sup'};

/// Every ingredient phrase the guide can recognise: the fixed terms and
/// the ingredient names in the catalog.
List<String> _terms(List<_Recipe> catalog) =>
    <String>{
          ..._ingredientTerms,
          for (final recipe in catalog)
            for (final name in recipe.ingredients) _words(name).join(' '),
        }
        .where(
          (term) =>
              term.isNotEmpty &&
              !_ignoredIngredients.contains(_ingredient(term)),
        )
        .toList()
      ..sort((a, b) {
        final byWords = b.split(' ').length.compareTo(a.split(' ').length);
        return byWords != 0 ? byWords : b.length.compareTo(a.length);
      });

/// Forms of ingredient words, such as "ayam", "tempe" or "bawang". A recipe
/// name is not matched on these words alone, so "punya ayam dan wortel"
/// is an ingredient search, not a request for one dish.
Set<String> _ingredientForms(List<_Recipe> catalog) => {
  for (final term in _terms(catalog)) _form(term.split(' ').first),
};

/// Words worth fixing when misspelled: ingredients, recipe names and
/// meal categories.
Set<String> _entityWords(List<_Recipe> catalog) => {
  for (final term in _terms(catalog)) ...term.split(' '),
  for (final phrase in _categoryWords.keys) ...phrase.split(' '),
  for (final recipe in catalog) ..._words(recipe.name),
};

/// The word in [words] one typo away from [word] (two for long words), or
/// null when there is none or more than one.
String? _closest(String word, Set<String> words) {
  final limit = word.length >= 8 ? 2 : 1;
  String? best;
  var bestDistance = limit + 1;
  var tied = false;
  for (final candidate in words) {
    if (candidate.length < 4 ||
        candidate[0] != word[0] ||
        (candidate.length - word.length).abs() > limit) {
      continue;
    }
    final distance = _distance(word, candidate, limit);
    if (distance < bestDistance) {
      best = candidate;
      bestDistance = distance;
      tied = false;
    } else if (best != null &&
        distance == bestDistance &&
        _form(candidate) != _form(best)) {
      // Two spellings of one ingredient, such as tempe and tempeh, are
      // not a tie.
      tied = true;
    }
  }
  return bestDistance <= limit && !tied ? best : null;
}

/// Edit distance where swapping two neighbouring letters counts as one
/// edit. Stops early once every path is above [limit].
int _distance(String a, String b, int limit) {
  var before = <int>[];
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0)..[0] = i;
    var smallest = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var value = math.min(
        math.min(previous[j] + 1, current[j - 1] + 1),
        previous[j - 1] + cost,
      );
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        value = math.min(value, before[j - 2] + 1);
      }
      current[j] = value;
      smallest = math.min(smallest, value);
    }
    if (smallest > limit) return limit + 1;
    before = previous;
    previous = current;
  }
  return previous[b.length];
}

List<String> _words(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .split(' ')
    .where((word) => word.isNotEmpty)
    .toList();

class _Recipe {
  _Recipe(this.doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    name = (data['name'] ?? 'Recipe').toString();
    category = (data['category'] ?? '').toString();
    final time = data['time'];
    minutes = time is num ? time.round() : int.tryParse('${time ?? ''}');
    final cal = RegExp(r'\d+').firstMatch('${data['cal'] ?? ''}')?.group(0);
    calories = cal == null ? null : int.tryParse(cal);
    ingredients = List<String>.from(data['ingredientsName'] ?? const []);
    amounts = [
      for (final value in (data['ingredientsAmount'] as List?) ?? const [])
        value is num ? value : null,
    ];
    steps = List<String>.from(data['step'] ?? const []);
    keys = ingredients.map(_ingredient).toSet();
    nameForms = _words(name).map(_form).toSet();
    tags = Set<String>.from(data['tags'] ?? const []);
    mainKeys = {
      for (final name in ingredients)
        if (!_isStaple(name)) ingredientKey(name),
    }.toList();
    final listed = data['allergens'];
    allergens = listed is List ? Set<String>.from(listed) : null;
  }
  final DocumentSnapshot<Map<String, dynamic>> doc;
  late final String name, category;
  late final int? minutes, calories;
  late final List<String> ingredients, steps;
  late final List<num?> amounts;
  late final Set<String> keys, nameForms, tags;

  /// Fridge keys of the ingredients other than pantry staples, in recipe
  /// order, so the first one is the main ingredient.
  late final List<String> mainKeys;

  /// The ingredients a dish is about: the first one and those in its name,
  /// such as egg and tomato for "Orak-Arik Telur Tomat".
  Set<String> get leads => {
    if (mainKeys.isNotEmpty) mainKeys.first,
    for (final key in mainKeys)
      if (nameForms.contains(_form(key))) key,
  };

  /// Allergens marked by the admin, or null for recipes saved before the
  /// allergen field existed.
  late final Set<String>? allergens;

  /// Random position used to vary suggestions; recently shown recipes are
  /// moved to the end.
  double order = 0;

  bool hasAll(Set<String> wanted) => keys.containsAll(wanted);
  int countOf(Set<String> wanted) => wanted.where(keys.contains).length;

  String summary(_Request request) =>
      '$name (${[if (minutes != null) '$minutes menit', if (calories != null) '$calories kkal', if (request.maxIngredients != null) '${ingredients.length} bahan'].join(', ')})';

  String ingredientList(int servings) => [
    for (var i = 0; i < ingredients.length; i++)
      i < amounts.length && amounts[i] != null
          ? '${ingredients[i]} '
                '(${amountText(amounts[i]!.toDouble() * servings)} g)'
          : ingredients[i],
  ].join(', ');
}

/// The question as normalised tokens, with numbers kept.
class _Text {
  _Text(List<String> words) : this._(words.map(_withoutNya).toList());
  _Text._(this.tokens) : padded = ' ${tokens.join(' ')} ';

  /// "cabainya" means "the chili": drop the "-nya" suffix so the word
  /// matches ingredient and recipe names.
  static String _withoutNya(String word) =>
      word.length > 5 && word.endsWith('nya')
      ? word.substring(0, word.length - 3)
      : word;

  final List<String> tokens;
  final String padded;

  bool has(String phrase) => padded.contains(' $phrase ');
  bool hasAny(List<String> phrases) => phrases.any(has);
  int indexOf(String phrase) => padded.indexOf(' $phrase ');

  /// Every recipe whose full name is in the question, for questions that
  /// name several recipes. Falls back to a single close match.
  List<_Recipe> mentionedRecipes(List<_Recipe> catalog) {
    final words = tokens.map(_form).toSet();
    final full = [
      for (final recipe in catalog)
        if (recipe.nameForms.isNotEmpty && words.containsAll(recipe.nameForms))
          recipe,
    ];
    final kept = [
      for (final recipe in full)
        if (!full.any(
          (other) =>
              other.nameForms.length > recipe.nameForms.length &&
              other.nameForms.containsAll(recipe.nameForms),
        ))
          recipe,
    ];
    if (kept.isNotEmpty) return kept;
    final named = namedRecipes(catalog);
    return named.length == 1 ? named : [];
  }

  /// Whether the question has a word that is neither a general request word
  /// nor a known ingredient, category or recipe word, such as a misspelled
  /// ingredient. A plain "masak apa hari ini?" has none.
  bool hasUnknownWords(List<_Recipe> catalog) {
    final known = <String>{
      ..._generalWords,
      ..._commonWords,
      for (final phrase in [..._ingredientTerms, ..._categoryWords.keys])
        ...phrase.split(' '),
      for (final recipe in catalog) ...[
        ...recipe.nameForms,
        for (final name in recipe.ingredients) ..._words(name),
      ],
    };
    return tokens.any(
      (token) =>
          token.length >= 3 &&
          int.tryParse(token) == null &&
          !known.contains(token) &&
          !known.contains(_form(token)),
    );
  }

  /// Recipes with a distinctive word of their name in the question, as in
  /// "resep rendang" for Rendang Daging or "resep sup". Common words are
  /// ignored.
  List<_Recipe> partlyNamedRecipes(List<_Recipe> catalog) {
    final words = {
      for (final token in tokens)
        if (token.length >= 3 && !_commonWords.contains(token)) _form(token),
    };
    return [
      for (final recipe in catalog)
        if (recipe.nameForms.any(words.contains)) recipe,
    ];
  }

  /// Like [partlyNamedRecipes], but only through words that are not
  /// ingredients, so "rendang" finds Rendang Daging and "ayam" finds
  /// nothing.
  List<_Recipe> dishNamedRecipes(List<_Recipe> catalog) {
    final ingredients = _ingredientForms(catalog);
    final words = {
      for (final token in tokens)
        if (token.length >= 3 && !_commonWords.contains(token)) _form(token),
    }..removeAll(ingredients);
    return [
      for (final recipe in catalog)
        if (recipe.nameForms.any(words.contains)) recipe,
    ];
  }

  /// A dish such as "ayam goreng" that the question names but the catalog
  /// does not have, or null.
  String? missingDish(List<_Recipe> catalog) {
    final ingredients = _ingredientForms(catalog);
    for (var i = 0; i + 1 < tokens.length; i++) {
      final (a, b) = (tokens[i], tokens[i + 1]);
      final (food, method) = _methodWords.contains(b) ? (a, b) : (b, a);
      if (!_methodWords.contains(method) ||
          !ingredients.contains(_form(food))) {
        continue;
      }
      final exists = catalog.any(
        (recipe) =>
            recipe.nameForms.contains(_form(food)) &&
            recipe.nameForms.contains(_form(method)),
      );
      if (!exists) return '$a $b';
    }
    return null;
  }

  /// Recipes whose name the question mentions, best match first. Only the
  /// recipes sharing the best score are returned.
  List<_Recipe> namedRecipes(List<_Recipe> catalog) {
    final words = tokens.map(_form).toSet();
    final ingredients = _ingredientForms(catalog);
    final scored = <(_Recipe, double, int)>[];
    for (final recipe in catalog) {
      final size = recipe.nameForms.length;
      if (size == 0) continue;
      final shared = recipe.nameForms.where(words.contains);
      final overlap = shared.length;
      final score = overlap / size;
      // A partial match needs a word that is not an ingredient.
      if (overlap == size ||
          (overlap >= 2 &&
              score >= 0.5 &&
              shared.any((form) => !ingredients.contains(form)))) {
        scored.add((recipe, score, overlap));
      }
    }
    if (scored.isEmpty) return [];
    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      return byScore != 0 ? byScore : b.$3.compareTo(a.$3);
    });
    final best = scored.first;
    return [
      for (final entry in scored)
        if (entry.$2 == best.$2 && entry.$3 == best.$3) entry.$1,
    ];
  }
}

class _Request {
  _Request._();

  factory _Request.read(
    _Text text,
    List<_Recipe> catalog,
    MealPreference preference,
  ) {
    final request = _Request._();
    var padded = text.padded;
    for (final entry in _allergenWords.entries) {
      for (final negation in _negations) {
        for (final phrase in [
          '$negation ${entry.key}',
          if (negation == _negations.first) '${entry.key} free',
        ]) {
          if (padded.contains(' $phrase ')) {
            request.excludedAllergens.add(entry.value);
            padded = padded.replaceAll(' $phrase ', ' | ');
          }
        }
      }
    }
    final terms = _terms(catalog);
    for (final negation in _ingredientNegations) {
      for (final term in terms) {
        final phrase = ' $negation $term ';
        if (!padded.contains(phrase)) continue;
        final key = _ingredient(term);
        if (request.excludedIngredients.add(key)) {
          request.excludedNames.add(_indonesianNames[key] ?? term);
        }
        padded = padded.replaceAll(phrase, ' | ');
      }
    }
    for (final phrase in _notSpicyWords) {
      if (padded.contains(' $phrase ')) {
        request.excludedTags.add('pedas');
        padded = padded.replaceAll(' $phrase ', ' | ');
      }
    }
    for (final (phrase, tag) in _tagWords) {
      if (padded.contains(' $phrase ')) {
        request.requiredTags.add(tag);
        padded = padded.replaceAll(' $phrase ', ' | ');
      }
    }
    final known = {for (final recipe in catalog) ...recipe.keys};
    final (found, rest) = mentions(
      _Text(padded.split(' ').where((word) => word.isNotEmpty).toList()),
      catalog,
    );
    found.forEach((key, word) {
      if (known.contains(key)) {
        request.ingredients.add(key);
        request.ingredientNames.add(_indonesianNames[key] ?? word);
      } else {
        request.unknownIngredients.add(_indonesianNames[key] ?? word);
      }
    });
    if (request.ingredients.isNotEmpty &&
        request.unknownIngredients.isNotEmpty) {
      request.notes.add(
        'Belum ada resep dengan ${_join(request.unknownIngredients)}, '
        'jadi bahan itu tidak dipakai.',
      );
    }

    final categories = {
      for (final recipe in catalog) recipe.category.toLowerCase(),
    };
    for (final entry in _categoryWords.entries) {
      if (!rest.contains(' ${entry.key} ')) continue;
      if (categories.contains(entry.value)) {
        request.category = entry.value;
      } else {
        request.notes.add(
          'Belum ada resep kategori ${_categoryNames[entry.value]} di katalog, '
          'jadi kategori itu tidak dipakai.',
        );
      }
      break;
    }

    final minutes = RegExp(r' (\d+) (menit|min|mins|minute|minutes) ')
        .firstMatch(text.padded);
    final hours = RegExp(r' (\d+) (jam|hour|hours) ').firstMatch(text.padded);
    if (minutes != null) {
      request._limitMinutes(int.parse(minutes.group(1)!));
    } else if (hours != null) {
      request._limitMinutes(int.parse(hours.group(1)!) * 60);
    } else if (text.hasAny(['setengah jam', 'half an hour', 'half hour'])) {
      request._limitMinutes(30);
    }
    if (text.hasAny(_quickWords)) request._limitMinutes(quickMinutes);

    final calories = RegExp(
      r' (\d+) (kalori|kal|kkal|kcal|cal|calorie|calories) ',
    ).firstMatch(text.padded);
    if (calories != null) {
      request._limitCalories(int.parse(calories.group(1)!));
    }
    if (text.hasAny(_lowCalorieWords)) request._limitCalories(lowCalories);

    final count =
        RegExp(r' (\d+) (bahan|ingredient|ingredients) ')
            .firstMatch(text.padded) ??
        RegExp(
          r' bahan(?:nya)? (?:kurang dari|maksimal|maks|max|di bawah|paling banyak) (\d+) ',
        ).firstMatch(text.padded);
    if (count != null) request._limitIngredients(int.parse(count.group(1)!));
    final servings = RegExp(
      r' (\d+) (orang|porsi|people|persons|servings|serving|pax) ',
    ).firstMatch(text.padded);
    if (servings != null) {
      final value = int.parse(servings.group(1)!);
      if (value >= 1 && value <= 50) request.servings = value;
    }
    if (text.hasAny(_fewWords)) request._limitIngredients(fewIngredients);

    switch (preference) {
      case MealPreference.quick:
        request._limitMinutes(quickMinutes);
      case MealPreference.fewIngredients:
        request._limitIngredients(fewIngredients);
      case MealPreference.lowCalorie:
        request._limitCalories(lowCalories);
      case MealPreference.fridge:
        request.fridge = true;
      case MealPreference.vegetarian:
        request.requiredTags.add('vegetarian');
      case MealPreference.notSpicy:
        request.excludedTags.add('pedas');
      case MealPreference.budget:
        request.requiredTags.add('hemat');
      case MealPreference.lunchbox:
        request.requiredTags.add('bekal');
      case MealPreference.kidFriendly:
        request.requiredTags.add('ramah-anak');
      case MealPreference.none:
        break;
    }
    request.requiredTags.removeAll(request.excludedTags);
    if (request.excludedAllergens.isNotEmpty &&
        catalog.any((recipe) => recipe.allergens == null)) {
      request.notes.add(
        'Resep yang belum punya data alergen tidak ditampilkan. '
        'Tetap cek bahannya sebelum memasak.',
      );
    }
    return request;
  }

  /// Ingredient keys found in the text with the word the user wrote, and
  /// the text left after those words are taken out.
  static (Map<String, String>, String) mentions(
    _Text text,
    List<_Recipe> catalog,
  ) {
    final terms = _terms(catalog);
    var padded = text.padded;
    for (final phrase in _notIngredients) {
      padded = padded.replaceAll(' $phrase ', ' | ');
    }
    final found = <String, String>{};
    for (final term in terms) {
      if (!padded.contains(' $term ')) continue;
      found.putIfAbsent(_ingredient(term), () => term);
      padded = padded.replaceAll(' $term ', ' | ');
    }
    return (found, padded);
  }

  final Set<String> ingredients = {}, requiredTags = {}, excludedTags = {};
  final Set<String> excludedAllergens = {}, excludedIngredients = {};
  final List<String> ingredientNames = [], unknownIngredients = [], notes = [];
  final List<String> excludedNames = [];
  String? category;
  int? maxMinutes, maxCalories, maxIngredients;

  /// Number of servings asked for, as in "untuk 4 orang".
  int? servings;
  bool fridge = false;

  void _limitMinutes(int value) =>
      maxMinutes = math.min(maxMinutes ?? value, value);
  void _limitCalories(int value) =>
      maxCalories = math.min(maxCalories ?? value, value);
  void _limitIngredients(int value) =>
      maxIngredients = math.min(maxIngredients ?? value, value);

  bool get hasCriteria =>
      category != null ||
      maxMinutes != null ||
      maxCalories != null ||
      maxIngredients != null ||
      fridge ||
      requiredTags.isNotEmpty ||
      excludedTags.isNotEmpty ||
      excludedAllergens.isNotEmpty ||
      excludedIngredients.isNotEmpty ||
      ingredients.isNotEmpty ||
      unknownIngredients.isNotEmpty;

  bool fits(_Recipe recipe, {bool checkCategory = true}) =>
      (!checkCategory ||
          category == null ||
          recipe.category.toLowerCase() == category) &&
      (maxMinutes == null ||
          (recipe.minutes != null && recipe.minutes! <= maxMinutes!)) &&
      (maxCalories == null ||
          (recipe.calories != null && recipe.calories! <= maxCalories!)) &&
      (maxIngredients == null ||
          recipe.ingredients.length <= maxIngredients!) &&
      recipe.tags.containsAll(requiredTags) &&
      !recipe.tags.any(excludedTags.contains) &&
      !recipe.keys.any(excludedIngredients.contains) &&
      (excludedAllergens.isEmpty || _safeFor(recipe));

  /// A recipe is only safe when the admin marked its allergens and neither
  /// the marks nor the ingredient names contain an excluded allergen.
  bool _safeFor(_Recipe recipe) {
    final marked = recipe.allergens;
    if (marked == null || marked.any(excludedAllergens.contains)) return false;
    return !excludedAllergens.any(
      (allergen) => recipe.keys.any(_allergenIngredients[allergen]!.contains),
    );
  }

  String describe() => _join([
    if (ingredientNames.isNotEmpty) 'bahan ${_join(ingredientNames)}',
    if (category != null) 'kategori ${_categoryNames[category]}',
    if (maxMinutes != null) 'maksimal $maxMinutes menit',
    if (maxIngredients != null) 'maksimal $maxIngredients bahan',
    if (maxCalories != null) 'maksimal $maxCalories kkal',
    for (final tag in requiredTags) _tagNames[tag]!,
    if (excludedTags.contains('pedas')) 'tidak pedas',
    if (excludedAllergens.isNotEmpty || excludedNames.isNotEmpty)
      'tanpa ${_join([...excludedAllergens, ...excludedNames])}',
  ]);

  String nothingFound() {
    final criteria = describe();
    return [
      criteria.isEmpty
          ? 'Belum ada resep yang cocok.'
          : 'Belum ada resep yang cocok untuk $criteria.',
      'Coba kurangi syaratnya atau ganti bahan. Kalau filter Meal preference '
          'masih aktif, pilih Custom untuk melepasnya.',
    ].join(' ');
  }
}
