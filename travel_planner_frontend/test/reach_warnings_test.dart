// Reachability and time-clash warnings, walking first (DECISIONS 074 B).
// Fake services only; never a live backend.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/models/chat_models.dart';
import 'package:travel_planner_frontend/models/itinerary_models.dart';
import 'package:travel_planner_frontend/screens/views/itinerary_view.dart';

import 'lemon_free_mode_test.dart' show QueueLemonApi, free, noSpots, said, startIso, endIso;
import 'travel_legs_test.dart' show placed, plan;

const tooFar = ReachWarning(
    kind: 'too_far',
    fromStop: 1,
    toStop: 2,
    fromName: 'Gion',
    toName: 'Arashiyama',
    fromTime: '11:00',
    toTime: '11:30',
    neededMinutes: 50,
    mode: 'drive',
    estimate: true);

const clash = ReachWarning(
    kind: 'time_clash',
    fromStop: 1,
    toStop: 2,
    fromName: 'Gion',
    toName: 'Arashiyama',
    fromTime: '11:00',
    toTime: '11:00',
    clash: 'same');

ItineraryResponse warnedPlan(List<ReachWarning> warnings,
        {String provider = 'groq'}) =>
    ItineraryResponse(destination: 'Kyoto, Japan', providerUsed: provider, days: [
      ItineraryDay(
          day: 1,
          date: '2026-12-11',
          activities: [placed('Gion', time: '11:00'), placed('Arashiyama', time: '11:30')],
          warnings: warnings),
    ]);

Future<void> show(WidgetTester tester, ItineraryResponse trip,
    {Future<DayLegs> Function(ItineraryDay)? legsFor,
    ValueChanged<PlanEdit>? onEdit,
    double width = 1440}) async {
  tester.view.physicalSize = Size(width, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: ItineraryView(
              itinerary: trip,
              onOpenLemon: () {},
              onEdit: onEdit,
              legsFor: legsFor))));
  await tester.pumpAndSettle();
}

