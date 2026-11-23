import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/ui.dart';
import '../auth/session.dart';
import '../onboarding/guide_screen.dart';
import '../workouts/saved_session.dart';
import 'create_sheet.dart';

/// Le tab (Oggi, Allenati, Insieme e il profilo, con la tua foto) nella barra
/// di navigazione flottante a pillola, con al centro il "+" per creare.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  /// Una volta per avvio: se il sistema aveva chiuso l'app a metà allenamento, lo riapre.
  /// Altrimenti, la prima volta che si entra nell'app, apre la guida.
  static bool _resumeChecked = false;

  @override
  void initState() {
    super.initState();
    if (_resumeChecked) return;
    _resumeChecked = true;
    SavedSession.load().then((s) {
      if (!mounted) return;
      if (s != null) {
        context.push(s.route);
      } else if (!ref.read(guideProvider)) {
        // Vista appena aperta: chiudere l'app a metà guida non la fa ripartire.
        ref.read(guideProvider.notifier).markSeen();
        context.push('/guide');
      }
    });
  }

  StatefulNavigationShell get shell => widget.shell;

  static List<(IconData, String)> get _items => [
        (Icons.home_rounded, tr('Oggi')),
        (Icons.fitness_center_rounded, tr('Allenati')),
        (Icons.groups_rounded, tr('Insieme')),
        (Icons.person_rounded, tr('Profilo')),
      ];

  @override
  Widget build(BuildContext context) {
    // Barra piatta a tutta larghezza, attaccata al fondo, con una riga sopra.
    return Scaffold(
      extendBody: true,
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.bg,
          border: Border(top: BorderSide(color: AppColors.stroke)),
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 4),
          child: Center(
            heightFactor: 1,
            child: FloatingNavBar(
              index: shell.currentIndex,
              items: _items,
              avatar: Consumer(
                builder: (_, ref, _) {
                  final me = ref.watch(sessionProvider).value;
                  return me == null ? const SizedBox.shrink() : UserAvatar(username: me.username, imageUrl: me.image, size: 26);
                },
              ),
              onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
              onCreate: () => showCreateSheet(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// Radice di una tab diversa dalla Home: il gesto/tasto indietro di sistema
/// riporta alla Home invece di chiudere l'app.
class BackToHome extends StatelessWidget {
  const BackToHome({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/home');
      },
      child: child,
    );
  }
}

class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({super.key, required this.index, required this.items, required this.onTap, this.avatar, this.onCreate});

  final int index;

  /// Al posto dell'icona dell'ultima voce (il profilo): la foto o le iniziali.
  final Widget? avatar;
  final List<(IconData, String)> items;
  final ValueChanged<int> onTap;

  /// Se c'è, un "+" in mezzo alle voci.
  final VoidCallback? onCreate;

  @override
  Widget build(BuildContext context) {
    final middle = items.length ~/ 2;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (onCreate != null && i == middle)
              Semantics(
                label: tr('Crea'),
                button: true,
                child: GestureDetector(
                  onTap: onCreate,
                  child: Container(
                    width: 52,
                    height: 44,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: AppColors.isDark ? AppColors.signal : AppColors.ink,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Icon(
                      Icons.add_rounded,
                      color: AppColors.isDark ? AppColors.onSignal : AppColors.onInk,
                      size: 28,
                    ),
                  ),
                ),
              ),
            _NavItem(
              icon: items[i].$1,
              label: items[i].$2,
              picture: i == items.length - 1 ? avatar : null,
              selected: i == index,
              onTap: () => onTap(i),
            ),
          ],
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.selected, required this.onTap, this.picture});

  final IconData icon;
  final Widget? picture;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Voce attiva: icona e scritta piene, con una lineetta sopra.
    final color = selected ? AppColors.ink : AppColors.muted;
    return Semantics(
      label: label,
      selected: selected,
      button: true,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 66,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: selected ? 20 : 0,
                height: 3,
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: AppColors.isDark ? AppColors.signal : AppColors.ink,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              SizedBox(
                height: 26,
                child: picture != null
                    ? Opacity(opacity: selected ? 1 : 0.6, child: picture)
                    : Icon(icon, color: color, size: 24),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Spazio in fondo alle liste delle tab per non finire sotto la barra.
const navBarClearance = 100.0;
