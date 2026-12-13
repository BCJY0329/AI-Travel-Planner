// The free-text spots step (DECISIONS 084, 088): after the hotel, Lemon asks
// first and shows the popular spots only on "Suggest some"; typed spots keep
// being asked about until the traveller says no; only then the brief. Typed
// spots split at commas. The brief's must-visit Change goes back to the list.
// Fake services only; never a live backend.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/chat/chat_message.dart';
import 'package:travel_planner_frontend/chat/lemon_chat_controller.dart';
import 'package:travel_planner_frontend/models/chat_models.dart';
import 'package:travel_planner_frontend/models/itinerary_models.dart';

import 'lemon_phase2_test.dart'
    show Phase2Api, paris, parisSpots, free, pumpPanel, reveal, said, tapReply;

/// Remembers what Lemon was sent; spots can be held back to look "loading".
class StepApi extends Phase2Api {
  final List<List<ChatTurn>> sent = [];
  Completer<SpotsResult>? held;

  @override
  Future<LemonChatResult> sendChatTurn(
      {required List<ChatTurn> messages,
      required String provider,
      String? planSummary,
      int? planDays,
      String? planDestination}) {
    sent.add(List.of(messages));
    return super.sendChatTurn(
        messages: messages,
        provider: provider,
        planSummary: planSummary,
        planDays: planDays,
        planDestination: planDestination);
  }

  @override
  Future<SpotsResult> getPopularSpots(String destination,
          {List<String> interests = const []}) =>
      held?.future ?? super.getPopularSpots(destination, interests: interests);
}

const louvre = MustVisitPlace(
    name: 'Louvre Museum', status: 'verified', placeId: 'louvre');
const eiffel = MustVisitPlace(
    name: 'Eiffel Tower', status: 'verified', placeId: 'eiffel');
const notreDame =
    MustVisitPlace(name: 'Notre-Dame de Paris', status: 'verified', placeId: 'nd');

bool briefShown(LemonChatController c) => said(c, 'Tap any detail to change it');

