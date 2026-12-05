import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

import 'package:quick_recipe/utils/constants.dart';
import 'package:quick_recipe/providers/profile_provider.dart';

String messageFor(Object error) =>
    error is StateError ? error.message.toString() : accountError(error);
// void showMessage(BuildContext context, String message) =>
//     ScaffoldMessenger.of(context)
//         .showSnackBar(SnackBar(content: Text(message)));

void showMessage(
  BuildContext context,
  String message, {
  bool isError = false,
}) =>
    // A new message replaces the previous one instead of waiting behind it.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(messageSnackBar(message, isError: isError));

/// The app's message style, for showing a message after the screen that
/// asked for it has closed.
SnackBar messageSnackBar(String message, {bool isError = false}) => SnackBar(
  // content: Text(message),
  backgroundColor: isError ? Colors.red : Colors.green,
  behavior: SnackBarBehavior.floating,
  shape: RoundedRectangleBorder(
    borderRadius: BorderRadiusGeometry.circular(15),
  ),
  duration: const Duration(seconds: 3),
  content: TweenAnimationBuilder<double>(
    tween: Tween(begin: 0.0, end: 1.0),
    duration: const Duration(milliseconds: 500),
    curve: Curves.easeOutCubic,
    builder: (context, value, child) {
      return Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - value)), // Slight upward slide
          child: child,
        ),
      );
    },
    child: Text(message),
  ),
);

/// Asks before removing [name]. The default text is for deleting data;
/// pass [title], [message] and [action] for lighter actions such as removing
/// a favorite.
Future<bool> confirmRemoval(
  BuildContext context,
  String name, {
  String title = 'Delete item?',
  String? message,
  String action = 'Delete',
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          elevation: 8,
          backgroundColor: Colors.transparent,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 30),
                padding: const EdgeInsets.fromLTRB(21, 54, 21, 21),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 10),

                    Text(
                      message ??
                          'Are you sure you want to delete "$name"? '
                              'This action cannot be undone.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Colors.black54,
                      ),
                    ),

                    const SizedBox(height: 22),

                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              Navigator.of(dialogContext).pop(false);
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.grey.shade600,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),

                        const SizedBox(width: 12),

                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {
                              Navigator.of(dialogContext).pop(true);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(action),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Floating icon
              const CircleAvatar(
                radius: 35,
                backgroundColor: Colors.red,
                child: Icon(
                  Icons.delete_outline_rounded,
                  color: Colors.white,
                  size: 40,
                ),
              ),
            ],
          ),
        );
      },
    ) ??
    false;

class PrimaryAction extends StatelessWidget {
  const PrimaryAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 52,
    child: ElevatedButton(
      onPressed: busy ? null : onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: kprimaryColor,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: busy
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(
              label,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
    ),
  );
}

InputDecoration fieldStyle(String label, {String? hint}) => InputDecoration(
  labelText: label,
  hintText: hint,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
);

/// A network photo decoded at about the size it is shown instead of its
/// full resolution, which keeps long recipe lists light on memory.
ImageProvider listImage(BuildContext context, String url, double width) =>
    ResizeImage(
      NetworkImage(url),
      width: (width * MediaQuery.devicePixelRatioOf(context)).round(),
    );

/// A recipe photo on a white box, which shows while the photo loads, with a
/// grey image icon when the photo cannot be loaded.
class RecipePhoto extends StatelessWidget {
  const RecipePhoto({
    super.key,
    required this.image,
    required this.height,
    this.width = double.infinity,
    this.radius = 0,
  });
  final ImageProvider image;
  final double height, width, radius;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Container(
      width: width,
      height: height,
      color: Colors.white,
      child: Image(
        image: image,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Center(
          child: Icon(Iconsax.gallery_slash, color: Colors.grey),
        ),
      ),
    ),
  );
}

class FeedbackPanel extends StatelessWidget {
  const FeedbackPanel({
    super.key,
    required this.title,
    required this.message,
    required this.action,
    required this.onAction,
    this.icon = Icons.kitchen_outlined,
  });
  final String title, message, action;
  final VoidCallback onAction;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: kBannerColor, size: 48),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 20),
        PrimaryAction(label: action, onPressed: onAction),
      ],
    ),
  );
}

class LoadPanel<T> extends StatelessWidget {
  const LoadPanel({
    super.key,
    required this.future,
    required this.retry,
    required this.builder,
  });
  final Future<T> future;
  final VoidCallback retry;
  final Widget Function(T) builder;
  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: CircularProgressIndicator(),
          ),
        );
      }
      if (snapshot.hasError) {
        return SingleChildScrollView(
          child: FeedbackPanel(
            title: 'Unable to load',
            message: messageFor(snapshot.error!),
            action: 'Try again',
            onAction: retry,
            icon: Icons.wifi_off,
          ),
        );
      }
      return builder(snapshot.data as T);
    },
  );
}

/// [LoadPanel] for data that keeps updating, such as the fridge.
class StreamPanel<T> extends StatelessWidget {
  const StreamPanel({
    super.key,
    required this.stream,
    required this.retry,
    required this.builder,
  });
  final Stream<T> stream;
  final VoidCallback retry;
  final Widget Function(T) builder;
  @override
  Widget build(BuildContext context) => StreamBuilder<T>(
    stream: stream,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return SingleChildScrollView(
          child: FeedbackPanel(
            title: 'Unable to load',
            message: messageFor(snapshot.error!),
            action: 'Try again',
            onAction: retry,
            icon: Icons.wifi_off,
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: CircularProgressIndicator(),
          ),
        );
      }
      return builder(snapshot.data as T);
    },
  );
}

Future<bool?> showCustomDialog({
  required BuildContext context,
  required String title,
  required Widget content,
  IconData icon = Icons.help_outline_rounded,
  Color iconColor = kprimaryColor,
  String cancelText = 'Cancel',
  String confirmText = 'Confirm',
  Color? confirmColor,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      elevation: 8,
      backgroundColor: Colors.transparent,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 30),
            padding: const EdgeInsets.fromLTRB(21, 54, 21, 21),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                content,
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.grey.shade600,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(cancelText),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: confirmColor ?? iconColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(confirmText),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          CircleAvatar(
            radius: 35,
            backgroundColor: Colors.white,
            child: Icon(icon, color: iconColor, size: 50),
          ),
        ],
      ),
    ),
  );
}

// Future<bool?> showCustomDialog({
//   required BuildContext context,
//   required String title,
//   required Widget content,
//   String cancelText = 'Cancel',
//   String confirmText = 'Confirm',
// }) {
//   return showDialog<bool>(
//     context: context,
//     builder: (dialogContext) => AlertDialog(
//       backgroundColor: kbackgroundColor,
//       shape: RoundedRectangleBorder(
//         borderRadius: BorderRadius.circular(16),
//       ),
//       title: Text(
//         title,
//         style: const TextStyle(
//           fontSize: 20,
//           fontWeight: FontWeight.bold,
//         ),
//       ),
//       content: content,
//       actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
//       actions: [
//         TextButton(
//           onPressed: () => Navigator.pop(dialogContext, false),
//           child: Text(
//             cancelText,
//             style: TextStyle(color: Colors.grey.shade600),
//           ),
//         ),
//         ElevatedButton(
//           onPressed: () => Navigator.pop(dialogContext, true),
//           style: ElevatedButton.styleFrom(
//             backgroundColor: kprimaryColor,
//             foregroundColor: Colors.white,
//             shape: RoundedRectangleBorder(
//               borderRadius: BorderRadius.circular(10),
//             ),
//           ),
//           child: Text(confirmText),
//         ),
//       ],
//     ),
//   );
// }
