import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repbirds_app/core/widgets/ui.dart';

void main() {
  testWidgets('griglia di tile: due colonne, nome sotto, il tocco apre', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            child: CustomScrollView(
              slivers: [
                SliverTileGrid(
                  children: [
                    for (final name in ['Corsa', 'Push day', 'Leg day'])
                      AppTile(color: Colors.blue, icon: Icons.fitness_center_rounded, label: name, onTap: () => tapped.add(name)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Push day'), findsOneWidget);
    // Le prime due stanno sulla stessa riga, la terza va sotto.
    final corsa = tester.getTopLeft(find.text('Corsa'));
    final push = tester.getTopLeft(find.text('Push day'));
    final leg = tester.getTopLeft(find.text('Leg day'));
    expect(corsa.dy, push.dy);
    expect(leg.dy, greaterThan(corsa.dy));

    await tester.tap(find.byIcon(Icons.fitness_center_rounded).at(1));
    await tester.pumpAndSettle();
    expect(tapped, ['Push day']);
  });

  test('icona scura sulle tile chiare, bianca sulle scure', () {
    expect(AppTile.onColor(const Color(0xFFF2B33D)), isNot(Colors.white));
    expect(AppTile.onColor(const Color(0xFF4C7CF5)), Colors.white);
  });
}
