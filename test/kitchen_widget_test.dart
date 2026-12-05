import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax/iconsax.dart';
import 'package:provider/provider.dart';
import 'package:quick_recipe/services/kitchen_repository.dart';
import 'package:quick_recipe/screens/fridge_screen.dart';
import 'package:quick_recipe/screens/collection_screens.dart';
import 'package:quick_recipe/screens/recipe_matches_screen.dart';
import 'package:quick_recipe/screens/ai_screen.dart';
import 'package:quick_recipe/services/chat_repository.dart';
import 'package:quick_recipe/screens/use_ingredients_screen.dart';
import 'package:quick_recipe/screens/step_screen.dart';
import 'package:quick_recipe/widgets/shared_widgets.dart';

import 'support/fake_ai.dart';
import 'support/fake_kitchen.dart';

FridgeItem sample() => FridgeItem(
  id: 'egg',
  name: 'Egg',
  amount: 2,
  unit: 'pcs',
  categoryId: 'protein',
);
Widget host(FakeKitchen repo, Widget child) =>
    Provider<KitchenRepository?>.value(
      value: repo,
      child: MaterialApp(home: child),
    );
Widget aiHost(FakeAi? ai) => Provider<AiRepository?>.value(
  value: ai,
  child: const MaterialApp(home: AiScreen()),
);
Future<void> click(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      250,
      scrollable: find.byType(Scrollable).first,
    );
  } else {
    await tester.ensureVisible(target);
  }
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('AI preference and send remain reachable with keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(aiHost(FakeAi()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'One\nTwo\nThree\nFour');
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byTooltip('Send message')).bottom,
      lessThanOrEqualTo(380),
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Collection save stays visible with a long catalog and keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final repo = FakeKitchen()
        ..catalog = List.generate(
          100,
          (i) => TestRecipe('r$i', {'name': 'Recipe $i'}),
        );
      await tester.pumpWidget(host(repo, const CollectionFormScreen()));
      await tester.pumpAndSettle();
      final button = find.widgetWithText(ElevatedButton, 'Save collection');
      final initialY = tester.getRect(button).top;
      await tester.enterText(find.byType(TextFormField).first, 'Dinner');
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -1200),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(button).top, initialY);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(tester.getRect(button).bottom, lessThanOrEqualTo(380));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(repo.folders.single.name, 'Dinner');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('AI preference fills an editable prompt above the input', (
    tester,
  ) async {
    final ai = FakeAi();
    await tester.pumpWidget(aiHost(ai));
    await tester.pumpAndSettle();
    await click(tester, 'Custom');
    await click(tester, 'Low calorie');
    final input = find.byType(TextField);
    expect(
      tester.widget<TextField>(input).controller!.text,
      contains('low-calorie meal'),
    );
    expect(
      tester.getRect(find.byType(FormField<String>)).bottom,
      lessThan(tester.getRect(input).top),
    );
    await tester.enterText(input, 'My own dinner idea');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(find.text('My own dinner idea'), findsOneWidget);
    expect(find.text('Try an omelette.'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(ai.saved.single.question, 'My own dinner idea');
    expect(ai.saved.single.answer, 'Try an omelette.');
    expect(ai.preferences.single, MealPreference.lowCalorie);
  });
  testWidgets('AI shows recipe cards for the latest answer only', (
    tester,
  ) async {
    final ai = FakeAi()
      ..recipes = [
        RecipeSuggestion(
          TestRecipe('r1', {'name': 'Tempe Orek', 'time': 20, 'cal': '360'}),
        ),
        RecipeSuggestion(
          TestRecipe('r2', {'name': 'Egg rice'}),
          available: const ['Egg'],
          missing: const ['Cooked rice'],
        ),
      ];
    await tester.pumpWidget(aiHost(ai));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'resep tempe');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(find.byType(RecipeMatchCard), findsNWidgets(2));
    expect(find.text('20 Minutes • 360 Cal'), findsOneWidget);
    expect(find.text('Available: Egg'), findsOneWidget);
    expect(find.text('Still needed: Cooked rice'), findsOneWidget);
    expect(ai.preferences.single, MealPreference.none);
    ai.recipes = [];
    await tester.enterText(find.byType(TextField), 'makasih');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(find.byType(RecipeMatchCard), findsNothing);
    expect(ai.saved.map((e) => e.answer), everyElement('Try an omelette.'));
  });

  testWidgets('AI cards come back after leaving and reopening AI', (
    tester,
  ) async {
    final ai = FakeAi()
      ..recipes = [
        RecipeSuggestion(TestRecipe('r1', {'name': 'Tempe Orek'})),
        RecipeSuggestion(
          TestRecipe('r2', {'name': 'Egg rice'}),
          available: const ['Egg'],
          missing: const ['Cooked rice'],
        ),
      ];
    await tester.pumpWidget(aiHost(ai));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'resep tempe');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(ai.saved.single.toMap()['recipes'], [
      {'id': 'r1'},
      {
        'id': 'r2',
        'available': ['Egg'],
        'missing': ['Cooked rice'],
      },
    ]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(aiHost(ai));
    await tester.pumpAndSettle();
    expect(find.byType(RecipeMatchCard), findsNWidgets(2));
    expect(find.text('Available: Egg'), findsOneWidget);
    expect(find.text('Still needed: Cooked rice'), findsOneWidget);
  });
  testWidgets(
    'Use ingredients validates, cancels and deducts confirmed stock',
    (tester) async {
      final repo = FakeKitchen()..items = [sample()];
      await tester.pumpWidget(host(repo, const FridgeScreen()));
      await tester.pumpAndSettle();
      await click(tester, 'Use ingredients');
      await click(tester, 'Review usage');
      expect(find.text('Select at least one ingredient.'), findsOneWidget);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '3');
      await click(tester, 'Review usage');
      expect(find.text('Maximum 2 pcs.'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '2');
      await click(tester, 'Review usage');
      await click(tester, 'Cancel');
      expect(repo.items.single.amount, 2);
      await click(tester, 'Review usage');
      await click(tester, 'Confirm');
      expect(find.byType(UseIngredientsScreen), findsNothing);
      expect(repo.items.single.amount, 0);
      expect(find.text('Out of stock'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('New ingredient needs five fields without date or location', (
    tester,
  ) async {
    final repo = FakeKitchen();
    await tester.pumpWidget(host(repo, const FridgeFormScreen()));
    expect(find.byType(TextFormField), findsNWidgets(3));
    expect(find.byType(FormField<String>), findsNWidgets(2));
    await tester.enterText(find.byType(TextFormField).first, 'Tempe');
    await tester.tap(find.byTooltip('Increase quantity'));
    await click(tester, 'Save ingredient');
    expect(repo.items.single.amount, 1);
    expect(repo.items.single.toMap().containsKey('expiry'), false);
  });
  testWidgets(
    'Group filter explains an empty group without hiding add action',
    (tester) async {
      final repo = FakeKitchen()..items = [sample()];
      await tester.pumpWidget(host(repo, const FridgeScreen()));
      await tester.pumpAndSettle();
      await click(tester, 'All ingredients');
      await click(tester, 'Dairy');
      expect(find.text('Egg'), findsNothing);
      expect(
        find.text(
          'No ingredients in this group. Choose All ingredients or add one.',
        ),
        findsOneWidget,
      );
      expect(find.text('Add ingredient'), findsOneWidget);
    },
  );
  testWidgets('Fridge empty state provides add ingredient action', (
    tester,
  ) async {
    await tester.pumpWidget(host(FakeKitchen(), const FridgeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Your fridge is empty'), findsOneWidget);
    await click(tester, 'Add ingredient');
    expect(find.text('Ingredient name'), findsOneWidget);
  });
  testWidgets('Fridge form rejects empty mandatory fields', (tester) async {
    final repo = FakeKitchen();
    await tester.pumpWidget(host(repo, const FridgeFormScreen()));
    await click(tester, 'Save ingredient');
    expect(find.text('Please enter a name.'), findsOneWidget);
    expect(
      find.text('Enter a quantity greater than 0 and at most 100000.'),
      findsOneWidget,
    );
    expect(repo.saveCount, 0);
  });
  testWidgets(
    'Fridge form writes selected values and disables repeated submit',
    (tester) async {
      final repo = FakeKitchen()..pendingSave = Completer<void>();
      await tester.pumpWidget(host(repo, FridgeFormScreen(item: sample())));
      await tester.enterText(find.byType(TextFormField).at(0), 'Garlic');
      await tester.enterText(find.byType(TextFormField).at(1), '1,5');
      final button = find.widgetWithText(ElevatedButton, 'Save ingredient');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pump();
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNull,
      );
      expect(repo.saveCount, 1);
      repo.pendingSave!.complete();
      await tester.pumpAndSettle();
      expect(repo.items.single.name, 'Garlic');
      expect(repo.items.single.amount, 1.5);
    },
  );
  testWidgets('Fridge save failure keeps entered values for retry', (
    tester,
  ) async {
    final repo = FakeKitchen()..fail = true;
    await tester.pumpWidget(host(repo, FridgeFormScreen(item: sample())));
    await click(tester, 'Save ingredient');
    expect(find.text('Offline'), findsOneWidget);
    expect(repo.items, isEmpty);
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).first)
          .controller!
          .text,
      'Egg',
    );
  });
  testWidgets('Fridge deletion supports cancel and confirmation', (
    tester,
  ) async {
    final repo = FakeKitchen()..items = [sample()];
    await tester.pumpWidget(host(repo, const FridgeScreen()));
    await tester.pumpAndSettle();
    await click(tester, 'Delete');
    await click(tester, 'Cancel');
    expect(repo.items, hasLength(1));
    await click(tester, 'Delete');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(repo.items, isEmpty);
    expect(find.text('Your fridge is empty'), findsOneWidget);
  });
  testWidgets('Fridge load failure offers retry', (tester) async {
    final repo = FakeKitchen()
      ..items = [sample()]
      ..fail = true;
    await tester.pumpWidget(host(repo, const FridgeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Unable to load'), findsOneWidget);
    repo.fail = false;
    await click(tester, 'Try again');
    expect(find.text('Egg'), findsOneWidget);
    expect(repo.items, hasLength(1));
  });
  testWidgets('Collections empty action opens form and validates name', (
    tester,
  ) async {
    final repo = FakeKitchen();
    await tester.pumpWidget(host(repo, const CollectionsScreen()));
    await tester.pumpAndSettle();
    await click(tester, 'Create collection');
    await click(tester, 'Save collection');
    expect(repo.saveCount, 0);
    expect(find.text('Please enter a name.'), findsOneWidget);
  });
  testWidgets('Collection saves recipe ID and name', (tester) async {
    final repo = FakeKitchen();
    await tester.pumpWidget(host(repo, const CollectionFormScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Quick dinners');
    await click(tester, 'Egg rice');
    await click(tester, 'Save collection');
    expect(repo.folders.single.recipeIds, ['recipe-1']);
    expect(repo.folders.single.name, 'Quick dinners');
  });
  testWidgets('Saved collection appears immediately after form closes', (
    tester,
  ) async {
    final repo = FakeKitchen();
    await tester.pumpWidget(host(repo, const CollectionsScreen()));
    await tester.pumpAndSettle();
    await click(tester, 'Create collection');
    await tester.enterText(
      find.byType(TextFormField).first,
      'New dinner folder',
    );
    await click(tester, 'Egg rice');
    await click(tester, 'Save collection');
    expect(find.byType(CollectionFormScreen), findsNothing);
    expect(find.text('New dinner folder'), findsOneWidget);
    expect(find.text('No collections yet'), findsNothing);
  });
  testWidgets('Collection edit removes recipe without deleting catalog', (
    tester,
  ) async {
    final repo = FakeKitchen();
    const folder = RecipeCollection(
      id: 'c',
      name: 'Dinner',
      recipeIds: ['recipe-1'],
    );
    repo.folders = [folder];
    await tester.pumpWidget(
      host(repo, const CollectionFormScreen(item: folder)),
    );
    await tester.pumpAndSettle();
    await click(tester, 'Egg rice');
    await click(tester, 'Save collection');
    expect(repo.folders.single.recipeIds, isEmpty);
    expect(repo.catalog, hasLength(1));
  });
  testWidgets('Collection deletion preserves recipe catalog', (tester) async {
    final repo = FakeKitchen()
      ..folders = [
        const RecipeCollection(
          id: 'c',
          name: 'Dinner',
          recipeIds: ['recipe-1'],
        ),
      ];
    await tester.pumpWidget(host(repo, const CollectionsScreen()));
    await tester.pumpAndSettle();
    await click(tester, 'Delete');
    await click(tester, 'Delete');
    expect(repo.folders, isEmpty);
    expect(repo.catalog, hasLength(1));
  });
  testWidgets('Fridge shows stock used elsewhere without reopening', (
    tester,
  ) async {
    final repo = FakeKitchen()..items = [sample()];
    await tester.pumpWidget(host(repo, const FridgeScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 pcs'), findsOneWidget);
    await repo.useStock('cooked', const [
      StockUse(itemId: 'egg', amount: 1, unit: 'pcs'),
    ]);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 pcs'), findsOneWidget);
  });
  testWidgets('Recipe matches show missing ingredients', (tester) async {
    await tester.pumpWidget(
      host(
        FakeKitchen()..items = [sample()],
        RecipeMatchesScreen(fridge: [sample()]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Available: Egg'), findsOneWidget);
    expect(find.text('Still needed: Cooked rice'), findsOneWidget);
  });
  testWidgets('Recipe matches rank like the AI and show substitutes', (
    tester,
  ) async {
    FridgeItem item(String name) => FridgeItem(
      id: name,
      name: name,
      amount: 1,
      unit: 'pcs',
      categoryId: 'other',
    );
    final fridge = [
      item('Pisang'),
      item('Gula merah'),
      item('Susu'),
      item('Telur'),
    ];
    final repo = FakeKitchen()
      ..items = fridge
      ..catalog = [
        TestRecipe('rice', {
          'name': 'Egg rice',
          'ingredientsName': ['Egg', 'Cooked rice'],
        }),
        TestRecipe('kolak', {
          'name': 'Kolak Pisang',
          'ingredientsName': ['Pisang', 'Santan', 'Gula merah'],
        }),
      ];
    await tester.pumpWidget(
      host(
        repo,
        RecipeMatchesScreen(fridge: fridge),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Swap from your fridge: santan with susu'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Kolak Pisang')).dy,
      lessThan(tester.getTopLeft(find.text('Egg rice')).dy),
    );
  });
  testWidgets('AI rejects empty input and asks guests to sign in', (
    tester,
  ) async {
    await tester.pumpWidget(aiHost(null));
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    expect(find.text('Type a question first.'), findsOneWidget);
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar();
    await tester.enterText(find.byType(TextField), 'Dinner ideas');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Sign in to use QuickRecipe AI.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('AI shows saved history and sends recent context', (
    tester,
  ) async {
    final ai = FakeAi()
      ..saved = [
        const ChatExchange(
          id: 'old',
          question: 'Ideas for rice?',
          answer: 'Fried rice.',
        ),
      ];
    await tester.pumpWidget(aiHost(ai));
    await tester.pumpAndSettle();
    expect(find.text('Fried rice.'), findsOneWidget);
    expect(find.text('Try a question'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Make it spicy');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(ai.asked.single.map((m) => m.text), [
      'Ideas for rice?',
      'Fried rice.',
      'Make it spicy',
    ]);
    expect(ai.saved, hasLength(2));
  });
  testWidgets('AI shows progress, blocks double send and restores on error', (
    tester,
  ) async {
    final ai = FakeAi()..pendingReply = Completer<void>();
    await tester.pumpWidget(aiHost(ai));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dinner ideas');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    expect(ai.asked, hasLength(1));
    ai.failReply = true;
    ai.pendingReply!.complete();
    await tester.pumpAndSettle();
    expect(
      find.text('QuickRecipe AI is not available right now. Try again later.'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Dinner ideas',
    );
    expect(find.text('Try a question'), findsOneWidget);
    expect(ai.saved, isEmpty);
  });
  testWidgets('AI keeps the answer when saving fails', (tester) async {
    final ai = FakeAi()..failSave = true;
    await tester.pumpWidget(aiHost(ai));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dinner ideas');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(find.text('Try an omelette.'), findsOneWidget);
    expect(
      find.text('The answer could not be saved to your chat.'),
      findsOneWidget,
    );
  });
  testWidgets('AI history failure offers retry', (tester) async {
    final ai = FakeAi()..failLoad = true;
    await tester.pumpWidget(aiHost(ai));
    await tester.pumpAndSettle();
    expect(find.text('Unable to load chat'), findsOneWidget);
    ai.failLoad = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Try a question'), findsOneWidget);
  });
  testWidgets('AI clears chat history after confirmation', (tester) async {
    final ai = FakeAi()
      ..saved = [
        const ChatExchange(
          id: 'old',
          question: 'Soup?',
          answer: 'Tomato soup.',
        ),
      ];
    await tester.pumpWidget(aiHost(ai));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Clear chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(ai.saved, hasLength(1));
    await tester.tap(find.byTooltip('Clear chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(ai.saved, isEmpty);
    expect(find.text('Tomato soup.'), findsNothing);
    expect(find.text('Try a question'), findsOneWidget);
  });
  testWidgets('A recipe can be added to and removed from a collection', (
    tester,
  ) async {
    final repo = FakeKitchen()
      ..folders = [
        const RecipeCollection(id: 'c1', name: 'Dinner'),
        const RecipeCollection(id: 'c2', name: 'Quick', recipeIds: ['r']),
      ];
    await tester.pumpWidget(
      host(repo, const Scaffold(body: CollectionPickerSheet(recipeId: 'r'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Save to collection'), findsOneWidget);
    await tester.tap(find.text('Dinner'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quick'));
    await tester.pumpAndSettle();
    final byName = {for (final item in repo.folders) item.name: item};
    expect(byName['Dinner']!.recipeIds, ['r']);
    expect(byName['Quick']!.recipeIds, isEmpty);
  });
  testWidgets('Finishing a recipe offers to update the fridge', (
    tester,
  ) async {
    final repo = FakeKitchen()..items = [sample()];
    final recipe = TestRecipe('r', {
      'name': 'Egg rice',
      'image': 'https://example.com/egg-rice.jpg',
      'step': ['Cook the rice with the egg.'],
      'ingredientsName': ['Egg', 'Cooked rice', 'Salt'],
      'ingredientsAmount': [50, 100, 1],
    });
    await tester.pumpWidget(
      host(
        repo,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => StepScreen(documentSnapshot: recipe),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish Cooking'));
    await tester.pumpAndSettle();
    expect(find.text('Update your fridge?'), findsOneWidget);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.byType(UseIngredientsScreen), findsOneWidget);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isTrue,
    );
  });
  testWidgets('Recipe photo shows an icon when it cannot load', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RecipePhoto(
            image: NetworkImage('https://example.com/missing.jpg'),
            height: 100,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Iconsax.gallery_slash), findsOneWidget);
  });
  testWidgets('AI shortcut is hidden before signing in', (tester) async {
    aiShortcutVisible.value = true;
    await tester.pumpWidget(
      Provider<AiRepository?>.value(
        value: null,
        child: MaterialApp(
          builder: (_, child) => AiShortcutLayer(child: child!),
          home: const Scaffold(body: Text('Sign in')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Open QuickRecipe AI'), findsNothing);
  });
  testWidgets('AI shortcut opens AI and hides on AI screen', (tester) async {
    aiShortcutVisible.value = true;
    await tester.pumpWidget(
      Provider<AiRepository?>.value(
        value: FakeAi(),
        child: MaterialApp(
          navigatorKey: appNavigatorKey,
          navigatorObservers: [AiRouteObserver()],
          builder: (_, child) => AiShortcutLayer(child: child!),
          home: const Scaffold(body: Text('Original screen')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final shortcut = find.bySemanticsLabel('Open QuickRecipe AI');
    final shortcutTapTarget = find
        .descendant(
          of: find.byType(AiShortcutLayer),
          matching: find.byType(InkWell),
        )
        .last;
    expect(tester.getRect(shortcutTapTarget).top, greaterThan(350));
    for (final route in ['/recipe-detail', '/cooking-steps']) {
      unawaited(
        appNavigatorKey.currentState!.push(
          MaterialPageRoute<void>(
            settings: RouteSettings(name: route),
            builder: (_) => const Scaffold(body: Text('Cooking view')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(shortcut, findsNothing);
      appNavigatorKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(shortcut, findsOneWidget);
    }
    await tester.tap(
      find
          .descendant(
            of: find.byType(AiShortcutLayer),
            matching: find.byType(InkWell),
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(find.text('QuickRecipe AI'), findsOneWidget);
    expect(find.bySemanticsLabel('Open QuickRecipe AI'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Original screen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Form fits a small screen with keyboard inset', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(host(FakeKitchen(), const FridgeFormScreen()));
    await tester.scrollUntilVisible(
      find.text('Save ingredient'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
