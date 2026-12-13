// DECISIONS 082: place names typed in lower case get capitals, Lemon's
// messages from one turn come one at a time, and popular spots load quietly
// (dots only after "Suggest some", DECISIONS 088). Fake services only; never a live backend.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/chat/lemon_chat_controller.dart';
import 'package:travel_planner_frontend/models/chat_models.dart';
import 'package:travel_planner_frontend/services/chat_settings.dart';
import 'package:travel_planner_frontend/widgets/chat_parts.dart';
import 'package:travel_planner_frontend/widgets/lemon_chat_panel.dart';

import 'lemon_free_mode_test.dart' show QueueLemonApi;

void main() {
  group('Place names', () {
    test('Lower-case places get capitals; others stay as written', () {
      const cases = {
        'kuala lumpur, malaysia': 'Kuala Lumpur, Malaysia',
        'kyoto': 'Kyoto',
        'isle of skye': 'Isle of Skye',
        'rio de janeiro': 'Rio de Janeiro',
        'the hague': 'The Hague',
        'saint-tropez': 'Saint-Tropez',
        'New York City': 'New York City',
        'USA': 'USA',
        'McAllen': 'McAllen',
      };
      cases.forEach((typed, shown) {
        expect(LemonChatController.tidyPlace(typed), shown, reason: typed);
      });
    });
  });

  group('Pacing', () {
    test('The pause grows with the message before it, within bounds', () {
      // 3 s for a short message, up to 6 s for a long one (DECISIONS 085).
      expect(LemonChatPanel.paceFor(null), const Duration(seconds: 3));
      expect(LemonChatPanel.paceFor('x' * 40), const Duration(seconds: 3));
      expect(LemonChatPanel.paceFor('x' * 100),
          const Duration(milliseconds: 4500));
      expect(LemonChatPanel.paceFor('x' * 500), const Duration(seconds: 6));
    });

    for (final width in [360.0, 800.0, 1440.0]) {
      testWidgets('Lemon\'s second message waits its turn at $width px',
          (tester) async {
        final api = QueueLemonApi()
          ..replies.add(LemonChatResult(
              reply: 'First bubble here.\n\nSecond bubble here.'));
        final c = LemonChatController(
            api: api, mode: ChatMode.free, settings: MemoryChatSettingsStore());
        addTearDown(c.dispose);
        c.startIfNeeded();
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: SizedBox(
                    width: width < 500 ? width : 420,
                    height: 900,
                    child: LemonChatPanel(controller: c, onClose: () {})))));
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byType(TextField), 'Kyoto for a few days in spring');
        await tester.tap(find.byTooltip('Send message'));
        await tester.pump();
        await tester.pump();
        // Both are in the chat; only the first is on screen yet.
        expect(c.messages.where((m) => m.text == 'Second bubble here.'),
            hasLength(1));
        expect(find.text('First bubble here.'), findsOneWidget);
        expect(find.text('Second bubble here.'), findsNothing);
        expect(find.bySemanticsLabel('Lemon is typing…'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Second bubble here.'), findsNothing);
        await tester.pumpAndSettle();
        expect(find.text('Second bubble here.'), findsOneWidget);
        expect(find.byType(TypingDots), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Popular spots load quietly until asked for', () {
    test('Dots only after "Suggest some", in free text and guided', () {
      final free = LemonChatController(
          api: QueueLemonApi(),
          mode: ChatMode.free,
          settings: MemoryChatSettingsStore());
      addTearDown(free.dispose);
      free.startIfNeeded();
      free
        ..spotsStatus = 'loading'
        ..nextField = 'hotel';
      expect(free.findingSpots, isFalse);
      free.nextField = 'confirm';
      expect(free.findingSpots, isFalse);
      // On the spots step Lemon asks first: no dots while they load quietly
      // (DECISIONS 088).
      free.nextField = 'must_visit';
      expect(free.findingSpots, isFalse);
      free.suggestSpots();
      expect(free.findingSpots, isTrue);

      final guided = LemonChatController(
          api: QueueLemonApi(),
          mode: ChatMode.guided,
          settings: MemoryChatSettingsStore());
      addTearDown(guided.dispose);
      guided.startIfNeeded();
      guided
        ..spotsStatus = 'loading'
        ..nextField = 'must_visit';
      expect(guided.findingSpots, isFalse);
      guided.suggestSpots();
      expect(guided.findingSpots, isTrue);
    });
  });
}
