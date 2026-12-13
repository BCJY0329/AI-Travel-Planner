// DECISIONS 085, 088: Lemon shows popular spots six at a time (once the
// traveller asks with "Suggest some") with "Show me more" (button or typed)
// for only new ones; her step messages are short, with
// the example in the text box; the chat scrolls only to the top of her newest
// message; the header says "Your personal travel planner" and the brief's
// lines use Outfit. Fake services only; never a live backend.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/chat/chat_message.dart';
import 'package:travel_planner_frontend/chat/lemon_chat_controller.dart';
import 'package:travel_planner_frontend/config/app_theme.dart';
import 'package:travel_planner_frontend/models/chat_models.dart';
import 'package:travel_planner_frontend/models/itinerary_models.dart';
import 'package:travel_planner_frontend/widgets/chat_bubble.dart';

import 'lemon_phase2_test.dart'
    show Phase2Api, paris, free, pumpPanel, tapReply;

/// Fourteen spots: batches of 6, 6 and 2.
final manySpots = SpotsResult(status: 'ready', destination: 'Paris', spots: [
  for (var i = 1; i <= 14; i++)
    PopularSpot(
        name: 'Spot $i',
        placeId: 'spot-$i',
        lat: 48.85,
        lon: 2.35,
        popularity: 100 - i,
        kind: 'museum'),
]);

List<ChatMessage> spotMessages(LemonChatController c) =>
    c.messages.where((m) => m.type == ChatMessageType.spots).toList();

/// On the spots step: Lemon has asked and shown no list (DECISIONS 088).
Future<LemonChatController> onSpotsStep() async {
  final api = Phase2Api()
    ..spots = manySpots
    ..replies.add(paris());
  final c = free(api);
  await c.handleUserInput('2 days in Paris');
  await pumpEventQueue();
  return c;
}

/// The traveller asked for ideas: the first six are in the chat.
Future<LemonChatController> withList() async {
  final c = await onSpotsStep();
  await c.handleUserInput('Suggest some');
  return c;
}

