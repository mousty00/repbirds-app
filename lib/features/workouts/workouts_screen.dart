import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/ui.dart';
import '../../data/providers.dart';
import '../../models/workout.dart';
import '../auth/session.dart';
import '../shell/app_shell.dart';
import '../../core/widgets/skeleton.dart';
import 'workout_detail_screen.dart';

/// Tab Allenati: le tue schede e la Corsa. Con [explore] invece le schede
/// pubbliche degli altri, da cui partire per una nuova. Su un pieghevole aperto
/// la scheda scelta si apre accanto alla lista (vedi [TwoPane]).
class WorkoutsScreen extends ConsumerStatefulWidget {
  const WorkoutsScreen({super.key, this.explore = false});

  final bool explore;

  @override
  ConsumerState<WorkoutsScreen> createState() => _WorkoutsScreenState();
}

class _WorkoutsScreenState extends ConsumerState<WorkoutsScreen> {
  /// La scheda aperta nel pannello accanto alla lista.
  String? _open;

  bool get explore => widget.explore;

  void _create(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Nuova scheda'), style: Theme.of(ctx).textTheme.headlineSmall),
              const SizedBox(height: 14),
              for (final (icon, title, subtitle, route) in [
                (Icons.edit_note_rounded, tr('Da zero'), tr('Esercizi, giorni e orario'), '/workout/new'),
                (Icons.explore_rounded, tr('Dalla community'), tr('Parti da una scheda pubblica'), '/workouts/explore'),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SoftCard(
                    padding: const EdgeInsets.all(16),
                    onTap: () {
                      Navigator.pop(ctx);
                      context.push(route);
                    },
                    child: Row(
                      children: [
                        IconChip(icon: icon, color: AppColors.brand),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(subtitle, style: TextStyle(color: AppColors.muted, fontSize: 13)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = _open;
    return TwoPane(
      start: _list(context),
      end: open == null
          ? Center(
              child: EmptyState(
                icon: Icons.assignment_rounded,
                title: tr('Scegli una scheda'),
              ),
            )
          : PaneScope(
              onClose: () => setState(() => _open = null),
              child: WorkoutDetailScreen(key: ValueKey(open), workoutId: open),
            ),
    );
  }

  Widget _list(BuildContext context) {
    final me = ref.watch(currentUserProvider);
    final provider = explore ? exploreWorkoutsProvider : myWorkoutsProvider;
    final workouts = ref.watch(provider);

    return Scaffold(
      body: SafeArea(
        bottom: explore,
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(provider.future),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: explore
                    ? TopBar(title: tr('Dalla community'))
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, 16),
                        child: Text(tr('Allenati'), style: Theme.of(context).textTheme.displaySmall),
                      ),
              ),
              AsyncView<List<Workout>>(
                value: workouts,
                sliver: true,
                onRetry: () => ref.invalidate(provider),
                loading: const SkeletonTileGrid(padding: EdgeInsets.symmetric(horizontal: AppSpace.page)),
                data: (list) {
                  final shown = explore ? list.where((w) => w.user?.username != me.username).toList() : list;
                  if (shown.isEmpty && explore) {
                    return SliverToBoxAdapter(
                      child: EmptyState(
                        icon: Icons.explore_rounded,
                        title: tr('Niente da esplorare'),
                        message: tr('Le schede pubbliche della community appariranno qui.'),
                      ),
                    );
                  }
                  // Griglia di tile: la Corsa, le schede e in fondo "Nuova".
                  return SliverPadding(
                    padding: EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, explore ? 24 : navBarClearance),
                    sliver: SliverTileGrid(
                      children: [
                        if (!explore)
                          AppTile(
                            color: AppColors.mint,
                            icon: Icons.directions_run_rounded,
                            label: tr('Corsa'),
                            onTap: () => context.push('/running'),
                          ),
                        for (var i = 0; i < shown.length; i++)
                          WorkoutTile(
                            workout: shown[i],
                            index: i,
                            showOwner: explore,
                            onTap: TwoPane.active(context) ? () => setState(() => _open = shown[i].id) : null,
                          ),
                        if (!explore)
                          AppTile(
                            color: AppColors.card,
                            foreground: AppColors.ink,
                            icon: Icons.add_rounded,
                            label: tr('Nuova scheda'),
                            onTap: () => _create(context),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una scheda come tile: colore a rotazione, il bilanciere al centro e il
/// nome sotto. Giorni, esercizi e serie si vedono aprendo la scheda.
class WorkoutTile extends StatelessWidget {
  const WorkoutTile({super.key, required this.workout, this.index = 0, this.showOwner = false, this.onTap});

  final Workout workout;
  final int index;

  /// Nelle schede della community: sotto c'è anche di chi è.
  final bool showOwner;

  /// Di default apre la scheda a tutto schermo.
  final VoidCallback? onTap;

  static const _accents = [AppColors.blue, AppColors.lilac, AppColors.pink, AppColors.amber];

  @override
  Widget build(BuildContext context) {
    final owner = showOwner ? workout.user?.username : null;
    return AppTile(
      color: _accents[index % _accents.length],
      icon: Icons.fitness_center_rounded,
      corner: workout.isPublic && !showOwner ? Icons.public_rounded : null,
      label: owner != null ? '${workout.name} · @$owner' : workout.name,
      onTap: onTap ?? () => context.push('/workout/${workout.id}'),
    );
  }
}
