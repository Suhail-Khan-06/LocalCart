import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/widgets/states.dart';
import '../../addresses/application/address_providers.dart';
import '../../addresses/presentation/address_picker.dart';
import '../../auth/application/session.dart';
import '../../notifications/presentation/notification_bell.dart';
import '../application/catalog_providers.dart';
import '../domain/catalog_models.dart';
import 'widgets/catalog_widgets.dart';
import 'widgets/product_card.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String? _category;

  Future<void> _refresh() async {
    ref.invalidate(storesProvider);
    ref.invalidate(categoriesProvider);
    await ref.read(currentStoreProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    final storeAsync = ref.watch(currentStoreProvider);
    final user = ref.watch(maybeCurrentUserProvider);
    if (user == null) return const Scaffold(); // signing out: the router is about to redirect

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: storeAsync.when(
          loading: () => const _HomeSkeleton(),
          error: (e, _) => ErrorView(error: e, onRetry: _refresh),
          data: (store) {
            if (store == null) {
              return const EmptyState(icon: Icons.store_mall_directory_outlined, title: 'No stores yet', message: 'Stores in your area will appear here.');
            }
            return RefreshIndicator(
              onRefresh: _refresh,
              child: _HomeBody(
                store: store,
                greeting: 'Hi ${user.firstName}',
                category: _category,
                onCategory: (c) => setState(() => _category = c),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: const CartBar(),
    );
  }
}

class _HomeBody extends ConsumerWidget {
  const _HomeBody({required this.store, required this.greeting, required this.category, required this.onCategory});
  final Store store;
  final String greeting;
  final String? category;
  final ValueChanged<String?> onCategory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ProductQuery(storeId: store.id, category: category);
    final products = ref.watch(productListProvider(query));
    final featured = ref.watch(productListProvider(ProductQuery(storeId: store.id, featuredOnly: true)));
    final address = ref.watch(defaultAddressProvider);
    final width = MediaQuery.sizeOf(context).width;

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 600) ref.read(productListProvider(query).notifier).loadMore();
        return false;
      },
      child: CustomScrollView(
        slivers: [
          // ---- Header: delivery address + actions ----
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.xs, 0),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Radii.sm),
                      onTap: () => showAddressPicker(context, ref),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: Space.xxs),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(greeting.toUpperCase(), style: AppText.overline),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                const Icon(Icons.location_on_rounded, size: 18, color: AppColors.brand),
                                const SizedBox(width: 2),
                                Flexible(
                                  child: Text(
                                    address == null ? 'Add a delivery address' : '${address.label} · ${address.shortLine}',
                                    style: AppText.bodyStrong,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const NotificationBell(),
                  const CartIconButton(),
                ],
              ),
            ),
          ),
          // ---- Store + search ----
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, 0),
              child: Column(
                children: [
                  StoreHeader(store: store, onChange: () => showStorePicker(context, ref)),
                  const SizedBox(height: Space.sm),
                  Material(
                    color: AppColors.surface,
                    shape: RoundedRectangleBorder(borderRadius: Radii.button, side: const BorderSide(color: AppColors.line)),
                    child: InkWell(
                      borderRadius: Radii.button,
                      onTap: () => context.go('/search'),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: Space.md, vertical: 13),
                        child: Row(
                          children: [
                            Icon(Icons.search_rounded, color: AppColors.inkTertiary),
                            SizedBox(width: Space.sm),
                            Text('Search milk, bread, dal…', style: TextStyle(fontFamily: 'Inter', fontSize: 15, color: AppColors.inkTertiary)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!store.isOpen)
            SliverToBoxAdapter(
              child: Container(
                margin: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, 0),
                padding: const EdgeInsets.all(Space.sm),
                decoration: BoxDecoration(color: AppColors.warningSoft, borderRadius: BorderRadius.circular(Radii.sm)),
                child: Text('${store.name} is closed right now. You can browse, but checkout opens when the store does.',
                    style: AppText.small.copyWith(color: AppColors.warning)),
              ),
            ),
          // ---- Featured ----
          if (category == null && (featured.value?.items.isNotEmpty ?? false)) ...[
            const SliverToBoxAdapter(child: SectionTitle('Picked for you')),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 268,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Space.md),
                  itemCount: featured.value!.items.length,
                  separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
                  itemBuilder: (_, i) => SizedBox(width: 164, child: ProductCard(product: featured.value!.items[i])),
                ),
              ),
            ),
          ],
          // ---- Categories + grid ----
          const SliverToBoxAdapter(child: SectionTitle('Shop by category')),
          SliverToBoxAdapter(child: CategoryChips(selected: category, onSelected: onCategory)),
          const SliverToBoxAdapter(child: SizedBox(height: Space.sm)),
          ...products.when(
            loading: () => [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Space.md),
                sliver: SliverGrid(
                  gridDelegate: productGridDelegate(width),
                  delegate: SliverChildBuilderDelegate((_, _) => const ProductCardSkeleton(), childCount: 4),
                ),
              ),
            ],
            error: (e, _) => [SliverToBoxAdapter(child: ErrorView(error: e, onRetry: () => ref.invalidate(productListProvider(query))))],
            data: (state) => [
              if (state.items.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: Space.xl),
                    child: EmptyState(icon: Icons.inventory_2_outlined, title: 'Nothing here yet', message: 'Try another category.'),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.md),
                  sliver: SliverGrid(
                    gridDelegate: productGridDelegate(width),
                    delegate: SliverChildBuilderDelegate((_, i) => ProductCard(product: state.items[i]), childCount: state.items.length),
                  ),
                ),
              if (state.loadingMore)
                const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(Space.md), child: Center(child: CircularProgressIndicator()))),
              if (state.loadMoreError != null)
                SliverToBoxAdapter(
                  child: ErrorView(error: state.loadMoreError!, compact: true, onRetry: () => ref.read(productListProvider(query).notifier).loadMore()),
                ),
            ],
          ),
          const SliverToBoxAdapter(child: SizedBox(height: Space.xl)),
        ],
      ),
    );
  }
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    return Pulse(
      child: ListView(
        padding: const EdgeInsets.all(Space.md),
        children: [
          const SkeletonBox(width: 90, height: 10),
          const SizedBox(height: Space.xs),
          const SkeletonBox(width: 220, height: 18),
          const SizedBox(height: Space.md),
          const SkeletonBox(height: 68, radius: Radii.md),
          const SizedBox(height: Space.sm),
          const SkeletonBox(height: 48, radius: Radii.md),
          const SizedBox(height: Space.lg),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: productGridDelegate(MediaQuery.sizeOf(context).width),
            itemCount: 4,
            itemBuilder: (_, _) => const SkeletonBox(radius: Radii.md),
          ),
        ],
      ),
    );
  }
}