void main() {
  group('Spots six at a time', () {
    test('The first list holds the six most popular, once asked for', () async {
      final c = await onSpotsStep();
      addTearDown(c.dispose);
      expect(c.nextField, 'must_visit');
      expect(spotMessages(c), isEmpty, reason: 'she asks first');
      await c.handleUserInput('Suggest some');
      expect(c.nextField, 'must_visit');
      final lists = spotMessages(c);
      expect(lists, hasLength(1));
      expect(lists.single.spots.map((s) => s.name),
          ['Spot 1', 'Spot 2', 'Spot 3', 'Spot 4', 'Spot 5', 'Spot 6']);
      expect(
          lists.single.text,
          'Here are some popular spots in Paris, France! 📍 Tap any you like, '
          'or type names with a comma between each.');
      expect(c.hasMoreSpots, isTrue);
    });

    test('Show me more sends only new spots, then says when none are left',
        () async {
      final c = await withList();
      addTearDown(c.dispose);
      c.moreSpots();
      expect(c.messages[c.messages.length - 2].text, 'Show me more');
      var lists = spotMessages(c);
      expect(lists, hasLength(2));
      expect(lists[1].text, 'Here are a few more! 📍');
      expect(lists[1].spots.map((s) => s.name),
          ['Spot 7', 'Spot 8', 'Spot 9', 'Spot 10', 'Spot 11', 'Spot 12']);
      c.moreSpots();
      lists = spotMessages(c);
      expect(lists[2].text, 'Here are the last few I found! 📍');
      expect(lists[2].spots.map((s) => s.name), ['Spot 13', 'Spot 14']);
      expect(c.hasMoreSpots, isFalse);
      // Typed after the last batch.
      await c.handleUserInput('show me more');
      expect(c.messages.last.text, "That's all the popular spots I found! 📍");
      expect(spotMessages(c), hasLength(3));
      // Still on the spots step.
      expect(c.nextField, 'must_visit');
    });

    test('Typed "more" asks for the next batch; other words do not', () async {
      final c = await withList();
      addTearDown(c.dispose);
      for (final text in ['Show me more', 'more spots please', 'any more?']) {
        expect(LemonChatController.moreSpotsWords.hasMatch(text), isTrue,
            reason: text);
      }
      for (final text in ['no more', 'Louvre, more cafes', 'nope']) {
        expect(LemonChatController.moreSpotsWords.hasMatch(text), isFalse,
            reason: text);
      }
      await c.handleUserInput('more please');
      expect(spotMessages(c), hasLength(2));
      expect(c.messages[c.messages.length - 2].text, 'more please');
    });

    test('A picked spot stays picked', () async {
      final c = await withList();
      addTearDown(c.dispose);
      c.toggleSpot(manySpots.spots[1]);
      c.moreSpots();
      expect(c.isMustVisit(spotMessages(c).first.spots[1]), isTrue);
      expect(c.mustVisit.map((m) => m.name), ['Spot 2']);
    });

    for (final width in [360.0, 800.0, 1440.0]) {
      testWidgets('The button sits under the newest list only at $width px',
          (tester) async {
        final api = Phase2Api()
          ..spots = manySpots
          ..replies.add(paris());
        final c = free(api);
        addTearDown(c.dispose);
        await pumpPanel(tester, c, width: width);
        await c.handleUserInput('2 days in Paris');
        await tester.pumpAndSettle();
        // No list until she is asked (DECISIONS 088).
        expect(find.text('Spot 1'), findsNothing);
        await tapReply(tester, 'Suggest some');
        final more = find.byKey(const ValueKey('show-more-spots'));
        await tester.ensureVisible(more);
        await tester.pumpAndSettle();
        expect(find.text('Spot 6'), findsOneWidget);
        expect(find.text('Spot 7'), findsNothing);
        await tester.tap(more);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Spot 12'));
        expect(find.text('Spot 7'), findsOneWidget);
        expect(find.text('Spot 13'), findsNothing);
        expect(more, findsOneWidget);
        await tester.ensureVisible(more);
        await tester.pumpAndSettle();
        await tester.tap(more);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Spot 14'));
        expect(more, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Short messages, examples in the text box', () {
    test('Step examples are in the placeholder', () async {
      final c = free(Phase2Api());
      addTearDown(c.dispose);
      expect(c.inputHint, 'e.g. 5 days in Kyoto from Dec 3, two of us');
      c.nextField = 'dates';
      expect(c.inputHint, 'e.g. 3 to 7 March');
      c.nextField = 'hotel';
      expect(c.inputHint, "Your hotel's name and area");
      c.nextField = 'confirm';
      expect(c.inputHint, 'Type something for Lemon');
      // The spots step: no example until Lemon has shown some spots
      // (DECISIONS 088 asks first); the plain hint says how to answer.
      final d = await onSpotsStep();
      addTearDown(d.dispose);
      expect(d.inputHint, 'Place names, with a comma between each');
      await d.handleUserInput('Suggest some');
      expect(d.inputHint, 'e.g. Spot 1, Spot 2');
    });

    test('Step questions are a sentence or two; the greeting stays warm',
        () async {
      final c = await withList();
      addTearDown(c.dispose);
      expect(c.messages.first.text, LemonChatController.greeting);
      final steps = c.messages
          .skip(1)
          .where((m) => m.sender == ChatSender.bot)
          .map((m) => m.text!);
      for (final text in steps) {
        expect(text.length, lessThan(130), reason: text);
        expect(text.contains('like “'), isFalse, reason: text);
      }
    });
  });

  group('Scroll and type', () {
    testWidgets('A long reply is read from its top', (tester) async {
      final long = List.filled(60, 'Paris has a lot to see.').join(' ');
      final api = Phase2Api()
        ..replies.add(LemonChatResult(reply: long, nextField: 'destination'));
      final c = free(api);
      addTearDown(c.dispose);
      await pumpPanel(tester, c, width: 800);
      await c.handleUserInput('Tell me about Paris');
      await tester.pumpAndSettle();
      final list = tester.getRect(find.byType(Scrollable).first);
      final bubble = tester.getRect(find.textContaining('Paris has a lot'));
      expect(bubble.top, greaterThanOrEqualTo(list.top));
      expect(bubble.top, lessThan(list.top + 60));
    });

    testWidgets('The header tagline and the brief use Outfit', (tester) async {
      final api = Phase2Api()..replies.add(paris());
      final c = free(api);
      addTearDown(c.dispose);
      await pumpPanel(tester, c, width: 800);
      await c.handleUserInput('2 days in Paris');
      await tester.pumpAndSettle();
      await tapReply(tester, 'No thanks'); // the spots question, then the brief
      final tagline =
          tester.widget<Text>(find.text('Your personal travel planner'));
      expect(tagline.style?.fontFamily, AppTheme.buttonFont);
      expect(tagline.style?.fontWeight, FontWeight.w700);
      expect(c.controlField, 'confirm');
      final dates = find.textContaining('→');
      await tester.ensureVisible(dates);
      expect(tester.widget<Text>(dates).style?.fontFamily, AppTheme.buttonFont);
      expect(tester.widget<Text>(find.text('Dates')).style?.fontFamily,
          AppTheme.buttonFont);
    });
  });

  group('Room between messages', () {
    for (final (grouped, gap) in [(false, 14.0), (true, 6.0)]) {
      testWidgets('${grouped ? 'Same sender' : 'New sender'}: $gap px above',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: ChatBubbleWidget(
                    message: ChatMessage.text(ChatSender.bot, 'Hello!'),
                    grouped: grouped,
                    onQuickReply: (_) {},
                    onPickDate: (_) {}))));
        final pad = tester
            .widgetList<Padding>(find.descendant(
                of: find.byType(ChatBubbleWidget),
                matching: find.byType(Padding)))
            .first
            .padding as EdgeInsets;
        expect(pad.top, gap);
      });
    }
  });
}
