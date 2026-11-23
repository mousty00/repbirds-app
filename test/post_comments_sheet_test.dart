import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repbirds_app/data/providers.dart';
import 'package:repbirds_app/features/auth/session.dart';
import 'package:repbirds_app/features/feed/post_detail_screen.dart';
import 'package:repbirds_app/models/social.dart';
import 'package:repbirds_app/models/user.dart';

const _me = User(id: 'u1', username: 'mousty');

const _post = Post(
  id: 'p1',
  user: User(id: 'u2', username: 'giulia.fit'),
  content: 'Squat',
  comments: [SimpleComment(id: 'c1', postId: 'p1', username: 'giulia.fit', content: 'Bravo!')],
  numComments: 1,
);

Widget _app() => ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(_me),
        userKeyProvider.overrideWithValue('u1'),
        postProvider('p1').overrideWith((ref) async => _post),
      ],
      child: const MaterialApp(home: PostDetailScreen(postId: 'p1')),
    );


void main() {
  testWidgets('i commenti si aprono in un pannello: su a tutto schermo, giù si chiude', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    // nel dettaglio i commenti non si vedono finché non apri il pannello
    expect(find.text('Bravo!'), findsNothing);
    await tester.tap(find.text('Commenti · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Bravo!'), findsOneWidget);

    // trascinato in su arriva a tutto schermo
    final half = tester.getRect(find.byType(DraggableScrollableSheet)).height;
    await tester.drag(find.text('Bravo!'), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(DraggableScrollableSheet)).height, greaterThan(half));

    // trascinato in giù fino in fondo si chiude
    await tester.drag(find.text('Bravo!'), const Offset(0, 800));
    await tester.pumpAndSettle();
    expect(find.text('Bravo!'), findsNothing);
  });
}
