import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/health/health_sync.dart';
import '../../core/l10n/l10n.dart';
import '../../core/network/api_exception.dart';
import '../../core/notifications/rest_alarm.dart';
import '../../core/sound/sounds.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/dot_clock.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/skeleton.dart';
import '../../core/widgets/ui.dart';
import '../../data/providers.dart';
import '../../data/workout_repository.dart';
import '../../models/workout.dart';
import '../auth/session.dart';
import '../body/body_photo_prompt.dart';
import 'exercise_picker.dart';
import 'saved_session.dart';
import 'session_progress.dart';

/// Sessione live, una card alla volta: la serie da fare, oppure solo il
/// recupero. Durata e recupero si calcolano dagli orari, quindi restano giusti
/// anche se esci dall'app; a fine recupero arriva una notifica. Se la scheda è
/// mia la posso modificare senza uscire: esercizi, serie, peso, recupero, nome.
class WorkoutSessionScreen extends ConsumerStatefulWidget {
  const WorkoutSessionScreen({super.key, required this.workoutId, this.groupId, this.startedAt});

  final String workoutId;
  final String? groupId;

  /// Inizio comune di una sessione di gruppo; altrimenti adesso.
  final DateTime? startedAt;

  @override
  ConsumerState<WorkoutSessionScreen> createState() => _WorkoutSessionScreenState();
}

class _WorkoutSessionScreenState extends ConsumerState<WorkoutSessionScreen> with WidgetsBindingObserver {
  late DateTime _startedAt = widget.startedAt?.toLocal() ?? DateTime.now();
  /// Sessione salvata da riprendere (stessa scheda), letta all'apertura.
  SavedSession? _resume;
  bool _resumeChecked = false;
  final _notes = TextEditingController();
  SessionProgress? _progress;
  /// Gli esercizi su cui è costruito [_progress]: se la scheda cambia, si rifà.
  List<WorkoutExercise>? _progressOf;
  Timer? _ticker;
  DateTime? _restEndsAt;
  int _restTotal = 0;
  WorkoutExercise? _lastDone;
  bool _saving = false;