void main() {
  test('Reads warnings from JSON and drops broken ones', () {
    final day = ItineraryDay.fromJson({
      'day': 1,
      'activities': [],
      'warnings': [
        {
          'kind': 'too_far',
          'from_stop': 1,
          'to_stop': 2,
          'from_name': 'Gion',
          'needed_minutes': 50,
          'mode': 'transit',
          'estimate': true
        },
        {'kind': 'weird', 'from_stop': 1, 'to_stop': 2},
        {'kind': 'no_route'},
        'nonsense',
      ]
    });
    expect(day.warnings.length, 1);
    final w = day.warnings.single;
    expect((w.fromName, w.neededMinutes, w.mode, w.estimate, w.isTravel),
        ('Gion', 50, 'transit', true, true));
    // The server always works them out again: never sent back.
    expect(day.toJson().containsKey('warnings'), isFalse);
    expect(
        DayLegs.fromJson({
          'legs': [],
          'warnings': [
            {'kind': 'no_route', 'from_stop': 1, 'to_stop': 2}
          ]
        }).warnings.single.kind,
        'no_route');
    expect(
        TravelLeg.fromJson({'from_stop': 1, 'to_stop': 2, 'status': 'no_route'})
            .status,
        'no_route');
  });

  test('Says what each warning means', () {
    expect(reachMessage(tooFar),
        'You may not make it from Gion to Arashiyama by 11:30 (about 50 min by taxi).');
    expect(
        reachMessage(const ReachWarning(
            kind: 'too_far',
            fromStop: 1,
            toStop: 2,
            fromName: 'A',
            toName: 'B',
            toTime: '10:00',
            neededMinutes: 75,
            mode: 'transit')),
        'You may not make it from A to B by 10:00 (about 1 h 15 min by bus/subway).');
    expect(
        reachMessage(const ReachWarning(
            kind: 'no_route', fromStop: 1, toStop: 2, fromName: 'A', toName: 'B')),
        "There's no route from A to B.");
    expect(reachMessage(clash), 'Stops 1 and 2 are both at 11:00.');
    expect(
        reachMessage(const ReachWarning(
            kind: 'time_clash',
            fromStop: 2,
            toStop: 3,
            fromTime: '14:00',
            toTime: '11:00',
            clash: 'order')),
        'Stop 3 (11:00) is earlier than stop 2 (14:00).');
    expect(
        reachMessage(const ReachWarning(
            kind: 'time_clash',
            fromStop: 2,
            toStop: 2,
            fromTime: 'Morning',
            clash: 'unreadable')),
        'Stop 2’s time (“Morning”) isn’t a clock time.');
  });

  for (final width in [360.0, 800.0, 1440.0]) {
    testWidgets('Travel warning with Fix this day at $width px', (tester) async {
      final edits = <PlanEdit>[];
      await show(tester, warnedPlan([tooFar]), onEdit: edits.add, width: width);
      expect(find.text('Travel may not fit'), findsOneWidget);
      expect(find.text(reachMessage(tooFar)), findsOneWidget);
      await tester.ensureVisible(find.text('Fix this day'));
      await tester.tap(find.text('Fix this day'));
      expect((edits.single.action, edits.single.day), ('fix_day', 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Time clash says go ahead or regenerate later at $width px',
        (tester) async {
      await show(tester, warnedPlan([clash]), onEdit: (_) {}, width: width);
      expect(find.text('Times clash on this day'), findsOneWidget);
      expect(
          find.text(
              'You can go ahead with this plan as it is, or regenerate this day later.'),
          findsOneWidget);
      expect(find.text('Fix this day'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('No Fix button without editing (demo plans)', (tester) async {
    await show(tester, warnedPlan([tooFar]));
    expect(find.text('Travel may not fit'), findsOneWidget);
    expect(find.text('Fix this day'), findsNothing);
  });

  testWidgets('Real route times replace the plan estimates', (tester) async {
    const real = ReachWarning(
        kind: 'too_far',
        fromStop: 1,
        toStop: 2,
        fromName: 'Gion',
        toName: 'Arashiyama',
        toTime: '11:30',
        neededMinutes: 41,
        mode: 'transit');
    await show(tester, warnedPlan([tooFar]),
        legsFor: (_) async => const DayLegs(legs: [
              TravelLeg(
                  fromStop: 1,
                  toStop: 2,
                  status: 'ready',
                  drive: LegMode(minutes: 45, metres: 11000),
                  transit: LegMode(minutes: 41, metres: 10000))
            ], warnings: [real]));
    expect(find.text(reachMessage(real)), findsOneWidget);
    expect(find.text(reachMessage(tooFar)), findsNothing);
    // The hop itself is marked.
    expect(find.byTooltip('This hop may not fit. See the note on this day.'),
        findsOneWidget);
    // Real times say it fits: the warning goes.
    await show(tester, plan([placed('Gion'), placed('Kiyomizu')]),
        legsFor: (_) async => const DayLegs(legs: [
              TravelLeg(
                  fromStop: 1,
                  toStop: 2,
                  status: 'ready',
                  walk: LegMode(minutes: 12, metres: 900))
            ]));
    expect(find.text('Travel may not fit'), findsNothing);
  });

  testWidgets('Over 2 km: taxi and bus/subway first, walking under Other ways',
      (tester) async {
    await show(tester, plan([placed('Gion'), placed('Arashiyama')]),
        legsFor: (_) async => const DayLegs(legs: [
              TravelLeg(
                  fromStop: 1,
                  toStop: 2,
                  status: 'ready',
                  walk: LegMode(minutes: 130, metres: 9800),
                  drive: LegMode(minutes: 25, metres: 11000),
                  transit: LegMode(minutes: 35, metres: 10500))
            ]));
    expect(find.text('25 min'), findsOneWidget);
    expect(find.text('35 min (est.)'), findsOneWidget);
    expect(find.text('2 h 10 min · 9.8 km'), findsNothing);
    expect(find.text('🍋 Lemon recommends walking'), findsNothing);
    await tester.tap(find.text('Other ways'));
    await tester.pumpAndSettle();
    expect(find.text('2 h 10 min · 9.8 km'), findsOneWidget);
  });

  testWidgets('No route says so', (tester) async {
    await show(tester, plan([placed('Gion'), placed('Naoshima')]),
        legsFor: (_) async => const DayLegs(legs: [
              TravelLeg(fromStop: 1, toStop: 2, status: 'no_route')
            ]));
    expect(find.text('No route found between these stops'), findsOneWidget);
  });

  testWidgets('The estimates note shows for real plans with travel times',
      (tester) async {
    const note =
        'All travel times are estimates from map data and may differ on the day.';
    await show(tester, plan([placed('Gion'), placed('Kiyomizu')]),
        legsFor: (_) async => const DayLegs());
    expect(find.text(note), findsOneWidget);
    await show(tester, plan([placed('Gion'), placed('Kiyomizu')], provider: 'mock'),
        legsFor: (_) async => const DayLegs());
    expect(find.text(note), findsNothing);
  });

  test('Lemon mentions time clashes when the plan is ready', () async {
    final api = ClashApi()
      ..replies.add(LemonChatResult(
          reply: 'Kyoto, lovely!',
          destination: 'Kyoto',
          startDate: startIso,
          endDate: endIso,
          hotelChoice: 'lemon',
          destinationStatus: 'verified',
          nextField: 'confirm'));
    final c = free(api);
    addTearDown(c.dispose);
    await c.handleUserInput('Kyoto for 4 days');
    await noSpots(c);
    await c.confirmTrip();
    expect(
        said(c,
            'Heads up: some times clash on Day 1. You can go ahead with the plan as it is, or regenerate that day later.'),
        isTrue);
  });
}

class ClashApi extends QueueLemonApi {
  @override
  Future<ItineraryResponse> planTrip(TripRequest value) async {
    planned = value;
    return ItineraryResponse(
        destination: value.destination,
        providerUsed: 'groq',
        days: [
          ItineraryDay(day: 1, date: value.startDate, activities: [
            ItineraryActivity(time: '11:00', activity: 'Walk'),
            ItineraryActivity(time: '11:00', activity: 'Tea'),
          ], warnings: const [clash])
        ]);
  }
}
