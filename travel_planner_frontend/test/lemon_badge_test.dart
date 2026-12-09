// DECISIONS 083: the unread badge and lemon-yellow halo on Lemon's button,
// and chat bubbles that pop in. Fake services only; never a live backend.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/config/app_theme.dart';
import 'package:travel_planner_frontend/widgets/chat_bubble.dart';
import 'package:travel_planner_frontend/widgets/chat_parts.dart';
import 'package:travel_planner_frontend/widgets/lemon_bubble.dart';
import 'package:travel_planner_frontend/widgets/lemon_motion.dart';

import 'chat_restyle_test.dart' show panel;

Future<void> button(WidgetTester tester, {int unread = 0}) async {
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Stack(children: [
    Positioned(
        right: 20,
        bottom: 16,
        child: LemonBubble(onTap: () {}, unread: unread)),
  ]))));
  await tester.pump();
}

void main() {
  group('Unread badge', () {
    testWidgets('No badge with nothing new', (tester) async {
      await button(tester);
      expect(find.byKey(const ValueKey('lemon-unread')), findsNothing);
      expect(find.bySemanticsLabel('Ask Lemon'), findsOneWidget);
    });

    testWidgets('The count shows in red at the button\'s corner',
        (tester) async {
      await button(tester, unread: 3);
      final badge = find.byKey(const ValueKey('lemon-unread'));
      expect(badge, findsOneWidget);
      expect(find.descendant(of: badge, matching: find.text('3')),
          findsOneWidget);
      final box = tester.widget<Container>(badge).decoration as BoxDecoration;
      expect(box.color, LemonBubble.badgeColor);
      final launcher = tester.getRect(find.byType(Material).last);
      final mark = tester.getRect(badge);
      expect(mark.right, greaterThan(launcher.right - 12));
      expect(mark.top, lessThan(launcher.top + 12));
      expect(find.bySemanticsLabel('Ask Lemon, 3 new messages'),
          findsOneWidget);
    });

    testWidgets('One message reads singular; ten or more read 9+',
        (tester) async {
      await button(tester, unread: 1);
      expect(find.bySemanticsLabel('Ask Lemon, 1 new message'), findsOneWidget);
      await button(tester, unread: 12);
      expect(find.text('9+'), findsOneWidget);
    });
  });

  testWidgets('The halo is lemon yellow and pulses wider', (tester) async {
    await button(tester);
    final ring = tester.widget<PulseRing>(find.byType(PulseRing));
    expect(ring.color, AppTheme.accentLemon);
    expect(ring.spread, greaterThan(.16));
    // No sky-blue border competing with it.
    final shape = tester.widget<Material>(find.byType(Material).last).shape
        as RoundedRectangleBorder;
    expect(shape.side, BorderSide.none);
  });

  testWidgets('Chat bubbles pop in from their tail corner', (tester) async {
    await panel(tester, field: 'destination');
    final greeting = tester.widget<RiseIn>(find
        .ancestor(
            of: find.byType(ChatBubbleWidget).first,
            matching: find.byType(RiseIn))
        .first);
    expect(greeting.pop, isTrue);
    expect(greeting.origin, Alignment.bottomLeft);
  });
}