  Duration get _elapsed => DateTime.now().difference(_startedAt);
  int get _restLeft {
    final end = _restEndsAt;
    if (end == null) return 0;
    final ms = end.difference(DateTime.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RestAlarm.requestPermission();
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
    SavedSession.load().then((s) {
      if (!mounted) return;
      setState(() {
        _resumeChecked = true;
        if (s != null && s.workoutId == widget.workoutId) {
          _resume = s;
          _startedAt = s.startedAt;
          _restEndsAt = s.restEndsAt != null && s.restEndsAt!.isAfter(DateTime.now()) ? s.restEndsAt : null;
          _restTotal = s.restTotal;
          _notes.text = s.notes;
        }
      });
      _syncLiveActivity();
    });
  }

  DateTime? _liveEndsAt;

  /// Live Activity allineata al recupero (parte e finisce con lui).
  void _syncLiveActivity() {
    if (_restEndsAt == _liveEndsAt) return;
    _liveEndsAt = _restEndsAt;
    RestAlarm.liveActivity(_restEndsAt, title: tr('Recupero'), subtitle: _workoutName);
  }

  String get _workoutName => ref.read(workoutProvider(widget.workoutId)).value?.name ?? 'RepBirds';

  /// Salva lo stato a ogni passo: se il sistema chiude l'app, si riparte da qui.
  void _save() {
    _syncLiveActivity();
    final p = _progress;
    if (p == null) return;
    SavedSession(
      workoutId: widget.workoutId,
      groupId: widget.groupId,
      startedAt: _startedAt,
      done: p.done,
      focus: p.focusIndex,
      restEndsAt: _restEndsAt,
      restTotal: _restTotal,
      notes: _notes.text,
    ).save();
  }

  void _tick() {
    if (_restEndsAt != null && _restLeft == 0) {
      _restEndsAt = null;
      _save();
      HapticFeedback.heavyImpact();
      Sounds.play(Sound.restEnd);
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _save();
      final end = _restEndsAt;
      if (end != null && end.isAfter(DateTime.now())) {
        RestAlarm.schedule(end, title: tr('Recupero finito'), body: tr('Tocca a te: prossima serie!'));
        RestAlarm.showCountdown(end, title: tr('Recupero'), subtitle: _workoutName);
      }
    } else if (state == AppLifecycleState.resumed) {
      RestAlarm.cancel();
      // finito mentre eri fuori: la notifica è già arrivata, niente suono doppio
      if (_restEndsAt != null && _restLeft == 0) {
        setState(() => _restEndsAt = null);
        _save();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    RestAlarm.cancel();
    RestAlarm.liveActivity(null);
    _ticker?.cancel();
    _notes.dispose();
    super.dispose();
  }

  void _completeSet(SessionProgress p) {
    final e = p.completeSet();
    if (e == null) return;
    Sounds.play(Sound.rep);
    setState(() {
      _lastDone = e;
      // dopo l'ultima serie di tutta la scheda niente recupero
      if (!p.allDone && e.restSeconds > 0) {
        _restTotal = e.restSeconds;
        _restEndsAt = DateTime.now().add(Duration(seconds: e.restSeconds));
      }
    });
    _save();
  }

  void _addRest(int seconds) {
    setState(() {
      _restEndsAt = _restEndsAt?.add(Duration(seconds: seconds));
      _restTotal += seconds;
    });
    _save();
  }

  void _skipRest() {
    setState(() => _restEndsAt = null);
    _save();
  }

  void _undoLast(SessionProgress p) {
    setState(() {
      if (_lastDone != null) p.undo(_lastDone!);
      _lastDone = null;
      _restEndsAt = null;
    });
    _save();
  }

  Future<void> _finish(Workout w) async {
    final ok = await confirm(context, title: tr('Terminare l\'allenamento?'), message: tr('La sessione verrà salvata nello storico.'), ok: tr('Termina'));
    if (!ok) return;
    setState(() => _saving = true);
    try {
      final saved = await ref.read(workoutRepositoryProvider).logSession(
            workoutId: w.id,
            groupId: widget.groupId,
            startedAt: _startedAt,
            completedAt: DateTime.now(),
            notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
          );
      await SavedSession.clear();
      Sounds.play(Sound.finish);
      unawaited(HealthSync.writeWorkout(title: w.name, start: _startedAt, end: DateTime.now()));
      if (saved.queued) {
        // senza rete: resta sul telefono e parte da sola appena la rete torna
        if (!mounted) return;
        showMessage(context, tr('Sei offline: l\'allenamento è salvato sul telefono e lo mando appena torna la rete.'));
        context.pop();
        return;
      }
      ref.invalidate(historyProvider);
      if (widget.groupId != null) ref.invalidate(groupHistoryProvider(widget.groupId!));
      if (!mounted) return;
      showMessage(context, tr('Allenamento salvato. Grande! 💪'));
      final photo = await showBodyPhotoPrompt(context, workoutHistoryId: saved.id);
      if (!mounted) return;
      if (photo) showMessage(context, tr('Foto salvata nel calendario'));
      context.pop();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _leave() async {
    final leave = await confirm(context, title: tr('Abbandonare la sessione?'), message: tr('I progressi non verranno salvati.'), ok: tr('Esci'), destructive: true);
    if (!leave || !mounted) return;
    await SavedSession.clear();
    if (mounted) context.pop();
  }

  // Modifiche alla scheda durante l'allenamento: vanno subito sul server, la
  // scheda si ricarica e le serie già fatte restano (sono per id).

  void _refreshWorkout() {
    ref.invalidate(workoutProvider(widget.workoutId));
    ref.invalidate(myWorkoutsProvider);
  }

  Future<void> _addExercise(Workout w) async {
    final position = w.exercises.fold<int>(0, (a, e) => math.max(a, e.position)) + 1;
    final input = await showExerciseEditor(context, workoutId: w.id, position: position);
    if (input == null) return;
    try {
      await ref.read(workoutRepositoryProvider).addExercise(input);
      _refreshWorkout();
      if (mounted) showMessage(context, tr('Esercizio aggiunto alla scheda'));
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  Future<void> _editExercise(WorkoutExercise we) async {
    final input = await showExerciseEditor(context, workoutId: we.workoutId, position: we.position, initial: we);
    if (input == null) return;
    try {
      await ref.read(workoutRepositoryProvider).updateExercise(input);
      _refreshWorkout();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  Future<void> _removeExercise(WorkoutExercise we) async {
    final ok = await confirm(context,
        title: tr('Rimuovere l\'esercizio?'), message: tr('Lo togli anche dalla scheda.'), ok: tr('Rimuovi'), destructive: true);
    if (!ok) return;
    try {
      await ref.read(workoutRepositoryProvider).removeExercise(we.id);
      _refreshWorkout();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  /// Ricostruisce l'avanzamento sugli esercizi nuovi, tenendo serie fatte ed esercizio corrente.
  SessionProgress _progressFor(Workout w) {
    final old = _progress;
    if (old != null && identical(_progressOf, w.exercises)) return old;
    final focusId = old?.current?.id;
    final focus = focusId == null ? (_resume?.focus ?? 0) : w.exercises.indexWhere((e) => e.id == focusId);
    _progressOf = w.exercises;
    final done = old?.done ?? _resume?.done ?? const <String, int>{};
    _progress = SessionProgress(w.exercises)..restore(done, focus < 0 ? (old?.focusIndex ?? 0) : focus);
    if (_lastDone != null && !w.exercises.any((e) => e.id == _lastDone!.id)) _lastDone = null;
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => _save());
    return _progress!;
  }

  void _showList(Workout w, SessionProgress p) {
    final editable = w.user?.username == ref.read(currentUserProvider).username;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (ctx) => _ExerciseListSheet(
        progress: p,
        notes: _notes,
        saving: _saving,
        onPick: (e) {
          Navigator.pop(ctx);
          setState(() {
            p.focus(e);
            _restEndsAt = null;
          });
          _save();
        },
        onFinish: () {
          Navigator.pop(ctx);
          _finish(w);
        },
        onAdd: editable
            ? () {
                Navigator.pop(ctx);
                _addExercise(w);
              }
            : null,
        onEdit: editable
            ? (e) {
                Navigator.pop(ctx);
                _editExercise(e);
              }
            : null,
        onRemove: editable
            ? (e) {
                Navigator.pop(ctx);
                _removeExercise(e);
              }
            : null,
        onEditWorkout: editable
            ? () {
                Navigator.pop(ctx);
                context.push('/workout/${w.id}/edit', extra: w);
              }
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workout = ref.watch(workoutProvider(widget.workoutId));
    // Pieghevole mezzo aperto e appoggiato: la serie o il recupero sopra la piega,
    // da leggere da lontano; tutti i comandi sotto, sulla parte appoggiata.
    final fold = tabletopFold(context);
    final top = MediaQuery.paddingOf(context).top + 4;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        body: SafeArea(
          child: AsyncView<Workout>(
            value: workout,
            onRetry: () => ref.invalidate(workoutProvider(widget.workoutId)),
            loading: const SkeletonDetail(),
            data: (w) {
              if (!_resumeChecked) return const SkeletonDetail();
              final p = _progressFor(w);
              final editable = w.user?.username == ref.watch(currentUserProvider).username;
              final resting = _restEndsAt != null;
              final bar = Row(
                children: [
                  CircleIconButton(icon: Icons.close_rounded, size: 44, tooltip: tr('Esci'), onTap: _leave),
                  Expanded(
                    child: resting
                        ? const SizedBox.shrink()
                        : Center(child: DotClock(formatClock(_elapsed), height: 18, color: AppColors.ink)),
                  ),
                  CircleIconButton(
                    icon: Icons.checklist_rounded,
                    size: 44,
                    tooltip: tr('Esercizi della scheda'),
                    onTap: () => _showList(w, p),
                  ),
                ],
              );
              final card = resting
                  ? _RestCard(left: _restLeft, total: _restTotal, elapsed: _elapsed)
                  : p.allDone
                      ? _DoneCard(progress: p, onAdd: editable ? () => _addExercise(w) : null)
                      : _SetCard(progress: p, onEdit: editable ? () => _editExercise(p.current!) : null);
              final Widget actions = resting
                  ? Row(
                      children: [
                        Expanded(child: _SoftButton(label: tr('Annulla serie'), onTap: () => _undoLast(p))),
                        const SizedBox(width: 10),
                        Expanded(child: _SoftButton(label: tr('+15 s'), onTap: () => _addRest(15))),
                        const SizedBox(width: 10),
                        Expanded(child: _SoftButton(label: tr('Salta'), onTap: _skipRest)),
                      ],
                    )
                  : p.allDone
                      ? PrimaryButton(label: tr('Termina e salva'), icon: Icons.check_rounded, loading: _saving, onPressed: () => _finish(w))
                      : PrimaryButton(
                          label: tr('Serie fatta'),
                          icon: Icons.check_rounded,
                          color: AppColors.mint,
                          onPressed: () => _completeSet(p),
                        );
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: fold == null
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [bar, const SizedBox(height: 12), Expanded(child: card), const SizedBox(height: 12), actions],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: math.max(0, fold.top - top - 12), child: card),
                          SizedBox(height: fold.height + 24),
                          bar,
                          const Spacer(),
                          actions,
                          const Spacer(),
                        ],
                      ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// La serie da fare: esercizio, serie, ripetizioni e peso. Sull'ultima serie,
/// e solo lì, cosa arriva dopo. Sul viola del logo, testo bianco.
class _SetCard extends StatelessWidget {
  const _SetCard({required this.progress, this.onEdit});

  final SessionProgress progress;

  /// Cambia serie, ripetizioni, peso o recupero di questo esercizio nella scheda.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final e = p.current!;
    final next = p.isLastSet ? p.next : null;
    final weight = e.weight != null && e.weight! > 0 ? ' × ${_kg(e.weight!)}' : '';
    final muted = TextStyle(color: Colors.white.withValues(alpha: 0.65));
    return _BigCard(
      color: AppColors.brand,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(tr('Esercizio {n} di {total}', {'n': p.currentIndex! + 1, 'total': p.exercises.length}), style: muted),
              ),
              if (onEdit != null)
                IconButton(
                  tooltip: tr('Modifica esercizio'),
                  visualDensity: VisualDensity.compact,
                  onPressed: onEdit,
                  icon: const Icon(Icons.tune_rounded, color: Colors.white),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            e.exerciseName ?? tr('Esercizio'),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: Colors.white),
          ),
          const Spacer(),
          Text(
            p.isLastSet ? tr('Ultima serie') : tr('Serie {n} di {total}', {'n': p.currentSet, 'total': e.sets}),
            style: muted,
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${e.reps}$weight',
              style: AppFonts.numbers(const TextStyle(color: Colors.white, fontSize: 64, height: 1.1)),
            ),
          ),
          Text(tr('ripetizioni'), style: muted),
          const SizedBox(height: 14),
          Row(
            children: [
              for (var i = 0; i < e.sets; i++)
                Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < p.doneOf(e) ? AppColors.mint : null,
                    border: i < p.doneOf(e)
                        ? null
                        : Border.all(color: Colors.white.withValues(alpha: i == p.doneOf(e) ? 1 : 0.35), width: 1.5),
                  ),
                ),
            ],
          ),
          const Spacer(),
          if (next != null) ...[
            Divider(color: Colors.white.withValues(alpha: 0.2)),
            const SizedBox(height: 6),
            Text(tr('A seguire'), style: muted),
            Text(
              next.exerciseName ?? tr('Esercizio'),
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }

  static String _kg(double w) => '${w == w.roundToDouble() ? w.toInt() : w} kg';
}

/// Durante il recupero solo il conto alla rovescia; la durata dell'allenamento
/// in piccolo nella stessa card.
class _RestCard extends StatelessWidget {
  const _RestCard({required this.left, required this.total, required this.elapsed});

  static const _restStart = Color(0xFFC2410C);
  static const _restEnd = Color(0xFFB91C1C);

  final int left;
  final int total;
  final Duration elapsed;

  @override
  Widget build(BuildContext context) {
    // Arancio scuro all'inizio del recupero, che pian piano diventa rosso
    // mentre il tempo finisce: si capisce senza leggere. Entrambi abbastanza
    // scuri per il testo bianco.
    final t = total > 0 ? (1 - left / total).clamp(0.0, 1.0) : 1.0;
    final color = Color.lerp(_restStart, _restEnd, Curves.easeIn.transform(t))!;
    const fg = Colors.white;
    final soft = TextStyle(color: fg.withValues(alpha: 0.75));
    return _BigCard(
      color: color,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(tr('Recupero'), style: soft.copyWith(fontSize: 18)),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: DotClock(formatClock(Duration(seconds: left)), height: 96, color: fg),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: 180,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: total > 0 ? left / total : 0,
                minHeight: 6,
                color: fg,
                backgroundColor: fg.withValues(alpha: 0.2),
              ),
            ),
          ),
          const SizedBox(height: 28),
          Text(
            tr('Allenamento {time}', {'time': formatClock(elapsed)}),
            style: soft.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

class _DoneCard extends StatelessWidget {
  const _DoneCard({required this.progress, this.onAdd});

  final SessionProgress progress;

  /// Ancora energie: un esercizio in più nella scheda.
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return _BigCard(
      color: AppColors.mint,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.emoji_events_rounded, color: Colors.white, size: 64),
          const SizedBox(height: 12),
          Text(
            tr('Tutti gli esercizi fatti!'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(
            tr('{done} / {total} serie completate', {'done': progress.doneSets, 'total': progress.totalSets}),
            style: const TextStyle(color: Colors.white70),
          ),
          if (onAdd != null) ...[
            const SizedBox(height: 14),
            TextButton.icon(
              onPressed: onAdd,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Aggiungi esercizio')),
            ),
          ],
        ],
      ),
    );
  }
}

class _BigCard extends StatelessWidget {
  const _BigCard({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  // Il colore cambia con una dissolvenza (il recupero scivola dall'arancio al rosso).
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 900),
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(AppRadius.lg)),
        child: child,
      );
}

class _SoftButton extends StatelessWidget {
  const _SoftButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SoftCard(
        onTap: onTap,
        radius: AppRadius.md,
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
      );
}

/// Gli esercizi della scheda, con il check verde su quelli finiti. Toccandone
/// uno ci vai; se la scheda è mia li modifico, tolgo o aggiungo da qui. In
/// fondo le note e "Termina e salva".
class _ExerciseListSheet extends StatelessWidget {
  const _ExerciseListSheet({
    required this.progress,
    required this.notes,
    required this.saving,
    required this.onPick,
    required this.onFinish,
    this.onAdd,
    this.onEdit,
    this.onRemove,
    this.onEditWorkout,
  });

  final SessionProgress progress;
  final TextEditingController notes;
  final bool saving;
  final ValueChanged<WorkoutExercise> onPick;
  final VoidCallback onFinish;

  /// Null se la scheda non è mia: niente modifiche.
  final VoidCallback? onAdd;
  final ValueChanged<WorkoutExercise>? onEdit;
  final ValueChanged<WorkoutExercise>? onRemove;
  final VoidCallback? onEditWorkout;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            children: [
              Row(
                children: [
                  Expanded(child: Text(tr('Esercizi della scheda'), style: Theme.of(context).textTheme.headlineSmall)),
                  if (onEditWorkout != null)
                    TextButton.icon(
                      onPressed: onEditWorkout,
                      icon: const Icon(Icons.edit_rounded, size: 18),
                      label: Text(tr('Modifica scheda')),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                tr('{done} / {total} serie completate', {'done': p.doneSets, 'total': p.totalSets}),
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              for (final e in p.exercises)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: p.isComplete(e) ? null : () => onPick(e),
                  leading: p.isComplete(e)
                      ? const Icon(Icons.check_circle_rounded, color: AppColors.mint, size: 28)
                      : Icon(
                          e == p.current ? Icons.play_circle_rounded : Icons.radio_button_unchecked_rounded,
                          color: e == p.current ? AppColors.blue : AppColors.muted,
                          size: 28,
                        ),
                  title: Text(e.exerciseName ?? tr('Esercizio'), style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(e.summary),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${p.doneOf(e)}/${e.sets}', style: TextStyle(color: AppColors.inkSoft)),
                      if (onEdit != null)
                        PopupMenuButton<bool>(
                          tooltip: tr('Modifica esercizio'),
                          icon: Icon(Icons.more_vert_rounded, color: AppColors.muted),
                          onSelected: (remove) => remove ? onRemove!(e) : onEdit!(e),
                          itemBuilder: (_) => [
                            PopupMenuItem(value: false, child: Text(tr('Modifica'))),
                            PopupMenuItem(
                              value: true,
                              child: Text(tr('Rimuovi'), style: const TextStyle(color: AppColors.danger)),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              if (onAdd != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: OutlinedButton.icon(
                    onPressed: onAdd,
                    icon: const Icon(Icons.add_rounded),
                    label: Text(tr('Aggiungi esercizio')),
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: notes,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(hintText: tr('Note sulla sessione (opzionale)')),
              ),
              const SizedBox(height: 14),
              PrimaryButton(label: tr('Termina e salva'), icon: Icons.check_rounded, loading: saving, onPressed: onFinish),
            ],
          ),
        ),
      ),
    );
  }
}
