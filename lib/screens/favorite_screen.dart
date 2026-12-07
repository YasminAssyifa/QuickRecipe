import 'package:quick_recipe/widgets/my_icon_button.dart';
import 'package:quick_recipe/widgets/shared_widgets.dart';
import 'package:quick_recipe/screens/collection_screens.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:quick_recipe/providers/favorite_provider.dart';
import 'package:quick_recipe/utils/constants.dart';
import 'package:quick_recipe/screens/recipe_detail_screen.dart';

class FavoriteScreen extends StatefulWidget {
  const FavoriteScreen({super.key});

  @override
  State<FavoriteScreen> createState() => _FavoriteScreenState();
}

class _FavoriteScreenState extends State<FavoriteScreen> {
  // Each favorite is read once instead of on every rebuild of the list.
  final Map<String, Future<DocumentSnapshot>> _recipes = {};

  @override
  Widget build(BuildContext context) {
    final provider = FavoriteProvider.of(context);
    final favoriteItems = provider.favorites;

    return Scaffold(
      backgroundColor: kbackgroundColor,
      appBar: AppBar(
        toolbarHeight: 65,
        backgroundColor: kbackgroundColor,
        automaticallyImplyLeading: false,
        elevation: 0,
        title: Row(
          children: [
            Opacity(
              opacity: 0,
              child: MyIconButton(
                icon: Icons.arrow_back_ios_new,
                pressed: () {},
              ),
            ),
            const Spacer(),
            const Text(
              "Favorites",
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const Spacer(),
            MyIconButton(
              icon: Icons.folder_outlined,
              pressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CollectionsScreen()),
              ),
            ),
          ],
        ),
      ),
      body: provider.loading
          ? const Center(child: CircularProgressIndicator())
          : provider.error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(provider.error!),
                  TextButton(
                    onPressed: provider.loadFavorites,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            )
          : favoriteItems.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.0),
              child: Center(
                child: Text(
                  "No favorites.\nTap a recipe’s heart to save it.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            )
          : ListView.builder(
              itemCount: favoriteItems.length,
              itemBuilder: (context, index) {
                String favorite = favoriteItems[index];

                return FutureBuilder<DocumentSnapshot>(
                  future: _recipes[favorite] ??= FirebaseFirestore.instance
                      .collection("Complete-Flutter-App")
                      .doc(favorite)
                      .get(),
                  builder: (context, snapshot) {
                    // An empty space the size of a card while the recipe
                    // loads, so the list does not jump.
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const SizedBox(height: 110);
                    }

                    if (snapshot.hasError)
                      return ListTile(
                        title: const Text('Unable to load recipe'),
                        trailing: TextButton(
                          onPressed: () => setState(() {
                            _recipes.remove(favorite);
                          }),
                          child: const Text('Try again'),
                        ),
                      );
                    if (snapshot.hasData && !snapshot.data!.exists)
                      return ListTile(
                        title: const Text(
                          'This recipe is no longer available.',
                        ),
                        trailing: TextButton(
                          onPressed: () async {
                            await provider.toggleFavorite(snapshot.data!);
                            if (context.mounted && provider.error != null) {
                              showMessage(context, provider.error!);
                            }
                          },
                          child: const Text('Remove'),
                        ),
                      );
                    if (!snapshot.hasData || snapshot.data == null) {
                      return const Center(
                        child: Text("Error Loading Favorites"),
                      );
                    }

                    var favoriteItem = snapshot.data!;

                    return Stack(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 5,
                            horizontal: 15,
                          ),
                          child: GestureDetector(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  settings: const RouteSettings(
                                    name: '/recipe-detail',
                                  ),
                                  builder: (context) => RecipeDetailScreen(
                                    documentSnapshot: favoriteItem,
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              width: double.infinity,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                color: Colors.white,
                              ),
                              child: Row(
                                children: [
                                  // Recipe image
                                  RecipePhoto(
                                    width: 100,
                                    height: 80,
                                    radius: 20,
                                    image: listImage(
                                      context,
                                      favoriteItem['image'],
                                      150,
                                    ),
                                  ),

                                  const SizedBox(width: 10),

                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          favoriteItem['name'],
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),

                                        const SizedBox(height: 5),

                                        Row(
                                          children: [
                                            const Icon(
                                              Iconsax.flash_1,
                                              size: 16,
                                              color: Colors.grey,
                                            ),
                                            Text(
                                              "${favoriteItem['cal']} Cal",
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                                color: Colors.grey,
                                              ),
                                            ),
                                            const Text(
                                              " \u2022 ",
                                              style: TextStyle(
                                                fontWeight: FontWeight.w900,
                                                color: Colors.grey,
                                              ),
                                            ),
                                            const Icon(
                                              Iconsax.clock,
                                              size: 16,
                                              color: Colors.grey,
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              "${favoriteItem['time']} Minutes",
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                                color: Colors.grey,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                        // The padding widens the tap area to 48 x 48 while
                        // the icon stays where it was.
                        Positioned(
                          top: 38,
                          right: 23,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () async {
                              if (!await confirmRemoval(
                                    context,
                                    favoriteItem['name'].toString(),
                                    title: 'Remove from favorites?',
                                    message:
                                        '"${favoriteItem['name']}" will be removed '
                                        'from your favorites. You can save it '
                                        'again anytime.',
                                    action: 'Remove',
                                  ) ||
                                  !context.mounted)
                                return;
                              await provider.toggleFavorite(favoriteItem);
                              // The removed card is already gone at this
                              // point, so the message uses the screen's
                              // context, which is still on screen.
                              if (mounted) {
                                showMessage(
                                  this.context,
                                  provider.error ?? 'Favorite removed.',
                                  isError: true,
                                );
                              }
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(Icons.delete, color: Colors.red),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
    );
  }
}
