// Travel between stops on the itinerary (DECISIONS 074 part A, 075).
// Fake legs only; never a live backend.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/models/itinerary_models.dart';
import 'package:travel_planner_frontend/screens/views/itinerary_view.dart';

ItineraryActivity placed(String name, {String time = '09:00'}) =>
    ItineraryActivity(
        time: time,
        activity: 'Visit $name',
        location: name,
        placeStatus: 'verified',
        placeId: name,
        lat: 35.0,
        lon: 135.7);

ItineraryActivity unconfirmed(String name) => ItineraryActivity(
    time: '11:00',
    activity: 'Coffee at $name',
    location: name,
    placeStatus: 'unverified');

ItineraryActivity free(String activity) =>
    ItineraryActivity(time: '13:00', activity: activity);

ItineraryResponse plan(List<ItineraryActivity> stops,
        {String provider = 'groq', int days = 1}) =>
    ItineraryResponse(destination: 'Kyoto, Japan', providerUsed: provider, days: [
      for (var d = 1; d <= days; d++)
        ItineraryDay(day: d, date: '2026-12-1$d', activities: stops),
    ]);

const ready = TravelLeg(
    fromStop: 1,
    toStop: 2,
    status: 'ready',
    walk: LegMode(minutes: 12, metres: 900),
    drive: LegMode(minutes: 5, metres: 1100),
    transit: LegMode(minutes: 75, metres: 14200));

Future<void> show(WidgetTester tester, ItineraryResponse trip,
    Future<DayLegs> Function(ItineraryDay)? legsFor,
    {double width = 1440}) async {
  tester.view.physicalSize = Size(width, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: ItineraryView(
              itinerary: trip, onOpenLemon: () {}, legsFor: legsFor))));
  await tester.pumpAndSettle();
}

