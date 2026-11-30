import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/notifications/workout_reminders.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui.dart';
import '../../data/chat_repository.dart';
import '../../data/body_photo_repository.dart';
import '../../data/providers.dart';
import '../../models/group.dart';
import '../../models/workout.dart';
import '../auth/session.dart';
import '../../data/gym_repository.dart';
import '../body/stories.dart';
import '../membership/gym_strip.dart';
import '../shell/app_shell.dart';
import 'upcoming.dart';

/// Tab Oggi: le storie degli amici, una card grande con la cosa da fare adesso, tre numeri della
/// settimana e, sotto, inviti e sessioni in programma con gli altri.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(myWorkoutsProvider);
    ref.invalidate(historyProvider);
    ref.invalidate(upcomingSessionsProvider);
    ref.invalidate(friendRequestsProvider);
    ref.invalidate(groupInvitesProvider);
    ref.invalidate(runEventsProvider);
    ref.invalidate(bodyStoriesProvider);
    ref.invalidate(membershipsProvider);
    ref.invalidate(myCoursesProvider);
    await ref.read(historyProvider.future).catchError((_) => <WorkoutHistory>[]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final t = Theme.of(context).textTheme;
    final notifications = ref.watch(notificationCountProvider);
    final chats = ref.watch(chatUnreadProvider).value ?? 0;
    // promemoria degli allenamenti sempre allineati alle schede
    ref.listen(myWorkoutsProvider, (previous, next) {
      final list = next.value;
      if (list != null && !identical(list, previous?.value)) ref.read(workoutRemindersProvider.notifier).sync(list);
    });

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => _refresh(ref),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, navBarClearance),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
                child: Column(
                  children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          greeting(),
                          style: TextStyle(color: AppColors.muted, fontSize: 14),
                        ),
                        Text(
                          (user.firstName?.isNotEmpty == true ? user.firstName! : user.username),
                          style: t.displaySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  CircleIconButton(
                    icon: Icons.forum_outlined,
                    badge: chats,
                    tooltip: chats > 0 ? tr('Messaggi, {count} da leggere', {'count': chats}) : tr('Messaggi'),
                    onTap: () => context.push('/chats'),
                  ),
                  const SizedBox(width: 10),
                  CircleIconButton(
                    icon: Icons.notifications_none_rounded,
                    badge: notifications,
                    tooltip: notifications > 0
                        ? tr('Notifiche, {count} da leggere', {'count': notifications})
                        : tr('Notifiche'),
                    onTap: () => context.push('/notifications'),
                  ),
                ],
              ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const StoriesBar(),
              const SizedBox(height: 12),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpace.page),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Now(),
                    _WeekLine(),
                    GymStrip(),
                  ],
                ),
              ),
              const Upcoming(),
            ],
          ),
        ),
      ),
    );
  }
}

/// La cosa da fare adesso: la sessione di gruppo di oggi, altrimenti la prossima
/// scheda di oggi. Se non c'è niente, un invito a scegliere una scheda.
class _Now extends ConsumerWidget {
  const _Now();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final workouts = ref.watch(myWorkoutsProvider).value ?? const <Workout>[];
    final history = ref.watch(historyProvider).value ?? const <WorkoutHistory>[];
    final sessions = ref.watch(upcomingSessionsProvider).value ?? const <GroupSession>[];

    final doneIds = {
      for (final h in history)
        if (h.startedAt != null && isSameDay(h.startedAt!.toLocal(), now)) h.workoutId,
    };
    final today = workouts.where((w) => w.isScheduledOn(now)).toList()
      ..sort((a, b) => (a.startTime?.label ?? '').compareTo(b.startTime?.label ?? ''));
    final next = today.where((w) => !doneIds.contains(w.id)).firstOrNull;
    final session = sessions
        .where((s) => s.scheduledFor != null && isSameDay(s.scheduledFor!.toLocal(), now) && s.myStatus != Attendance.declined)
        .firstOrNull;

