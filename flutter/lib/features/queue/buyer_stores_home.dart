import 'package:flutter/material.dart';

import '../../core/i18n/strings.dart';
import '../../core/theme/app_shapes.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/status_colors.dart';
import '../../core/widgets/offline_notice.dart';
import '../../domain/models/store_list_entry.dart';
import '../../domain/models/store_model.dart';
import '../auth/current_user.dart';
import '../locations/location_logic.dart';
import 'purchase_flow.dart';
import 'queue_controller.dart';
import 'store_details_screen.dart';

/// The buyer's home: one list with filters. The first (and default) filter is
/// the bakeries the buyer bought from lately, then "all", then one chip per
/// governorate; open bakeries come first. Each card buys a bag in one tap
/// (straight to payment) or opens the bakery.
class BuyerStoresHome extends StatefulWidget {
  const BuyerStoresHome({
    super.key,
    required this.controller,
    required this.currentUser,
  });

  final QueueController controller;
  final CurrentUser currentUser;

  @override
  State<BuyerStoresHome> createState() => _BuyerStoresHomeState();
}

class _BuyerStoresHomeState extends State<BuyerStoresHome> {
  /// null = all governorates.
  String? _governorate;

  /// The "my bakeries" filter, on by default; ignored while the buyer has no
  /// bakery of their own yet (then the list is simply everything).
  bool _mine = true;

  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    widget.controller.watchStoreListFor(widget.currentUser.id);
  }

  void _buy(StoreListEntry entry) => startPurchase(
    context,
    controller: widget.controller,
    currentUser: widget.currentUser,
    storeId: entry.store.id,
  );

  void _open(StoreListEntry entry) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => StoreDetailsScreen(
        controller: widget.controller,
        currentUser: widget.currentUser,
        entry: entry,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                if (widget.controller.storeListFailed) {
                  return SingleChildScrollView(
                    child: OfflineNotice(
                      onRetry: () => widget.controller.watchStoreListFor(
                        widget.currentUser.id,
                      ),
                    ),
                  );
                }
                if (!widget.controller.storeListLoaded) {
                  return const Center(child: CircularProgressIndicator());
                }
                final all = widget.controller.storeList
                    .where((e) => !e.store.isArchived)
                    .toList();
                final mine = recentBakeries(all);
                final present = [
                  for (final g in governorates)
                    if (all.any((e) => governorateOf(e.store) == g)) g,
                ];
                final showMine = _mine && mine.isNotEmpty;
                final selected = showMine || !present.contains(_governorate)
                    ? null
                    : _governorate;
                final q = _query.trim();
                final shown = sortByOpenness(
                  (showMine ? mine : all)
                      .where(
                        (e) =>
                            (selected == null ||
                                governorateOf(e.store) == selected) &&
                            (q.isEmpty ||
                                e.store.name.contains(q) ||
                                e.store.area.contains(q)),
                      )
                      .toList(),
                );

                return RefreshIndicator(
                  onRefresh: widget.controller.refreshAll,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.xl,
                    ),
                    children: [
                      if (widget.controller.storeListStale) ...[
                        StaleListBanner(
                          onRefresh: () => widget.controller.watchStoreListFor(
                            widget.currentUser.id,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      Text(
                        showMine ? 'نقاطي' : 'كل نقاط التوزيع',
                        style: textTheme.titleLarge,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        key: const Key('store-search'),
                        controller: _search,
                        onChanged: (value) => setState(() => _query = value),
                        decoration: InputDecoration(
                          hintText: Strings.storeSearchHint,
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'مسح البحث',
                                  onPressed: () => setState(() {
                                    _search.clear();
                                    _query = '';
                                  }),
                                  icon: const Icon(Icons.close),
                                ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (present.isNotEmpty || mine.isNotEmpty)
                        SizedBox(
                          height: 48,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              if (mine.isNotEmpty)
                                _GovChip(
                                  key: const Key('filter-mine'),
                                  label: 'نقاطي',
                                  selected: showMine,
                                  onSelected: () => setState(() {
                                    _mine = true;
                                    _governorate = null;
                                  }),
                                ),
                              _GovChip(
                                label: 'الكل',
                                selected: !showMine && selected == null,
                                onSelected: () => setState(() {
                                  _mine = false;
                                  _governorate = null;
                                }),
                              ),
                              for (final g in present)
                                _GovChip(
                                  label: g,
                                  selected: selected == g,
                                  onSelected: () => setState(() {
                                    _mine = false;
                                    _governorate = g;
                                  }),
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: AppSpacing.sm),
                      if (shown.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Text(
                            q.isNotEmpty
                                ? Strings.noMatchingStores
                                : Strings.noStores,
                            textAlign: TextAlign.center,
                            style: textTheme.bodyLarge,
                          ),
                        ),
                      for (final entry in shown) ...[
                        BakeryCard(
                          entry: entry,
                          onBuy: () => _buy(entry),
                          onOpen: () => _open(entry),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Up to five bakeries the buyer has bought from (or has an order at today),
/// most recent first.
List<StoreListEntry> recentBakeries(List<StoreListEntry> entries) {
  final familiar = entries.where((e) => e.isFamiliar).toList()
    ..sort((a, b) {
      final byDate = (b.lastPurchaseDate ?? '').compareTo(
        a.lastPurchaseDate ?? '',
      );
      return byDate != 0 ? byDate : a.store.name.compareTo(b.store.name);
    });
  return familiar.take(5).toList();
}

/// Bakeries that can sell right now first, then the ones that are open but out
/// of bags or paused, then the closed ones; by name inside each group.
List<StoreListEntry> sortByOpenness(List<StoreListEntry> entries) {
  int rank(StoreModel s) => s.isAvailable ? 0 : (s.isOpen ? 1 : 2);
  return [...entries]..sort((a, b) {
    final byRank = rank(a.store).compareTo(rank(b.store));
    return byRank != 0 ? byRank : a.store.name.compareTo(b.store.name);
  });
}

class _GovChip extends StatelessWidget {
  const _GovChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
    child: FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
      showCheckmark: false,
    ),
  );
}

/// One bakery: the whole card opens its details; name, place and status on
/// top, bags left and hours on one wrapping line, then the one main action.
/// Status reads as icon + word, never as colour alone.
/// Shown above the saved bakery list when the server could not be reached.
class StaleListBanner extends StatelessWidget {
  const StaleListBanner({super.key, required this.onRefresh});

  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final status = StatusColors.of(context);
    return Card.filled(
      color: status.warningContainer,
      // cardTheme.shape carries the outline; a filled card passes its own.
      shape: const RoundedRectangleBorder(borderRadius: AppShapes.large),
      // The action sits under the text, not as `trailing`: at 2x text a
      // trailing button squeezes the title to one word per line.
      child: Column(
        children: [
          ListTile(
            iconColor: status.onWarningContainer,
            textColor: status.onWarningContainer,
            leading: const Icon(Icons.cloud_off_outlined),
            title: const Text(
              'لا يوجد اتصال. نعرض آخر قائمة محفوظة وقد تكون قديمة.',
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 8, bottom: 4),
              child: TextButton(
                onPressed: onRefresh,
                child: const Text('تحديث'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class BakeryCard extends StatelessWidget {
  const BakeryCard({
    super.key,
    required this.entry,
    required this.onBuy,
    required this.onOpen,
  });

  final StoreListEntry entry;
  final VoidCallback onBuy;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final store = entry.store;
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final scheme = theme.colorScheme;
    final ok = store.isAvailable;
    final label = ok
        ? 'مفتوح'
        : store.isPaused
        ? Strings.storePausedBadge
        : store.isOpen
        ? Strings.soldOut
        : Strings.storeClosedBadge;

    final colors = StatusColors.of(context);
    final tone = ok
        ? colors.onSuccessContainer
        : store.isOpen && !store.isPaused
        ? scheme.error
        : scheme.onSurfaceVariant;
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final reserve = FilledButton(
      onPressed: ok ? onBuy : null,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: const StadiumBorder(),
        textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      child: const Text(Strings.reserveBagButton),
    );

    // One compact row: the card itself opens the details, the pill books.
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.storefront_outlined,
                      size: 22,
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          store.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            // Dot plus word: colour is never the only signal.
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: tone,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              label,
                              style: textTheme.bodySmall?.copyWith(
                                color: tone,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (store.area.isNotEmpty)
                              Flexible(
                                child: Text(
                                  ' · ${store.area}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (!stacked) ...[const SizedBox(width: 8), reserve],
                ],
              ),
              // Large text would squeeze the pill beside the name.
              if (stacked) ...[const SizedBox(height: 12), reserve],
            ],
          ),
        ),
      ),
    );
  }
}