void main() {
  test('Reads legs from JSON and drops broken ones', () {
    final legs = DayLegs.fromJson({
      'legs': [
        {
          'from_stop': 1,
          'to_stop': 3,
          'via': [2],
          'status': 'ready',
          'walk': {'minutes': 12, 'metres': 900},
          'drive': null,
          'transit': {'minutes': 9},
        },
        {'from_stop': 3, 'to_stop': 2, 'status': 'ready'},
        {'from_stop': 3, 'to_stop': 4, 'status': 'weird'},
      ]
    });
    expect(legs.legs.length, 2);
    final first = legs.into(3)!;
    expect((first.fromStop, first.walk!.minutes), (1, 12));
    expect(first.via, [2]);
    expect(first.drive, isNull);
    expect(first.transit, isNull); // no metres: not a usable mode
    expect(legs.into(4)!.status, 'unavailable');
    expect(legs.failed, isFalse);
  });

  test('Formats times and distances', () {
    expect(travelMinutes(12), '12 min');
    expect(travelMinutes(60), '1 h');
    expect(travelMinutes(80), '1 h 20 min');
    expect(travelDistance(900), '900 m');
    expect(travelDistance(1430), '1.4 km');
    expect(travelDistance(23400), '23 km');
  });

  test('Meals and free time get the right note', () {
    expect(noPlaceNote(free('Lunch nearby')),
        'No set place — walk around the area to find somewhere to eat');
    expect(noPlaceNote(free('Free time to wander')),
        'No set place — explore the area at your own pace');
    expect(hasSetPlace(free('Lunch')), isFalse);
    expect(hasSetPlace(unconfirmed('Hanamiya')), isTrue);
    expect(hasSetPlace(placed('Gion')), isTrue);
  });

  for (final width in [360.0, 800.0, 1440.0]) {
    testWidgets('Shows walk, taxi and bus/subway between stops at $width px',
        (tester) async {
      await show(tester, plan([placed('Gion'), placed('Kiyomizu-dera')]),
          (_) async => const DayLegs(legs: [ready]),
          width: width);
      // Under 2 km: walking first, the rest behind "Other ways" (074 B).
      expect(find.text('12 min · 900 m'), findsOneWidget);
      expect(find.text('🍋 Lemon recommends walking'), findsOneWidget);
      expect(find.text('5 min'), findsNothing);
      await tester.ensureVisible(find.text('Other ways'));
      await tester.tap(find.text('Other ways'));
      await tester.pumpAndSettle();
      expect(find.text('5 min'), findsOneWidget);
      expect(find.text('1 h 15 min (est.)'), findsOneWidget);
      expect(find.byTooltip('Bus/subway (estimate: no timetables or lines)'),
          findsOneWidget);
      expect(find.text('Fewer ways'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('A meal between places is bridged and gets a note',
      (tester) async {
    await show(
        tester,
        plan([placed('Gion'), free('Lunch nearby'), placed('Kiyomizu-dera')]),
        (_) async => const DayLegs(legs: [
              TravelLeg(
                  fromStop: 1,
                  toStop: 3,
                  via: [2],
                  status: 'ready',
                  walk: LegMode(minutes: 12, metres: 900))
            ]));
    expect(find.text('From Gion'), findsOneWidget);
    expect(
        find.text(
            'No set place — walk around the area to find somewhere to eat'),
        findsOneWidget);
    expect(find.text('12 min · 900 m'), findsOneWidget);
    // Only the walk came back: no taxi or transit shown.
    expect(find.byIcon(Icons.local_taxi_rounded), findsNothing);
  });

  testWidgets('Unconfirmed, same-spot and unavailable legs say so',
      (tester) async {
    var calls = 0;
    await show(
        tester,
        plan([
          placed('Gion'),
          unconfirmed('Hanamiya Kissa'),
          placed('Kiyomizu-dera'),
          placed('Kiyomizu gate'),
          placed('Yasaka'),
        ]), (_) async {
      calls++;
      return const DayLegs(legs: [
        TravelLeg(fromStop: 1, toStop: 2, status: 'unconfirmed'),
        TravelLeg(fromStop: 2, toStop: 3, status: 'unconfirmed'),
        TravelLeg(fromStop: 3, toStop: 4, status: 'same_place'),
        TravelLeg(fromStop: 4, toStop: 5, status: 'unavailable'),
      ]);
    });
    expect(find.text('Route unavailable — place not confirmed'),
        findsNWidgets(2));
    expect(find.text('Same spot — no travel needed'), findsOneWidget);
    expect(find.text('Travel time unavailable'), findsOneWidget);
    expect(calls, 1);
    await tester.ensureVisible(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('Shows loading, then offers a retry when the request fails',
      (tester) async {
    final answer = Completer<DayLegs>();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ItineraryView(
                itinerary: plan([placed('Gion'), placed('Kiyomizu-dera')]),
                onOpenLemon: () {},
                legsFor: (_) {
                  calls++;
                  return calls == 1
                      ? answer.future
                      : Future.value(const DayLegs(legs: [ready]));
                }))));
    await tester.pump();
    expect(find.text('Working out travel times between stops…'),
        findsOneWidget);
    answer.complete(const DayLegs(failed: true));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't load travel times."), findsOneWidget);
    await tester.ensureVisible(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('12 min · 900 m'), findsOneWidget);
    expect(calls, 2);
  });

  testWidgets('Demo plans and ungrounded days never ask for legs',
      (tester) async {
    var calls = 0;
    Future<DayLegs> count(ItineraryDay _) async {
      calls++;
      return const DayLegs();
    }

    await show(tester, plan([placed('Gion'), placed('Kiyomizu')], provider: 'mock'),
        count);
    await show(
        tester,
        plan([free('Morning walk'), free('Lunch')]), // nothing grounded
        count);
    await show(tester, plan([placed('Gion'), free('Lunch')]), count); // one place
    expect(calls, 0);
    // An ungrounded day shows no "No set place" note either.
    expect(find.textContaining('No set place'), findsOneWidget); // the grounded day only
  });

  testWidgets('Loads at most two days at a time', (tester) async {
    final waiting = <Completer<DayLegs>>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ItineraryView(
                itinerary: plan([placed('Gion'), placed('Kiyomizu')], days: 4),
                onOpenLemon: () {},
                legsFor: (_) {
                  final c = Completer<DayLegs>();
                  waiting.add(c);
                  return c.future;
                }))));
    await tester.pump();
    expect(waiting.length, 2);
    waiting[0].complete(const DayLegs(legs: [ready]));
    await tester.pump();
    await tester.pump();
    expect(waiting.length, 3);
    for (final c in waiting.skip(1)) {
      c.complete(const DayLegs(legs: [ready]));
    }
    await tester.pump();
    await tester.pump();
    expect(waiting.length, 4);
    waiting[3].complete(const DayLegs(legs: [ready]));
    await tester.pumpAndSettle();
    expect(find.text('12 min · 900 m'), findsNWidgets(4));
  });

  testWidgets('An edited day loads its legs again', (tester) async {
    var calls = 0;
    Future<DayLegs> count(ItineraryDay _) async {
      calls++;
      return const DayLegs(legs: [ready]);
    }

    final first = plan([placed('Gion'), placed('Kiyomizu')]);
    await show(tester, first, count);
    await show(tester, first, count); // same plan: cached
    expect(calls, 1);
    await show(tester, first.withDay(ItineraryDay(
        day: 1, date: '2026-12-11', activities: [placed('Gion'), placed('Yasaka')])),
        count);
    expect(calls, 2);
  });
}
