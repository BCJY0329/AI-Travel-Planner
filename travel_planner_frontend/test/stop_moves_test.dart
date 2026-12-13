// Moving stops (DECISIONS 077): drag or Move to… within a day, the chat
// across days, Undo, and Lemon always reading the newest plan.
// Fake services only; never a live backend.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/chat/lemon_chat_controller.dart';
import 'package:travel_planner_frontend/models/chat_models.dart';
import 'package:travel_planner_frontend/models/itinerary_models.dart';
import 'package:travel_planner_frontend/screens/views/itinerary_view.dart';

import 'lemon_free_mode_test.dart' show QueueLemonApi, free, noSpots, said, startIso, endIso;

ItineraryActivity at(String time, String name) =>
    ItineraryActivity(time: time, activity: 'Visit $name', location: name);

ItineraryDay day1() => ItineraryDay(day: 1, date: '2026-12-11', activities: [
      at('09:00', 'Fushimi Inari'),
      at('11:30', 'Gion'),
      at('14:00', 'Kiyomizu-dera'),
      at('16:30', 'Yasaka Shrine'),
    ], warnings: const [
      ReachWarning(kind: 'too_far', fromStop: 1, toStop: 2),
      ReachWarning(
          kind: 'time_clash', fromStop: 3, toStop: 3, clash: 'unreadable'),
    ]);

ItineraryDay day2() => ItineraryDay(day: 2, date: '2026-12-12', activities: [
      at('10:00', 'Arashiyama'),
      at('15:00', 'Nijo Castle'),
    ]);

List<String> order(ItineraryDay d) =>
    [for (final a in d.activities) '${a.time} ${a.location}'];

/// Plans two days, the second of which the chat can move stops onto.
class TwoDayApi extends QueueLemonApi {
  @override
  Future<ItineraryResponse> planTrip(TripRequest value) async {
    planned = value;
    return ItineraryResponse(
        destination: value.destination,
        providerUsed: 'groq',
        days: [day1(), day2()]);
  }
}

Future<LemonChatController> withPlan(TwoDayApi api) async {
  api.replies.add(LemonChatResult(
      reply: 'Kyoto, lovely!',
      destination: 'Kyoto',
      startDate: startIso,
      endDate: endIso,
      hotelChoice: 'lemon',
      destinationStatus: 'verified',
      nextField: 'confirm'));
  final c = free(api);
  await c.handleUserInput('Kyoto for 4 days');
  // Lemon asks about places before the brief (DECISIONS 088).
  await noSpots(c);
  await c.confirmTrip();
  return c;
}

Future<void> show(WidgetTester tester, ItineraryResponse trip,
    {void Function(int, int, int)? onMove,
    VoidCallback? onOpenLemon,
    double width = 1440}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: ItineraryView(
              itinerary: trip,
              onOpenLemon: onOpenLemon ?? () {},
              onEdit: (_) {},
              onMove: onMove))));
  await tester.pumpAndSettle();
}

ItineraryResponse plan({String provider = 'groq'}) => ItineraryResponse(
    destination: 'Kyoto, Japan', providerUsed: provider, days: [day1(), day2()]);

