import 'package:quick_recipe/screens/collection_screens.dart';
import 'package:quick_recipe/widgets/shared_widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:quick_recipe/utils/constants.dart';
import 'package:quick_recipe/widgets/food_items_display.dart';
import 'package:quick_recipe/widgets/my_icon_button.dart';

class ViewAllItems extends StatefulWidget {
  const new({super.key});

  @override
  State<ViewAllItems> createState() => _ViewAllItemsState();
}

class _ViewAllItemsState extends State<ViewAllItems> {
  final CollectionReference completeApp = FirebaseFirestore.instance.collection(
    "Complete-Flutter-App",
  );
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kbackgroundColor,
      appBar: AppBar(
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 50,
        backgroundColor: kbackgroundColor,
        automaticallyImplyLeading: false,
        actions: [
          SizedBox(width: 15),
          MyIconButton(
            icon: Icons.arrow_back_ios_new,
            pressed: () {
              Navigator.pop(context);
            },
          ),
          Spacer(),
          Text(
            "All recipes",
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          Spacer(),
          MyIconButton(
            icon: Icons.folder_outlined,
            pressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CollectionsScreen()),
            ),
          ),
          SizedBox(width: 15),
        ],
      ),
      body: Padding(
        padding: EdgeInsets.only(left: 14, right: 5),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Expanded(
              child: StreamBuilder(
                stream: completeApp.snapshots(),
                builder: (context, AsyncSnapshot<QuerySnapshot> streamSnapshot) {
                  if (streamSnapshot.hasError)
                    return FeedbackPanel(
                      title: 'Unable to load recipes',
                      message: 'Check your connection and try again.',
                      action: 'Try again',
                      onAction: () => setState(() {}),
                    );
                  if (streamSnapshot.hasData) {
                    if (streamSnapshot.data!.docs.isEmpty)
                      return FeedbackPanel(
                        title: 'No recipes available',
                        message: 'Please refresh or come back after recipes have been added.',
                        action: 'Refresh',
                        onAction: () => setState(() {}),
                      );
                    // A scrolling grid builds only the visible cards instead
                    // of every recipe at once.
                    return GridView.builder(
                      itemCount: streamSnapshot.data!.docs.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        childAspectRatio: 0.78,
                      ),
                      itemBuilder: ((context, index) {
                        final DocumentSnapshot documentSnapshot =
                            streamSnapshot.data!.docs[index];
                        return Column(
                          children: [
                            FoodItemsDisplay(
                              documentSnapshot: documentSnapshot,
                            ),
                          ],
                        );
                      }),
                    );
                  }
                  return Center(child: CircularProgressIndicator());
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