void main() {
  group('Typed spots split at commas', () {
    test('Each name is a spot, with capitals for lower-case names', () {
      expect(LemonChatController.spotNames('batu caves, KLCC, Muzium Negara'),
          ['Batu Caves', 'KLCC', 'Muzium Negara']);
      expect(LemonChatController.spotNames('Louvre,  Eiffel Tower, and Orsay.'),
          ['Louvre', 'Eiffel Tower', 'Orsay']);
      expect(LemonChatController.spotNames('Louvre, louvre'), ['Louvre']);
      expect(LemonChatController.spotNames('Gardens by the Bay'),
          ['Gardens by the Bay']);
    });

    test('A message about the trip itself is not a list of spots', () {
      expect(LemonChatController.spotNames('make it 3 days'), isNull);
      expect(LemonChatController.spotNames('actually we are 2 people'), isNull);
      expect(LemonChatController.spotNames(' , '), isNull);
    });

    test('"No", "skip" and "that\'s all" end the step; a place does not', () {
      for (final text in [
        'no',
        'No thanks',
        'nope, that\'s all',
        "that's it",
        'skip',
        'skip ahead',
        'go ahead',
        "I'm good",
        'nothing else',
        'show me the brief',
      ]) {
        expect(LemonChatController.spotsDone.hasMatch(text), isTrue,
            reason: text);
      }
      for (final text in ['no, add the Louvre', 'Notre-Dame', 'nobu']) {
        expect(LemonChatController.spotsDone.hasMatch(text), isFalse,
            reason: text);
      }
    });
  });

  group('The spots step (DECISIONS 084)', () {
    test('Lemon asks until the traveller says no; only then the brief',
        () async {
      final api = StepApi()
        ..spots = parisSpots
        ..replies.addAll([
          paris(),
          paris(mustVisit: [louvre, eiffel]),
          paris(mustVisit: [louvre, eiffel, notreDame]),
        ]);
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('2 days in Paris');
      await pumpEventQueue();
      expect(c.nextField, 'must_visit');
      expect(c.controlField, 'must_visit');
      // Lemon asks first (DECISIONS 088): the list waits for "Suggest some",
      // and the spots loading quietly meanwhile show no dots.
      expect(c.spotsStatus, 'ready');
      expect(c.messages.where((m) => m.type == ChatMessageType.spots),
          isEmpty);
      expect(c.findingSpots, isFalse);
      expect(said(c, LemonChatController.spotsQuestion('Paris, France')),
          isTrue);
      expect(c.suggestedReplies, ['Suggest some', 'You pick', 'No thanks']);
      expect(said(c, 'Got it! 🎯'), isFalse);
      expect(briefShown(c), isFalse);

      await c.handleUserInput('louvre museum, Eiffel Tower');
      // Lemon reads a plain list, one name after another.
      expect(api.sent.last.last.content,
          'We must visit Louvre Museum, Eiffel Tower.');
      expect(said(c, 'Added Louvre Museum and Eiffel Tower to your trip! 📍'),
          isTrue);
      expect(said(c, LemonChatController.moreSpotsQuestion), isTrue);
      expect(c.nextField, 'must_visit');
      expect(briefShown(c), isFalse);

      await c.handleUserInput('Notre-Dame de Paris');
      expect(said(c, 'Added Notre-Dame de Paris to your trip!'), isTrue);
      expect(briefShown(c), isFalse);

      await c.handleUserInput("no, that's all");
      expect(api.sent, hasLength(3), reason: '"no" needs no call');
      expect(c.controlField, 'confirm');
      expect(briefShown(c), isTrue);
      expect(c.mustVisit.map((m) => m.name),
          ['Louvre Museum', 'Eiffel Tower', 'Notre-Dame de Paris']);
      await c.confirmTrip();
      expect(api.planned!.mustVisit, hasLength(3));
    });

    test('A spot already on the trip is said once more, then the question',
        () async {
      final api = StepApi()
        ..spots = parisSpots
        ..replies.addAll([
          paris(),
          paris(mustVisit: [louvre]),
          paris(mustVisit: [louvre]),
        ]);
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('2 days in Paris');
      await pumpEventQueue();
      await c.handleUserInput('Louvre Museum');
      await c.handleUserInput('Louvre Museum');
      expect(said(c, 'Louvre Museum is already on your trip!'), isTrue);
      expect(c.nextField, 'must_visit');
    });

    test('Typing "surprise me" lets Lemon pick, then the brief', () async {
      final api = StepApi()
        ..spots = parisSpots
        ..replies.add(paris());
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('2 days in Paris');
      await pumpEventQueue();
      await c.handleUserInput('surprise me');
      expect(c.spotsToLemon, isTrue);
      expect(c.mustVisit.map((m) => m.name), ['Eiffel Tower', 'Louvre Museum']);
      expect(c.controlField, 'confirm');
      expect(briefShown(c), isTrue);
      // No list, and no "any other spots?" (DECISIONS 088).
      expect(c.messages.where((m) => m.type == ChatMessageType.spots),
          isEmpty);
      expect(said(c, LemonChatController.moreSpotsQuestion), isFalse);
    });

    test('Typing "suggest some" shows the list; the step goes on after it',
        () async {
      final api = StepApi()
        ..spots = parisSpots
        ..replies.add(paris());
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('2 days in Paris');
      await pumpEventQueue();
      for (final words in ['any ideas?', 'not sure']) {
        expect(LemonChatController.suggestWords.hasMatch(words), isTrue,
            reason: words);
      }
      await c.handleUserInput('Suggest some');
      expect(c.messages.where((m) => m.type == ChatMessageType.spots),
          hasLength(1));
      expect(c.nextField, 'must_visit');
      expect(briefShown(c), isFalse);
      expect(c.suggestedReplies, ['You pick', 'No thanks']);
      await c.handleUserInput('No thanks');
      expect(c.controlField, 'confirm');
      expect(briefShown(c), isTrue);
    });

    for (final (answer, names) in [
      ('Add to mine', ['Louvre Museum', 'Eiffel Tower']),
      ('Pick them all', ['Eiffel Tower', 'Louvre Museum']),
    ]) {
      test('"You pick" after typed spots asks first; "$answer" answers',
          () async {
        final api = StepApi()
          ..spots = parisSpots
          ..replies.addAll([paris(), paris(mustVisit: [louvre])]);
        final c = free(api);
        addTearDown(c.dispose);
        await c.handleUserInput('2 days in Paris');
        await pumpEventQueue();
        await c.handleUserInput('Louvre Museum');
        expect(c.mustVisit.map((m) => m.name), ['Louvre Museum']);
        await c.handleUserInput('You pick');
        // She asks before picking over the traveller's own spot.
        expect(c.spotsMixAsked, isTrue);
        expect(c.suggestedReplies, ['Add to mine', 'Pick them all']);
        expect(briefShown(c), isFalse);
        await c.handleUserInput(answer);
        expect(c.spotsMixAsked, isFalse);
        expect(c.mustVisit.map((m) => m.name), names);
        expect(
            c.mustVisit.map((m) => m.byLemon),
            answer == 'Add to mine' ? [false, true] : [true, true]);
        // No "any other spots?" after "You pick": only the one asked when
        // the typed Louvre was added.
        expect(
            c.messages
                .where((m) =>
                    m.text?.contains(LemonChatController.moreSpotsQuestion) ==
                    true)
                .length,
            1);
        expect(c.controlField, 'confirm');
        expect(briefShown(c), isTrue);
      });
    }

    test('Tapping spots and Continue ends the step too', () async {
      final api = StepApi()
        ..spots = parisSpots
        ..replies.add(paris());
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('2 days in Paris');
      await pumpEventQueue();
      await c.handleUserInput('Suggest some');
      c.toggleSpot(parisSpots.spots[2]);
      c.confirmSpots();
      expect(said(c, 'Must-visit: Notre-Dame de Paris'), isTrue);
      expect(c.controlField, 'confirm');
      expect(briefShown(c), isTrue);
    });

    test('Still loading: no dots until "Suggest some", then the list',
        () async {
      final api = StepApi()
        ..held = Completer()
        ..replies.add(paris());
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('2 days in Paris');
      expect(c.nextField, 'must_visit');
      // She asks first: no dots and no list while the spots load quietly.
      expect(c.findingSpots, isFalse);
      expect(said(c, LemonChatController.spotsQuestion('Paris, France')),
          isTrue);
      expect(said(c, 'Let me find some popular ones'), isFalse);
      expect(c.messages.where((m) => m.type == ChatMessageType.spots),
          isEmpty);
      await c.handleUserInput('Suggest some');
      // Only now the traveller waits, behind the dots.
      expect(c.findingSpots, isTrue);
      expect(c.suggestedReplies, isEmpty);
      expect(c.messages.where((m) => m.type == ChatMessageType.spots),
          isEmpty);
      api.held!.complete(parisSpots);
      await pumpEventQueue();
      expect(c.findingSpots, isFalse);
      expect(c.messages.where((m) => m.type == ChatMessageType.spots),
          hasLength(1));
      expect(briefShown(c), isFalse);
    });

    test('None found after all: she still asks; "Suggest some" says so',
        () async {
      final api = StepApi()
        ..held = Completer()
        ..replies.add(paris());
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('2 days in Paris');
      api.held!.complete(const SpotsResult(status: 'none', destination: ''));
      await pumpEventQueue();
      // No skipping the question: places can still be typed (DECISIONS 088).
      expect(c.nextField, 'must_visit');
      expect(said(c, "I couldn't find popular spots"), isFalse);
      expect(briefShown(c), isFalse);
      await c.handleUserInput('Suggest some');
      expect(said(c, "I couldn't find popular spots"), isTrue);
      expect(c.nextField, 'must_visit');
      await c.handleUserInput('No thanks');
      expect(c.controlField, 'confirm');
      expect(briefShown(c), isTrue);
    });

    test('Answering something else passes over the question, with no re-ask',
        () async {
      final api = StepApi()
        ..spots = parisSpots
        ..replies.addAll([paris(), paris(travelers: 3)]);
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('2 days in Paris');
      await pumpEventQueue();
      await c.handleUserInput('actually 3 of us');
      expect(c.travelers, 3);
      expect(c.mustVisit, isEmpty);
      expect(c.controlField, 'confirm');
      expect(briefShown(c), isTrue);
      expect(c.messages.where((m) => m.type == ChatMessageType.spots),
          isEmpty);
      expect(
          c.messages
              .where((m) =>
                  m.text == LemonChatController.spotsQuestion('Paris, France'))
              .length,
          1);
    });
  });

  group('Change on the brief goes back to the spots list (DECISIONS 084)', () {
    testWidgets('Scrolls up, lights the list, and Back to brief returns',
        (tester) async {
      for (final width in [360.0, 800.0, 1440.0]) {
        final api = StepApi()
          ..spots = parisSpots
          ..replies.add(paris());
        final c = free(api);
        await pumpPanel(tester, c, width: width);
        await tester.enterText(find.byType(TextField), '2 days in Paris');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();
        // The suggested replies (DECISIONS 088): ask for the list, then pass.
        await reveal(tester, find.text('Suggest some'));
        expect(find.text('You pick'), findsOneWidget);
        await tapReply(tester, 'Suggest some');
        expect(find.text('Louvre Museum'), findsWidgets);
        await tapReply(tester, 'No thanks');
        expect(c.controlField, 'confirm', reason: 'width $width');

        final change = find.bySemanticsLabel('Change must-visit spots');
        await reveal(tester, change);
        await tester.tap(change);
        // The scroll up (about 0.4 s), then the light comes on.
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        // No picker under the brief: the list in the chat is the picker.
        expect(c.editingField, isNull, reason: 'width $width');
        expect(find.text('Back to brief'), findsOneWidget);
        // The spots message is lit, and goes back to plain after 1.5 s.
        Color? glow() => (tester
                .widget<AnimatedContainer>(find.byWidgetPredicate(
                    (w) => w is AnimatedContainer && w.key is GlobalKey))
                .decoration as BoxDecoration?)
            ?.color;
        expect(glow()!.a, greaterThan(0), reason: 'width $width');
        await tester.pump(const Duration(milliseconds: 1600));
        expect(glow()!.a, 0, reason: 'width $width');

        // A tap on a spot stays where it is.
        await tester.tap(find.text('Louvre Museum').first);
        await tester.pumpAndSettle();
        expect(c.mustVisit.map((m) => m.name), ['Louvre Museum']);
        expect(find.text('Back to brief'), findsOneWidget);

        await tester.tap(find.text('Back to brief'));
        await tester.pumpAndSettle();
        expect(find.text('Back to brief'), findsNothing);
        expect(find.bySemanticsLabel('Remove Louvre Museum'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'width $width');
        c.dispose();
      }
    });

    testWidgets('With no list to go back to, Change opens the picker',
        (tester) async {
      final api = StepApi()..replies.add(paris()); // no spots found
      final c = free(api);
      await pumpPanel(tester, c);
      await tester.enterText(find.byType(TextField), '2 days in Paris');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      // Never asked for the list: nothing in the chat to go back to.
      await tapReply(tester, 'No thanks');
      final change = find.bySemanticsLabel('Change must-visit spots');
      await reveal(tester, change);
      await tester.tap(change);
      await tester.pumpAndSettle();
      expect(c.editingField, 'must_visit');
      expect(find.text('Back to brief'), findsNothing);
      c.dispose();
    });
  });
}
