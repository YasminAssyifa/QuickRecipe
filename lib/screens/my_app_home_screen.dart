import 'package:quick_recipe/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:quick_recipe/utils/constants.dart';
import 'package:iconsax/iconsax.dart';
import 'package:quick_recipe/widgets/banner.dart';
import 'package:quick_recipe/widgets/food_items_display.dart';
import 'package:quick_recipe/widgets/my_icon_button.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:quick_recipe/screens/profile_screen.dart';
import 'package:quick_recipe/screens/recipe_detail_screen.dart';
import 'package:quick_recipe/services/kitchen_repository.dart';
import 'package:quick_recipe/screens/view_all_items.dart';

class MyAppHomeScreen extends StatefulWidget {
  const MyAppHomeScreen({super.key});

  @override
  State<MyAppHomeScreen> createState() => _MyAppHomeScreenState();
}

class _MyAppHomeScreenState extends State<MyAppHomeScreen> {
  String category = "All";

  // for category
  final CollectionReference categoriesItems = FirebaseFirestore.instance
      .collection("App-Category");
  // searching controller
  final TextEditingController _searchController = TextEditingController();
  // for all items display
  Query get filteredRecipes => FirebaseFirestore.instance
      .collection("Complete-Flutter-App")
      .where('category', isEqualTo: category);
  Query get allRecipes =>
      FirebaseFirestore.instance.collection("Complete-Flutter-App");
  Query get selectedRecipes => category == "All" ? allRecipes : filteredRecipes;
  // The streams are kept between rebuilds so typing in the search bar does
  // not reconnect to Firestore on every key press.
  late Stream<QuerySnapshot> _recipes = selectedRecipes.snapshots();
  late Stream<QuerySnapshot> _searchResults = allRecipes.snapshots();
  late Stream<QuerySnapshot> _categories = categoriesItems.snapshots();

  void _loadRecipes() {
    _recipes = selectedRecipes.snapshots();
    _searchResults = allRecipes.snapshots();
  }

  String get _query => _searchController.text.trim().toLowerCase();

  void _clearSearch() => setState(() {
    _searchController.clear();
    _removeSuggestions();
    FocusScope.of(context).unfocus();
  });

