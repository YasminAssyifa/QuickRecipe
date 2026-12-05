import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:quick_recipe/utils/constants.dart';
import 'package:quick_recipe/widgets/my_icon_button.dart';
import 'package:quick_recipe/screens/profile_screen.dart';
import 'package:provider/provider.dart';

import 'package:quick_recipe/widgets/shared_widgets.dart';
import 'package:quick_recipe/services/recipe_admin_repository.dart';
import 'package:quick_recipe/screens/admin_recipe_list_screen.dart';
import 'package:quick_recipe/screens/admin_add_recipe_screen.dart';

class AdminMainScreen extends StatefulWidget {
  const AdminMainScreen({super.key});

  @override
  State<AdminMainScreen> createState() => _AdminMainScreenState();
}

class _AdminMainScreenState extends State<AdminMainScreen> {
  static const _insightIcons = {
    InsightKind.category: Iconsax.chart,
    InsightKind.mostSaved: Iconsax.heart,
    InsightKind.unsaved: Iconsax.bookmark,
    InsightKind.incomplete: Iconsax.info_circle,
  };

  RecipeAdminRepository? _repo;
  late Future<DashboardData> _data;

  @override
  void initState() {
    super.initState();
    _repo = context.read<RecipeAdminRepository?>();
    _data = _load();
  }

  Future<DashboardData> _load() async {
    final repo = _repo;
    if (repo == null) {
      throw StateError('Sign in as an admin to see the dashboard.');
    }
    return repo.dashboard();
  }

  Future<void> _reload() async {
    setState(() {
      _data = _load();
    });
    try {
      await _data;
    } catch (_) {
      // The dashboard shows the error with a retry button.
    }
  }

  /// Whether tapping [insight] has something to show.
  bool _opens(DashboardInsight insight) => insight.kind == InsightKind.category
      ? insight.category != null
      : insight.recipeIds.isNotEmpty;

  /// Opens the recipes behind an insight, then refreshes the numbers.
  Future<void> _open(DashboardInsight insight) async {
    final repo = _repo;
    if (repo == null) return;
    Widget? screen;
    switch (insight.kind) {
      case InsightKind.mostSaved:
        try {
          final recipe = await repo.recipe(insight.recipeIds.first);
          if (!mounted) return;
          if (recipe == null) {
            showMessage(
              context,
              'This recipe is no longer available.',
              isError: true,
            );
            _reload();
            return;
          }
          screen = AdminAddRecipeScreen(recipe: recipe);
        } catch (error) {
          if (mounted) showMessage(context, messageFor(error), isError: true);
          return;
        }
      case InsightKind.category:
        screen = AdminRecipeListScreen(
          filter: RecipeListFilter(
            '${insight.category} recipes',
            category: insight.category,
          ),
        );
      case InsightKind.unsaved:
        screen = AdminRecipeListScreen(
          filter: RecipeListFilter(
            'No favorites yet',
            recipeIds: insight.recipeIds.toSet(),
          ),
        );
      case InsightKind.incomplete:
        screen = const AdminRecipeListScreen(
          filter: RecipeListFilter('Incomplete recipes', incomplete: true),
        );
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen!),
    );
    if (mounted) _reload();
  }

  // Overview statistics, or a dash while they load
  List<Map<String, dynamic>> _overview(DashboardData? data) => [
    {'title': 'Recipes', 'value': data?.recipes, 'icon': Iconsax.book_1},
    {
      'title': 'Categories',
      'value': data?.categories,
      'icon': Iconsax.category,
    },
    {'title': 'Users', 'value': data?.users, 'icon': Iconsax.profile_2user},
    {
      'title': 'New this week',
      'value': data?.newThisWeek,
      'icon': Iconsax.trend_up,
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kbackgroundColor,
      body: SafeArea(
        child: FutureBuilder<DashboardData>(
          future: _data,
          builder: (context, snapshot) {
            final data = snapshot.data;
            final overviewData = _overview(data);
            return RefreshIndicator(
              onRefresh: _reload,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 15,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Admin Dashboard',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              height: 1.2,
                            ),
                          ),
                        ),
                        MyIconButton(
                          icon: Iconsax.profile_circle,
                          pressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const ProfileScreen(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 25),

                    // Welcome banner
                    _buildWelcomeBanner(context),

                    const SizedBox(height: 28),

                    // Overview
                    _buildSectionTitle('Overview'),
                    const SizedBox(height: 14),

                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: overviewData.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                            childAspectRatio: 1.45,
                          ),
                      itemBuilder: (context, index) {
                        final item = overviewData[index];

                        return _buildOverviewCard(
                          title: item['title'],
                          value: '${item['value'] ?? '-'}',
                          icon: item['icon'],
                        );
                      },
                    ),

                    const SizedBox(height: 28),

                    // Insights
                    _buildSectionTitle('Insights'),
                    const SizedBox(height: 14),

                    if (snapshot.hasError)
                      FeedbackPanel(
                        title: 'Unable to load dashboard',
                        message: messageFor(snapshot.error!),
                        action: 'Try again',
                        onAction: _reload,
                        icon: Icons.wifi_off,
                      )
                    else if (data == null)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    else
                      ...data.insights.map(
                        (insight) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _buildInsightCard(
                            title: insight.title,
                            description: insight.description,
                            icon: _insightIcons[insight.kind]!,
                            onTap: _opens(insight)
                                ? () => _open(insight)
                                : null,
                          ),
                        ),
                      ),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // Welcome banner
  Widget _buildWelcomeBanner(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: kBannerColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Keep the catalog fresh\nand complete!',
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.bold,
              color: Colors.white,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Manage your recipes and keep everything organized.',
            style: TextStyle(fontSize: 13, color: Colors.white, height: 1.4),
          ),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AdminRecipeListScreen(),
                ),
              );
              if (mounted) _reload();
            },
            icon: const Icon(Iconsax.add, size: 18),
            label: const Text('Manage recipes'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: kBannerColor,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Section title
  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
    );
  }

  // Overview card
  Widget _buildOverviewCard({
    required String title,
    required String value,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Centered overview icon
          SizedBox(
            width: 28,
            height: 28,
            child: Center(child: Icon(icon, color: kprimaryColor, size: 23)),
          ),

          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Insights card
  Widget _buildInsightCard({
    required String title,
    required String description,
    required IconData icon,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Centered insight icon
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF7F4EF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: kprimaryColor, size: 23),
            ),

            const SizedBox(width: 13),

            // Insight title and description
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),

            // Right arrow, only when the card opens something
            if (onTap != null) ...[
              const SizedBox(width: 8),
              Icon(
                Iconsax.arrow_right_3,
                color: Colors.grey.shade500,
                size: 23,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