void main() {
  group('Times stay with the slots', () {
    test('Within a day the moved stop takes the slot it lands in', () {
      final moved = moveWithinDay(day1(), 3, 0);
      expect(order(moved), [
        '09:00 Yasaka Shrine',
        '11:30 Fushimi Inari',
        '14:00 Gion',
        '16:30 Kiyomizu-dera',
      ]);
      expect(order(moveWithinDay(day1(), 0, 2)), [
        '09:00 Gion',
        '11:30 Kiyomizu-dera',
        '14:00 Fushimi Inari',
        '16:30 Yasaka Shrine',
      ]);
      // Travel warnings go (the travel rows reload them); time clashes stay,
      // since each slot keeps its time.
      expect([for (final w in moved.warnings) w.kind], ['time_clash']);
    });

    test('Across days the stop keeps its time and goes in time order', () {
      final (left, added, position) = moveAcrossDays(day1(), 2, day2());
      expect(order(left),
          ['09:00 Fushimi Inari', '11:30 Gion', '16:30 Yasaka Shrine']);
      expect(order(added),
          ['10:00 Arashiyama', '14:00 Kiyomizu-dera', '15:00 Nijo Castle']);
      expect(position, 1);
      expect(left.warnings, isEmpty);
      final late = ItineraryDay(day: 1, activities: [
        at('Evening', 'Pontocho'),
        at('09:00', 'Gion'),
      ]);
      final (_, end, last) = moveAcrossDays(late, 0, day2());
      expect((last, end.activities.last.location), (2, 'Pontocho'));
    });

    test('Says where a stop would land', () {
      final stops = day1().activities;
      expect(moveSlotLabel(stops, 2, 0), 'First, before Fushimi Inari');
      expect(moveSlotLabel(stops, 2, 1), 'Before Gion');
      expect(moveSlotLabel(stops, 2, 2), 'Where it is now');
      expect(moveSlotLabel(stops, 2, 3), 'Last, after Yasaka Shrine');
      expect(moveSlotLabel(stops, 0, 1), 'After Gion');
    });

    test('Reads a chat move', () {
      final edit = PlanEdit.fromJson(
          {'action': 'move_stop', 'day': 1, 'stop': 3, 'to_day': 2})!;
      expect((edit.action, edit.day, edit.stop, edit.toDay),
          ('move_stop', 1, 3, 2));
    });
  });

  group('The controller keeps one plan', () {
    test('A move updates the plan Lemon reads, and Undo puts it back',
        () async {
      final api = TwoDayApi();
      final c = await withPlan(api);
      addTearDown(c.dispose);
      final before = c.latestItinerary!;
      expect(c.canMoveStops, isTrue);
      expect(c.moveStop(1, 2, 0), isNull);
      expect(order(c.latestItinerary!.days.first).first, '09:00 Kiyomizu-dera');
      expect(identical(c.itineraryNotifier.value, c.latestItinerary), isTrue);
      expect(c.moveNotifier.value!.text, 'Moved Kiyomizu-dera to 09:00');
      // The next chat turn sends Lemon the moved plan.
      expect(LemonChatController.planSummary(c.latestItinerary!),
          contains('1. 09:00 Visit Kiyomizu-dera (Kiyomizu-dera)'));
      expect(c.undoMove(), isTrue);
      expect(identical(c.latestItinerary, before), isTrue);
      expect(c.undoMove(), isFalse); // only the latest move
    });

    test('Undo covers only the latest move', () async {
      final c = await withPlan(TwoDayApi());
      addTearDown(c.dispose);
      c.moveStop(1, 0, 1);
      c.moveStop(1, 2, 3);
      // Undo goes back one move only, then the older one is gone.
      expect(c.undoMove(), isTrue);
      expect(c.undoMove(), isFalse);
    });

    test('A move sets aside a waiting preview of that day', () async {
      final api = TwoDayApi()
        ..editResult = PlanEditResult(
            day: ItineraryDay(day: 1, activities: [at('10:00', 'Somewhere')]),
            providerUsed: 'groq');
      final c = await withPlan(api);
      addTearDown(c.dispose);
      await c.requestEdit(const PlanEdit(action: 'regenerate_day', day: 1),
          fromButton: true);
      expect(c.pendingPreview, isNotNull);
      c.moveStop(1, 0, 1);
      expect(c.pendingPreview, isNull);
      expect(said(c, 'I set aside my new take on day 1'), isTrue);
      // Accepting can no longer overwrite the move.
      c.acceptEdit();
      expect(order(c.latestItinerary!.days.first).first, '09:00 Gion');
    });

    test('A preview of another day stays', () async {
      final api = TwoDayApi()
        ..editResult = PlanEditResult(
            day: ItineraryDay(day: 2, activities: [at('10:00', 'Somewhere')]),
            providerUsed: 'groq');
      final c = await withPlan(api);
      addTearDown(c.dispose);
      await c.requestEdit(const PlanEdit(action: 'regenerate_day', day: 2),
          fromButton: true);
      c.moveStop(1, 0, 1);
      expect(c.pendingPreview, isNotNull);
      // Accepting it changes the plan, so the move can't be undone any more
      // (it would throw the accepted day away).
      c.acceptEdit();
      expect(c.latestItinerary!.days[1].activities.single.location, 'Somewhere');
      expect(c.undoMove(), isFalse);
      expect(order(c.latestItinerary!.days.first).first, '09:00 Gion');
    });

    test('Demo plans never move', () async {
      final c = LemonChatController(api: QueueLemonApi());
      addTearDown(c.dispose);
      expect(c.canMoveStops, isFalse);
      expect(c.moveStop(1, 0, 1), isNotNull);
    });
  });

  group('Across days through the chat', () {
    test('Lemon moves the stop herself and the plan updates', () async {
      final api = TwoDayApi();
      final c = await withPlan(api);
      addTearDown(c.dispose);
      api.replies.add(LemonChatResult(
          reply: 'On it! 🍋 Moving stop 3 from day 1 to day 2.',
          intent: 'edit_plan',
          edit: const PlanEdit(
              action: 'move_stop', day: 1, stop: 3, toDay: 2)));
      await c.handleUserInput('move stop 3 from day 1 to day 2');
      final days = c.latestItinerary!.days;
      expect(order(days[1]),
          ['10:00 Arashiyama', '14:00 Kiyomizu-dera', '15:00 Nijo Castle']);
      expect(days[0].activities.length, 3);
      expect(
          said(c,
              'Done! ✨ Kiyomizu-dera is now on day 2 at 14:00. Tap Undo on the itinerary'),
          isTrue);
      expect(said(c, 'On it!'), isFalse);
      expect(c.moveNotifier.value!.text, 'Moved Kiyomizu-dera to day 2');
      expect(api.edits, isEmpty); // no AI call for a move
      expect(c.undoMove(), isTrue);
      expect(c.latestItinerary!.days[1].activities.length, 2);
    });

    test('The only stop of a day stays', () async {
      final api = TwoDayApi();
      final c = await withPlan(api);
      addTearDown(c.dispose);
      c.moveStop(1, 0, 1); // something to compare with
      final before = c.latestItinerary;
      api.replies.add(LemonChatResult(
          reply: 'On it!',
          intent: 'edit_plan',
          edit: const PlanEdit(
              action: 'move_stop', day: 2, stop: 9, toDay: 1)));
      await c.handleUserInput('move stop 9 from day 2 to day 1');
      expect(identical(c.latestItinerary, before), isTrue);
      expect(said(c, 'Day 2 has 2 stops'), isTrue);
    });
  });

  group('On the itinerary', () {
    for (final width in [360.0, 800.0, 1440.0]) {
      testWidgets('Move to… picks a slot on the same day at $width px',
          (tester) async {
        final moves = <(int, int, int)>[];
        await show(tester, plan(),
            onMove: (d, f, t) => moves.add((d, f, t)), width: width);
        await tester.ensureVisible(find.byTooltip('More for stop 3').first);
        await tester.tap(find.byTooltip('More for stop 3').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Move to…'));
        await tester.pumpAndSettle();
        expect(find.text('Move stop 3'), findsOneWidget);
        expect(find.text('Kiyomizu-dera · now at 14:00'), findsOneWidget);
        expect(find.text('Where it is now'), findsOneWidget);
        // Nothing picked yet: Move is off.
        expect(
            tester
                .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Move'))
                .onPressed,
            isNull);
        await tester.tap(find.text('First, before Fushimi Inari'));
        await tester.pumpAndSettle();
        expect(find.text('New order · times stay with their slots'),
            findsOneWidget);
        expect(find.text('09:00  Kiyomizu-dera'), findsOneWidget);
        await tester.tap(find.widgetWithText(ElevatedButton, 'Move'));
        await tester.pumpAndSettle();
        expect(moves, [(1, 2, 0)]);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('"Ask Lemon in the chat" opens the chat', (tester) async {
      var opened = 0;
      await show(tester, plan(), onMove: (_, __, ___) {}, onOpenLemon: () => opened++);
      await tester.tap(find.byTooltip('More for stop 1').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ask Lemon in the chat'));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(find.text('Move stop 1'), findsNothing);
    });

    testWidgets('Dragging the handle moves a stop', (tester) async {
      final moves = <(int, int, int)>[];
      await show(tester, plan(), onMove: (d, f, t) => moves.add((d, f, t)));
      final handle = find.byTooltip('Drag to move stop 1').first;
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(moves.length, 1);
      expect(moves.single.$1, 1);
      expect(moves.single.$2, 0);
      expect(moves.single.$3, greaterThan(0));
    });

    testWidgets('No handles or Move to… on demo plans or one-stop days',
        (tester) async {
      await show(tester, plan(provider: 'mock'), onMove: (_, __, ___) {});
      expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
      expect(find.byTooltip('More for stop 1'), findsNothing);
      await show(
          tester,
          ItineraryResponse(
              destination: 'Kyoto',
              providerUsed: 'groq',
              days: [
                ItineraryDay(day: 1, activities: [at('09:00', 'Gion')])
              ]),
          onMove: (_, __, ___) {});
      expect(find.byIcon(Icons.drag_indicator_rounded), findsNothing);
    });
  });

  group('Travel rows after a move', () {
    ItineraryActivity placed(String time, String name, double lat) =>
        ItineraryActivity(
            time: time,
            activity: 'Visit $name',
            location: name,
            placeStatus: 'verified',
            lat: lat,
            lon: 129.0);
    final lunch = ItineraryActivity(time: '13:00', activity: 'Lunch nearby');
    ItineraryResponse busan(List<ItineraryActivity> stops) =>
        ItineraryResponse(
            destination: 'Busan',
            providerUsed: 'groq',
            days: [ItineraryDay(day: 3, activities: stops)]);
    const bridged = DayLegs(legs: [
      TravelLeg(
          fromStop: 1,
          toStop: 3,
          via: [2],
          status: 'ready',
          drive: LegMode(minutes: 14, metres: 6000))
    ]);

    Future<void> view(WidgetTester tester, ItineraryResponse trip,
            Future<DayLegs> Function(ItineraryDay) legsFor) =>
        tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: ItineraryView(
                    itinerary: trip,
                    onOpenLemon: () {},
                    onEdit: (_) {},
                    onMove: (_, __, ___) {},
                    legsFor: legsFor))));

    testWidgets("never shows the old order's legs while the new ones load",
        (tester) async {
      tester.view.physicalSize = const Size(1440, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      final pending = <Completer<DayLegs>>[];
      Future<DayLegs> legsFor(ItineraryDay _) {
        final c = Completer<DayLegs>();
        pending.add(c);
        return c.future;
      }

      final before = [
        placed('10:00', 'Busan Harbor Bridge', 35.1),
        lunch,
        placed('15:30', 'National Maritime Museum', 35.08)
      ];
      await view(tester, busan(before), legsFor);
      pending.last.complete(bridged);
      await tester.pumpAndSettle();
      expect(find.text('From Busan Harbor Bridge'), findsOneWidget);

      // Swap the two places: same slots, reversed order.
      final after = moveWithinDay(
          moveWithinDay(busan(before).days.single, 0, 2), 1, 0);
      expect(after.activities.first.location, 'National Maritime Museum');
      expect(after.activities.last.location, 'Busan Harbor Bridge');
      await view(tester, busan(after.activities), legsFor);
      await tester.pump();
      expect(pending.length, 2, reason: 'the moved day loads again');
      expect(find.textContaining('From '), findsNothing,
          reason: "old legs must not sit on the new order");
      expect(find.text('14 min'), findsNothing);
      expect(find.text('Working out travel times between stops…'),
          findsOneWidget);

      pending.last.complete(bridged);
      await tester.pumpAndSettle();
      expect(find.text('From National Maritime Museum'), findsOneWidget);
    });
  });
}