  /// A search looks at recipe names and ingredient names in every category,
  /// so "tempe" also finds dishes that use tempe.
  bool _matches(DocumentSnapshot doc, String query) {
    final data = (doc.data() as Map<String, dynamic>?) ?? const {};
    if ('${data['name'] ?? ''}'.toLowerCase().contains(query)) return true;
    final key = ingredientKey(query);
    return [
      for (final name in (data['ingredientsName'] as List?) ?? const []) '$name',
    ].any((name) => name.toLowerCase().contains(query) || ingredientKey(name) == key);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kbackgroundColor,
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: 10),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    headerParts(),
                    mySearchBar(),
                    const BannerToExplore(),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        "Categories",
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    selectedCategory(),
                  ],
                ),
              ),

              StreamBuilder(
                stream: _query.isEmpty ? _recipes : _searchResults,
                builder: (context, AsyncSnapshot<QuerySnapshot> snapshot) {
                  if (snapshot.hasError)
                    return FeedbackPanel(
                      title: 'Unable to load recipes',
                      message: 'Check your connection and try again.',
                      action: 'Try again',
                      onAction: () => setState(_loadRecipes),
                    );
                  if (snapshot.hasData) {
                    final List<DocumentSnapshot> recipes =
                        snapshot.data?.docs ?? [];
                    final query = _query;

                    if (query.isNotEmpty) {
                      final results = recipes
                          .where((doc) => _matches(doc, query))
                          .toList();
                      if (results.isEmpty) {
                        return FeedbackPanel(
                          title: 'No recipes found',
                          message: 'Try another recipe name or ingredient.',
                          action: 'Clear search',
                          onAction: _clearSearch,
                        );
                      }
                      return recipeRow('Search results', results);
                    }

                    if (recipes.isEmpty) {
                      return FeedbackPanel(
                        title: 'No recipes found',
                        message: 'Select All categories to see every recipe.',
                        action: 'Show all',
                        onAction: () => setState(() {
                          category = 'All';
                          _loadRecipes();
                        }),
                      );
                    }

                    Map<String, dynamic> data(DocumentSnapshot doc) =>
                        (doc.data() as Map<String, dynamic>?) ?? const {};
                    bool tagged(DocumentSnapshot doc, String tag) =>
                        ((data(doc)['tags'] as List?) ?? const []).contains(tag);
                    int? number(Object? value) => int.tryParse(
                      RegExp(r'\d+').stringMatch('${value ?? ''}') ?? '',
                    );
                    final quick =
                        recipes
                            .where(
                              (doc) =>
                                  (number(data(doc)['time']) ?? 9999) <= 30,
                            )
                            .toList()
                          ..sort(
                            (a, b) => number(data(a)['time'])!.compareTo(
                              number(data(b)['time'])!,
                            ),
                          );
                    final budget = recipes
                        .where((doc) => tagged(doc, 'hemat'))
                        .toList();
                    final light = recipes
                        .where(
                          (doc) => (number(data(doc)['cal']) ?? 9999) <= 400,
                        )
                        .toList();
                    final vegetarian = recipes
                        .where((doc) => tagged(doc, 'vegetarian'))
                        .toList();

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        recipeRow(
                          'Quick & Easy',
                          quick,
                          viewAll: true,
                          empty: 'No recipes under 30 minutes in this category.',
                        ),
                        if (budget.isNotEmpty)
                          recipeRow('Budget-friendly', budget),
                        if (light.isNotEmpty) recipeRow('Light meals', light),
                        if (vegetarian.isNotEmpty)
                          recipeRow('Vegetarian', vegetarian),
                      ],
                    );
                  }
                  return Center(child: CircularProgressIndicator());
                },
              ),

              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  StreamBuilder<QuerySnapshot<Object?>> selectedCategory() {
    return StreamBuilder(
      stream: _categories,
      builder: (context, AsyncSnapshot<QuerySnapshot> streamSnapshot) {
        if (streamSnapshot.hasError)
          return TextButton(
            onPressed: () =>
                setState(() => _categories = categoriesItems.snapshots()),
            child: const Text('Categories unavailable. Try again'),
          );
        if (streamSnapshot.hasData) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(
                streamSnapshot.data!.docs.length,
                (index) => GestureDetector(
                  onTap: () {
                    setState(() {
                      category = streamSnapshot.data!.docs[index]["name"];
                      _loadRecipes();
                    });
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      color:
                          category == streamSnapshot.data!.docs[index]["name"]
                          ? kprimaryColor
                          : Colors.white,
                    ),
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    margin: EdgeInsets.only(right: 20),
                    child: Text(
                      streamSnapshot.data!.docs[index]["name"],
                      style: TextStyle(
                        color:
                            category == streamSnapshot.data!.docs[index]["name"]
                            ? Colors.white
                            : Colors.grey.shade600,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return Center(child: CircularProgressIndicator());
      },
    );
  }

  /// One titled row of recipe cards. Cards are built only when they scroll
  /// into view, so the photos of off-screen recipes are not loaded yet.
  Widget recipeRow(
    String title,
    List<DocumentSnapshot> recipes, {
    bool viewAll = false,
    String empty = '',
  }) {
    final textScaler = MediaQuery.textScalerOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(15, 10, 15, 0),
          child: SizedBox(
            height: 48,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 20,
                    letterSpacing: 0.1,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (viewAll)
                  TextButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ViewAllItems()),
                      );
                    },
                    child: Text(
                      "View all",
                      style: TextStyle(
                        color: kBannerColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (recipes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Text(
              empty,
              style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
            ),
          )
        else
          Padding(
            padding: EdgeInsetsGeometry.only(top: 5, left: 15),
            // Photo (160) and gaps (15), plus the name (17) and the time row
            // (14). Text uses the theme's 1.43 line height, so 1.5 leaves room.
            child: SizedBox(
              height:
                  179 + textScaler.scale(17) * 1.5 + textScaler.scale(14) * 1.5,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: recipes.length,
                itemBuilder: (context, index) =>
                    FoodItemsDisplay(documentSnapshot: recipes[index]),
              ),
            ),
          ),
      ],
    );
  }

  final LayerLink _layerLink = LayerLink();
  final GlobalKey _searchBarKey = GlobalKey();
  OverlayEntry? _suggestionOverlay;
  // Opened once per dropdown, so typing only refreshes the list instead of
  // starting a new Firestore listener on every key press.
  Stream<QuerySnapshot>? _suggestionRecipes;

  void _showSuggestions() {
    if (_query.isEmpty) {
      _removeSuggestions();
      return;
    }

    // If overlay already exists, just refresh its contents.
    if (_suggestionOverlay != null) {
      _suggestionOverlay!.markNeedsBuild();
      return;
    }

    _suggestionRecipes = allRecipes.snapshots();
    _suggestionOverlay = OverlayEntry(
      builder: (overlayContext) {
        final renderBox =
            _searchBarKey.currentContext?.findRenderObject() as RenderBox?;

        final searchWidth =
            renderBox?.size.width ??
            MediaQuery.sizeOf(overlayContext).width - 30;

        return Stack(
          clipBehavior: Clip.none,
          children: [
            // Tap outside to close suggestions
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _removeSuggestions,
                child: const SizedBox.expand(),
              ),
            ),

            // Floating dropdown attached to search bar
            CompositedTransformFollower(
              link: _layerLink,
              showWhenUnlinked: false,
              offset: const Offset(0, 55),
              child: Material(
                elevation: 8,
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: searchWidth,
                  child: StreamBuilder(
                    stream: _suggestionRecipes,
                    builder: (context, AsyncSnapshot<QuerySnapshot> snapshot) {
                      if (!snapshot.hasData || snapshot.hasError) {
                        return const SizedBox();
                      }

                      final query = _query;

                      final suggestions = snapshot.data!.docs
                          .where((doc) => _matches(doc, query))
                          .take(5)
                          .toList();

                      if (suggestions.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(15),
                          child: Text(
                            'No recipes found.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        );
                      }

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: suggestions.map((doc) {
                          return ListTile(
                            dense: true,
                            leading: const Icon(Iconsax.receipt_item, size: 20),
                            title: Text(
                              doc['name'].toString(),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            onTap: () {
                              _removeSuggestions();

                              Navigator.push(
                                this.context,
                                MaterialPageRoute(
                                  settings: const RouteSettings(
                                    name: '/recipe-detail',
                                  ),
                                  builder: (context) =>
                                      RecipeDetailScreen(documentSnapshot: doc),
                                ),
                              );
                            },
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    Overlay.of(context, rootOverlay: true).insert(_suggestionOverlay!);
  }

  void _removeSuggestions() {
    _suggestionOverlay?.remove();
    _suggestionOverlay = null;
    _suggestionRecipes = null;
  }

  Widget mySearchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: CompositedTransformTarget(
        link: _layerLink,
        child: TextField(
          key: _searchBarKey,
          controller: _searchController,

          onChanged: (value) {
            setState(() {});

            if (value.trim().isNotEmpty) {
              _showSuggestions();
            } else {
              _removeSuggestions();
            }
          },

          decoration: InputDecoration(
            filled: true,
            prefixIcon: const Icon(Iconsax.search_normal),
            fillColor: Colors.white,
            border: InputBorder.none,
            hintText: "Search any recipes",
            hintStyle: const TextStyle(color: Colors.grey),

            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),

            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),

            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Iconsax.close_circle),
                    onPressed: _clearSearch,
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Row headerParts() {
    return Row(
      children: [
        const Text(
          "What are you\ncooking today?",
          style: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.bold,
            height: 1,
          ),
        ),
        const Spacer(),
        // ini kt gw ga kepake
        MyIconButton(
          icon: Iconsax.profile_circle,
          pressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProfileScreen()),
            );
          },
        ),
      ],
    );
  }

  @override
  void dispose() {
    _removeSuggestions();
    _searchController.dispose();
    super.dispose();
  }
}

// ini untuk development aja, kalo yg aseli yang atas ya

// StreamBuilder(
//   stream: categoriesItems.snapshots(),
//   builder:
//       (
//         context,
//         AsyncSnapshot<QuerySnapshot> streamSnapshot,
//       ) {
//         // 1. Check for errors (This will print security rule or connection blocks)
//         if (streamSnapshot.hasError) {
//           return Center(
//             child: Text('Error: ${streamSnapshot.error}'),
//           );
//         }

//         // 2. Show loading only while waiting for the first connection
//         if (streamSnapshot.connectionState ==
//             ConnectionState.waiting) {
//           return const Center(
//             child: CircularProgressIndicator(),
//           );
//         }

//         // 3. Handle when connection works but collection has 0 items
//         if (!streamSnapshot.hasData ||
//             streamSnapshot.data!.docs.isEmpty) {
//           return const Center(
//             child: Text(
//               'No categories found in App-Category.',
//             ),
//           );
//         }

//         // 4. Render data if everything is successful
//         return SingleChildScrollView(
//           scrollDirection: Axis.horizontal,
//           child: Row(
//             children: List.generate(
//               streamSnapshot.data!.docs.length,
//               (index) {
//                 // Extract the document data safely as a map
//                 final doc =
//                     streamSnapshot.data!.docs[index];
//                 final data =
//                     doc.data() as Map<String, dynamic>?;

//                 // Crash defense: Fallback name if the "name" field is missing or misspelled
//                 final String categoryName =
//                     (data != null &&
//                         data.containsKey('name'))
//                     ? data['name'].toString()
//                     : 'Missing "name" field';

//                 return GestureDetector(
//                   onTap: () {
//                     setState(() {
//                       category = categoryName;
//                     });
//                   },
//                   child: Container(
//                     decoration: BoxDecoration(
//                       color: category == categoryName
//                           ? Colors.orange
//                           : Colors.white,
//                       borderRadius: BorderRadius.circular(
//                         24,
//                       ),
//                       border: Border.all(
//                         color: Colors.grey.shade300,
//                       ),
//                     ),
//                     padding: const EdgeInsets.symmetric(
//                       horizontal: 20,
//                       vertical: 10,
//                     ),
//                     margin: const EdgeInsets.only(
//                       right: 12,
//                     ),
//                     child: Text(
//                       categoryName,
//                       style: TextStyle(
//                         fontWeight: FontWeight.w600,
//                         color: category == categoryName
//                             ? Colors.white
//                             : Colors.black,
//                       ),
//                     ),
//                   ),
//                 );
//               },
//             ),
//           ),
//         );
//       },
//     ),