    if (session != null) {
      return _Hero(
        label: tr('{group} alle {time}', {'group': session.groupName, 'time': formatTime(session.scheduledFor!.toLocal())}),
        title: session.workoutName,
        detail: tr('Allenamento di gruppo'),
        action: tr('Apri'),
        onTap: () => context.push('/group-session/${session.id}'),
      );
    }
    if (next != null) {
      return _Hero(
        label: next.startTime != null ? tr('Alle {time}', {'time': next.startTime!.label}) : tr('Oggi'),
        title: next.name,
        detail: next.exercises.length == 1 ? tr('{n} esercizio', {'n': 1}) : tr('{n} esercizi', {'n': next.exercises.length}),
        action: tr('Inizia'),
        onTap: () => context.push('/workout/${next.id}/session'),
        onCard: () => context.push('/workout/${next.id}'),
      );
    }
    final allDone = today.isNotEmpty;
    return _Hero(
      label: formatDay(now),
      title: allDone ? tr('Hai finito per oggi') : tr('Giorno libero'),
      detail: allDone ? tr('Ottimo lavoro!') : tr('Niente in programma: scegli una scheda se ti va.'),
      action: allDone ? null : tr('Scegli una scheda'),
      color: allDone ? AppColors.mint : AppColors.inkCard,
      onTap: () => context.go('/workouts'),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.label,
    required this.title,
    required this.detail,
    required this.onTap,
    this.action,
    this.onCard,
    this.color,
  });

  final String label;
  final String title;
  final String detail;
  final String? action;
  final VoidCallback onTap;
  final VoidCallback? onCard;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    // Blocco pieno ad angoli netti, titolo grande in maiuscolo.
    final bg = color ?? (AppColors.isDark ? AppColors.signal : AppColors.brand);
    final onLight = bg.computeLuminance() > 0.25;
    final fg = onLight ? AppColors.onSignal : Colors.white;
    final soft = TextStyle(color: fg.withValues(alpha: 0.75), fontWeight: FontWeight.w600);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onCard ?? onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: soft.copyWith(fontSize: 13),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: Theme.of(context).textTheme.displayMedium?.copyWith(color: fg, fontSize: 40),
              ),
              const SizedBox(height: 8),
              Text(detail, style: soft),
              if (action != null) ...[
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: onLight ? AppColors.onSignal : Colors.white,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      onTap: onTap,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          action!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: onLight ? Colors.white : bg,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// La settimana in una riga sola ("2 allenamenti · 1 h 53 min questa
/// settimana"); toccandola si apre lo storico. La home resta essenziale.
class _WeekLine extends ConsumerWidget {
  const _WeekLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider).value ?? const <WorkoutHistory>[];
    final start = startOfWeek(DateTime.now());
    final week = history.where((h) {
      final d = h.startedAt?.toLocal();
      return d != null && !d.isBefore(start);
    }).toList();
    if (week.isEmpty) return const SizedBox(height: 8);
    final minutes = week.fold<int>(0, (a, h) => a + (h.duration?.inMinutes ?? 0));
    final number = AppFonts.numbers(TextStyle(color: AppColors.ink, fontSize: 15));
    final soft = TextStyle(color: AppColors.muted, fontSize: 15);
    return InkWell(
      onTap: () => context.push('/history'),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${week.length} ', style: number),
                  TextSpan(text: week.length == 1 ? tr('allenamento') : tr('allenamenti'), style: soft),
                  if (minutes > 0) ...[
                    TextSpan(text: '  ·  ', style: soft),
                    TextSpan(text: formatDuration(Duration(minutes: minutes)), style: number),
                  ],
                  TextSpan(text: ' ${tr('questa settimana')}', style: soft),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

/// Giorni consecutivi con almeno un allenamento, fino a oggi (o ieri, se oggi
/// non ti sei ancora allenato).
int streakDays(Iterable<DateTime> days, DateTime today) {
  final set = {for (final d in days) DateTime(d.year, d.month, d.day)};
  var day = DateTime(today.year, today.month, today.day);
  if (!set.contains(day)) day = day.subtract(const Duration(days: 1));
  var n = 0;
  while (set.contains(day)) {
    n++;
    day = day.subtract(const Duration(days: 1));
  }
  return n;
}
