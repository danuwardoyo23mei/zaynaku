import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/providers/app_providers.dart';
import '../../features/achievements/domain/achievement_calculator.dart';
import '../transactions/quick_input_sheet.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({
    super.key,
    required this.navigationShell,
  });

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  StreamSubscription<String>? _billTapSub;
  StreamSubscription<void>? _quickInputTapSub;
  bool _handledLaunch = false;
  bool _syncingAchievements = false;
  (String, List<AchievementEvaluation>)? _queuedAchievements;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final notif = ref.read(notificationServiceProvider);
    _billTapSub = notif.billTapStream.listen((billInstanceId) {
      unawaited(_openPreFilledBillQuickInput(billInstanceId));
    });
    _quickInputTapSub = notif.quickInputTapStream.listen((_) {
      if (mounted) _openQuickInput(context);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_handledLaunch) return;
      _handledLaunch = true;
      final launchBillId = ref.read(launchBillInstanceIdProvider);
      if (launchBillId != null && launchBillId.isNotEmpty) {
        ref.read(launchBillInstanceIdProvider.notifier).state = null;
        unawaited(_openPreFilledBillQuickInput(launchBillId));
        return;
      }
      if (ref.read(launchQuickInputProvider)) {
        ref.read(launchQuickInputProvider.notifier).state = false;
        _openQuickInput(context);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(syncServiceProvider).syncNow());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _billTapSub?.cancel();
    _quickInputTapSub?.cancel();
    super.dispose();
  }

  Future<void> _openPreFilledBillQuickInput(String billInstanceId) async {
    final bill = await ref
        .read(appDatabaseProvider)
        .billDao
        .getBillInstanceById(billInstanceId);
    if (!mounted || bill == null) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => QuickInputSheet(
        billInstanceId: bill.id,
        initialAmount: bill.estimatedAmount,
        initialCategoryId: bill.categoryId,
        initialNote: bill.title,
      ),
    );
  }

  void _openQuickInput(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const QuickInputSheet(),
    );
  }

  Future<void> _syncAchievementsAndCelebrate(
    String householdId,
    List<AchievementEvaluation> evaluations,
  ) async {
    if (_syncingAchievements) {
      _queuedAchievements = (householdId, evaluations);
      return;
    }
    _syncingAchievements = true;

    try {
      var currentHouseholdId = householdId;
      var currentEvaluations = evaluations;

      while (true) {
        final db = ref.read(appDatabaseProvider);
        final unlocked = await db.achievementDao.syncEvaluatedAchievements(
          householdId: currentHouseholdId,
          evaluations: currentEvaluations,
        );

        if (unlocked.isNotEmpty) {
          final prefs = await db.achievementDao.getNotificationPreferences();
          if (prefs.celebrationEnabled) {
            final first = unlocked.first;
            await ref
                .read(notificationServiceProvider)
                .showCelebrationNotification(first);

            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Hebat! Target "${first.title}" tercapai!'),
                ),
              );
            }
          }
        }

        final queued = _queuedAchievements;
        _queuedAchievements = null;
        if (queued == null) break;
        currentHouseholdId = queued.$1;
        currentEvaluations = queued.$2;
      }
    } catch (e) {
      debugPrint('syncAchievementsAndCelebrate error: $e');
    } finally {
      _syncingAchievements = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final householdId = ref.watch(activeHouseholdIdProvider).valueOrNull;
    final hasCategories = ref.watch(categorySpendingProvider).hasValue;
    final hasIncomes = ref.watch(incomeEntriesProvider).hasValue;
    ref.watch(billInstancesProvider);

    ref.listen<List<AchievementEvaluation>>(
      achievementEvaluationsProvider,
      (_, next) {
        if (householdId != null && hasCategories && hasIncomes) {
          unawaited(_syncAchievementsAndCelebrate(householdId, next));
        }
      },
    );

    return Scaffold(
      body: widget.navigationShell,
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openQuickInput(context),
        tooltip: 'Catat Cepat',
        child: const Icon(Icons.add_rounded, size: 28),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        onDestinationSelected: (index) {
          widget.navigationShell.goBranch(
            index,
            initialLocation: index == widget.navigationShell.currentIndex,
          );
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Beranda',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet_rounded),
            label: 'Anggaran',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: 'Tagihan',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded),
            label: 'Laporan',
          ),
        ],
      ),
    );
  }
}
