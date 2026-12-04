import 'package:quick_recipe/widgets/shared_widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:provider/provider.dart';
import 'package:quick_recipe/providers/favorite_provider.dart';
import 'package:quick_recipe/providers/quantity.dart';
import 'package:quick_recipe/utils/constants.dart';
import 'package:quick_recipe/widgets/my_icon_button.dart';
import 'package:quick_recipe/widgets/quantity_increment_decrement.dart';
import 'package:quick_recipe/screens/step_screen.dart';
import 'package:quick_recipe/screens/collection_screens.dart';
import 'package:quick_recipe/services/recipe_admin_repository.dart';

class RecipeDetailScreen extends StatefulWidget {
  final DocumentSnapshot<Object?> documentSnapshot;
  const RecipeDetailScreen({super.key, required this.documentSnapshot});

  @override
  State<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends State<RecipeDetailScreen> {
  bool _initialized = false;
  bool isStepsExpanded = true;
  final ScrollController _scrollController = ScrollController();
  // Only the photo follows the scroll position, so scrolling does not
  // rebuild the whole screen on every frame.
  final ValueNotifier<double> _scrollOffset = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      _scrollOffset.value = _scrollController.offset;
    });
  }

  Map<String, dynamic> get _data =>
      (widget.documentSnapshot.data() as Map<String, dynamic>?) ?? const {};

  /// Display names of the tags or allergens the admin set in [field].
  List<String> _labels(String field, Map<String, String> names) => [
    for (final value in (_data[field] as List?) ?? const []) ?names[value],
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (!_initialized) {
      List<double> baseAmounts = widget.documentSnapshot['ingredientsAmount']
          .map<double>((amount) => double.parse(amount.toString()))
          .toList();

      Provider.of<QuantityProvider>(
        context,
        listen: false,
      ).setBaseIngredientsAmount(baseAmounts);

      _initialized = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = FavoriteProvider.of(context);
    final quantityProvider = Provider.of<QuantityProvider>(context);
    return Scaffold(
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: startCookingandFavoriteButton(provider),
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // ini fixed image
          ValueListenableBuilder<double>(
            valueListenable: _scrollOffset,
            builder: (context, offset, photo) => Positioned(
              top: -(offset * 0.3),
              left: 0,
              right: 0,
              child: photo!,
            ),
            child: Hero(
              tag: widget.documentSnapshot['image'],
              child: RecipePhoto(
                height:
                    MediaQuery.of(context).size.height /
                    2.2, // ini tergantung ukuran hp kah
                image: NetworkImage(widget.documentSnapshot['image']),
              ),
            ),
          ),

          SingleChildScrollView(
            controller: _scrollController,
            child: Column(
              children: [
                SizedBox(height: MediaQuery.of(context).size.height / 2.4),

                Container(
                  width: double.infinity,
                  padding: EdgeInsets.fromLTRB(
                    20,
                    20,
                    20,
                    112 + MediaQuery.paddingOf(context).bottom,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Drag handle
                      Center(
                        child: Container(
                          width: 40,
                          height: 8,
                          decoration: BoxDecoration(
                            color: Colors.grey,
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      // Recipe name
                      Text(
                        widget.documentSnapshot['name'],
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 10),

                      // Calories and time
                      Row(
                        children: [
                          Icon(Iconsax.flash_1, size: 16, color: Colors.grey),

                          Text(
                            "${widget.documentSnapshot['cal']} Cal",
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: Colors.grey,
                            ),
                          ),

                          const Text(
                            " • ",
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              color: Colors.grey,
                            ),
                          ),

                          Icon(Iconsax.clock, size: 16, color: Colors.grey),

                          const SizedBox(width: 5),

                          Text(
                            "${widget.documentSnapshot['time']} Minutes",
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                      for (final (title, names) in [
                        ('Tags', _labels('tags', recipeTagLabels)),
                        (
                          'Allergens',
                          _labels('allergens', recipeAllergenLabels),
                        ),
                      ])
                        if (names.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              '$title: ${names.join(', ')}',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ),
                      // Photo credit, required by the photo's license.
                      if ('${_data['imageAttribution'] ?? ''}'.trim()
                          case final credit when credit.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Photo: $credit',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ),
                      const SizedBox(height: 15),

                      // Steps dropdown
                      Column(
                        children: [
                          InkWell(
                            onTap: () {
                              setState(() {
                                isStepsExpanded = !isStepsExpanded;
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Steps',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),

                                  AnimatedRotation(
                                    turns: isStepsExpanded ? 0.5 : 0,
                                    duration: const Duration(milliseconds: 300),
                                    curve: Curves.easeInOut,
                                    child: const Icon(
                                      Icons.keyboard_arrow_down,
                                      size: 28,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          AnimatedSize(
                            duration: const Duration(milliseconds: 400),
                            curve: Curves.easeInOut,
                            child: isStepsExpanded
                                ? Padding(
                                    padding: const EdgeInsets.only(bottom: 15),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        ...List.generate(
                                          (widget.documentSnapshot['step'] ??
                                                  [])
                                              .length,
                                          (index) {
                                            final step = widget
                                                .documentSnapshot['step'][index];

                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 12,
                                              ),
                                              child: Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '${index + 1}. ',
                                                    style: const TextStyle(
                                                      fontSize: 15,
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: Text(
                                                      step.toString(),
                                                      style: TextStyle(
                                                        fontSize: 15,
                                                        color: Colors
                                                            .grey
                                                            .shade600,
                                                        height: 1.4,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),

                      const SizedBox(height: 15),
                      Row(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Ingredients",
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                "How many servings?",
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          QuantityIncrementDecrement(
                            currentNumber: quantityProvider.currentnumber,
                            onAdd: () => quantityProvider.increaseQuantity(),
                            onRemove: () => quantityProvider.decreaseQuantity(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      //list of ingredients
                      Column(
                        children: [
                          Row(
                            children: [
                              // //ing images
                              // Column(
                              //   children: widget
                              //       .documentSnapshot['ingredientsImage']
                              //       .map<Widget>(
                              //         (imageUrl) => Container(
                              //           height: 60,
                              //           width: 60,
                              //           margin: EdgeInsets.only(bottom: 10),
                              //           decoration: BoxDecoration(
                              //             borderRadius: BorderRadius.circular(
                              //               20,
                              //             ),
                              //             image: DecorationImage(
                              //               fit: BoxFit.cover,
                              //               image: NetworkImage(imageUrl),
                              //             ),
                              //           ),
                              //         ),
                              //       )
                              //       .toList(),
                              // ),
                              // ing name. Long names wrap to a second line
                              // instead of running off the screen.
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: widget
                                      .documentSnapshot['ingredientsName']
                                      .map<Widget>(
                                        (ingredient) => SizedBox(
                                          height: 60,
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              ingredient,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 16,
                                                color: Colors.grey.shade600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),

                              // ing amount
                              const SizedBox(width: 12),
                              Column(
                                children: quantityProvider
                                    .updateIngredientAmounts
                                    .map<Widget>(
                                      (amount) => SizedBox(
                                        height: 60,
                                        child: Center(
                                          child: Text(
                                            "$amount g",
                                            style: TextStyle(
                                              fontSize: 16,
                                              color: Colors.grey.shade600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 40),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // for back button and notification
          Positioned(
            top: MediaQuery.paddingOf(context).top + 16,
            left: 10,
            right: 10,
            child: Row(
              children: [
                MyIconButton(
                  icon: Icons.arrow_back_ios_new,
                  pressed: () {
                    context.read<QuantityProvider>().resetQuantity();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void dispose() {
    _scrollController.dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  FloatingActionButton startCookingandFavoriteButton(
    FavoriteProvider provider,
  ) {
    return FloatingActionButton.extended(
      onPressed: null,
      backgroundColor: Colors.white.withOpacity(0.8),
      elevation: 0,
      label: Row(
        children: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kprimaryColor,
              padding: EdgeInsets.symmetric(
                horizontal: ((MediaQuery.sizeOf(context).width - 318) / 2)
                    .clamp(12.0, 100.0),
                vertical: 13,
              ),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  settings: const RouteSettings(name: '/cooking-steps'),
                  builder: (context) =>
                      StepScreen(documentSnapshot: widget.documentSnapshot),
                ),
              );
            },
            child: Text(
              "Start Cooking",
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withOpacity(0),
              shape: CircleBorder(
                side: BorderSide(color: Colors.grey.shade300, width: 2),
              ),
            ),
            onPressed: () async {
              await provider.toggleFavorite(widget.documentSnapshot);
              if (mounted && provider.error != null)
                showMessage(context, provider.error!);
            },
            icon: Icon(
              provider.isExist(widget.documentSnapshot)
                  ? Iconsax.heart5
                  : Iconsax.heart,
              color: provider.isExist(widget.documentSnapshot)
                  ? Colors.red
                  : Colors.black,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            tooltip: 'Save to collection',
            style: IconButton.styleFrom(
              backgroundColor: Colors.transparent,
              shape: CircleBorder(
                side: BorderSide(color: Colors.grey.shade300, width: 2),
              ),
            ),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              backgroundColor: Colors.white,
              builder: (_) =>
                  CollectionPickerSheet(recipeId: widget.documentSnapshot.id),
            ),
            icon: const Icon(Iconsax.folder_add, color: Colors.black, size: 20),
          ),
        ],
      ),
    );
  }
}
