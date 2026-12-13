// The hotel at the start and end of every day (DECISIONS 078): Lemon's
// suggestion, Change hotel, the chat's set_hotel, Undo, and the travel rows.
// Fake services only; never a live backend.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/chat/lemon_chat_controller.dart';
import 'package:travel_planner_frontend/models/chat_models.dart';
import 'package:travel_planner_frontend/models/itinerary_models.dart';
import 'package:travel_planner_frontend/screens/views/itinerary_view.dart';

import 'lemon_free_mode_test.dart' show QueueLemonApi, free, noSpots, said, startIso, endIso;

const near = TripHotel(
    name: 'Harbour Stay', address: '12 Pier Road, Busan', lat: 35.10, lon: 129.03);
const far = TripHotel(name: 'Hilltop Inn', lat: 35.12, lon: 129.05);
const mine = TripHotel(
    name: 'Lotte Hotel Busan', lat: 35.157, lon: 129.056, source: 'user');

ItineraryActivity placed(String time, String name, double lat) =>
    ItineraryActivity(
        time: time,
        activity: 'Visit $name',
        location: name,
        placeStatus: 'verified',
        lat: lat,
        lon: 129.0);

ItineraryDay busanDay(int n, {TripHotel? hotel = near}) => ItineraryDay(
        day: n,
        date: '2026-12-1$n',
        hotel: hotel,
        activities: [
          ItineraryActivity(time: '08:00', activity: 'Breakfast nearby'),
          placed('10:00', 'Busan Harbor Bridge', 35.1),
          placed('15:30', 'National Maritime Museum', 35.08),
        ]);

ItineraryResponse busan({String provider = 'groq', bool hotels = true}) =>
    ItineraryResponse(
        destination: 'Busan, South Korea',
        providerUsed: provider,
        hotelOptions: hotels ? const [near, far] : const [],
        days: [
          for (var n = 1; n <= 3; n++) busanDay(n, hotel: hotels ? near : null)
        ]);

class HotelApi extends QueueLemonApi {
  String? destinationSent;

  @override
  Future<LemonChatResult> sendChatTurn(
      {required List<ChatTurn> messages,
      required String provider,
      String? planSummary,
      int? planDays,
      String? planDestination}) {
    if (planSummary != null) destinationSent = planDestination;
    return super.sendChatTurn(
        messages: messages,
        provider: provider,
        planSummary: planSummary,
        planDays: planDays,
        planDestination: planDestination);
  }

  @override
  Future<ItineraryResponse> planTrip(TripRequest value) async {
    planned = value;
    return busan();
  }
}

Future<LemonChatController> withPlan(HotelApi api) async {
  api.replies.add(LemonChatResult(
      reply: 'Busan, lovely!',
      destination: 'Busan',
      startDate: startIso,
      endDate: endIso,
      hotelChoice: 'lemon',
      destinationStatus: 'verified',
      nextField: 'confirm'));
  final c = free(api);
  await c.handleUserInput('Busan for 3 days');
  // Lemon asks about places before the brief (DECISIONS 088).
  await noSpots(c);
  await c.confirmTrip();
  return c;
}

void main() {
  group('Hotel data', () {
    test('Reads and writes the hotel; a half hotel is none', () {
      final day = ItineraryDay.fromJson({
        'day': 1,
        'activities': [],
        'hotel': {
          'name': 'Harbour Stay',
          'address': '12 Pier Road',
          'lat': 35.1,
          'lon': 129.03,
          'place_id': 'h1',
          'source': 'user'
        }
      });
      expect(day.hotel!.isUsers, isTrue);
      expect(day.toJson()['hotel']['place_id'], 'h1');
      expect(TripHotel.fromJson({'name': 'No place'}), isNull);
      expect(ItineraryDay(day: 1, activities: []).toJson().containsKey('hotel'),
          isFalse);
      final plan = ItineraryResponse.fromJson({
        'destination': 'Busan',
        'days': [],
        'hotel_options': [
          {'name': 'A', 'lat': 1, 'lon': 2},
          {'name': ''},
        ]
      });
      expect(plan.hotelOptions.map((h) => h.name), ['A']);
      expect(plan.hotelOptions.single.source, 'suggested');
    });

    test('Moves and edits keep the day\'s hotel', () {
      final day = busanDay(1, hotel: mine);
      expect(moveWithinDay(day, 0, 2).hotel, same(mine));
      final (left, added, _) = moveAcrossDays(day, 1, busanDay(2));
      expect(left.hotel, same(mine));
      expect(added.hotel, same(near));
      final plan = busan().withHotel(mine, onDays: [2]);
      expect(plan.days.map((d) => d.hotel!.name),
          ['Harbour Stay', 'Lotte Hotel Busan', 'Harbour Stay']);
      expect(plan.withDay(busanDay(1)).hotelOptions.length, 2);
    });

    test('Reads a chat set_hotel only with a hotel the server found', () {
      final edit = PlanEdit.fromJson({
        'action': 'set_hotel',
        'days': [3, 4],
        'hotel': {'name': 'Lotte', 'lat': 35.1, 'lon': 129.0, 'source': 'user'}
      })!;
      expect((edit.action, edit.day), ('set_hotel', 0));
      expect(edit.days, [3, 4]);
      expect(PlanEdit.fromJson({'action': 'set_hotel', 'hotel_name': 'Lotte'}),
          isNull);
    });

    test('Reads the trips out and back', () {
      final legs = DayLegs.fromJson({
        'legs': [],
        'from_hotel': {'from_stop': 0, 'to_stop': 2, 'via': [1], 'status': 'ready'},
        'to_hotel': {'from_stop': 3, 'to_stop': 0, 'status': 'ready'},
      });
      expect(legs.fromHotel!.toStop, 2);
      expect(legs.fromHotel!.via, [1]);
      expect(legs.toHotel!.fromStop, 3);
    });

    test('Says the days', () {
      expect(LemonChatController.daysText([]), 'the whole trip');
      expect(LemonChatController.daysText([3]), 'day 3');
      expect(LemonChatController.daysText([4, 3]), 'days 3 and 4');
      expect(LemonChatController.daysText([2, 3, 4]), 'days 2 to 4');
      expect(LemonChatController.daysText([1, 3, 5]), 'days 1, 3 and 5');
    });
  });

  group('The controller', () {
    test('Lemon reads the hotel; Change hotel updates every day, with Undo',
        () async {
      final c = await withPlan(HotelApi());
      addTearDown(c.dispose);
      final before = c.latestItinerary!;
      expect(LemonChatController.planSummary(before),
          contains('Hotel (start and end): Harbour Stay (suggested by Lemon)'));
      expect(c.setHotel(far), isNull);
      expect(c.latestItinerary!.days.every((d) => d.hotel!.name == 'Hilltop Inn'),
          isTrue);
      expect(c.moveNotifier.value!.text,
          'Now staying at Hilltop Inn for the whole trip');
      expect(c.undoMove(), isTrue);
      expect(identical(c.latestItinerary, before), isTrue);
    });

    test('Lemon sets a hotel for some days from the chat', () async {
      final api = HotelApi();
      final c = await withPlan(api);
      addTearDown(c.dispose);
      api.replies.add(LemonChatResult(
          reply: 'On it! 🏨 Setting Lotte Hotel Busan as your hotel for days 2 and 3.',
          intent: 'edit_plan',
          edit: const PlanEdit(
              action: 'set_hotel', day: 0, days: [2, 3], hotel: mine)));
      await c.handleUserInput("we're staying at Lotte Hotel Busan on days 2 and 3");
      expect(api.destinationSent, 'Busan, South Korea');
      expect(c.latestItinerary!.days.map((d) => d.hotel!.name),
          ['Harbour Stay', 'Lotte Hotel Busan', 'Lotte Hotel Busan']);
      expect(said(c, 'Done! 🏨 Lotte Hotel Busan is now your hotel for days 2 and 3.'),
          isTrue);
      expect(said(c, 'On it!'), isFalse);
      expect(api.edits, isEmpty); // no AI call for a hotel
      expect(LemonChatController.planSummary(c.latestItinerary!),
          contains("Lotte Hotel Busan (the traveller's own)"));
    });

    test('Days the plan doesn\'t have are asked about', () async {
      final api = HotelApi();
      final c = await withPlan(api);
      addTearDown(c.dispose);
      api.replies.add(LemonChatResult(
          reply: 'On it!',
          intent: 'edit_plan',
          edit: const PlanEdit(action: 'set_hotel', day: 0, days: [7], hotel: mine)));
      await c.handleUserInput("we're at Lotte Hotel on day 7");
      expect(said(c, 'Your plan has 3 days.'), isTrue);
      expect(c.latestItinerary!.days.every((d) => d.hotel!.name == 'Harbour Stay'),
          isTrue);
    });

    test('An accepted day keeps the hotel it has now', () async {
      final api = HotelApi()
        ..editResult = PlanEditResult(
            day: busanDay(2), // the server copied the hotel it was sent
            providerUsed: 'groq');
      final c = await withPlan(api);
      addTearDown(c.dispose);
      await c.requestEdit(const PlanEdit(action: 'regenerate_day', day: 2),
          fromButton: true);
      // A hotel change sets aside a waiting preview of that day.
      c.setHotel(mine);
      expect(c.pendingPreview, isNull);
      await c.requestEdit(const PlanEdit(action: 'regenerate_day', day: 2),
          fromButton: true);
      c.acceptEdit();
      expect(c.latestItinerary!.days[1].hotel!.name, 'Lotte Hotel Busan');
    });

    test('Demo plans keep no hotel changes', () async {
      final c = LemonChatController(api: QueueLemonApi());
      addTearDown(c.dispose);
      expect(c.setHotel(near), isNotNull);
    });
  });

  group('On the itinerary', () {
    Future<void> show(WidgetTester tester, ItineraryResponse trip,
        {double width = 1440,
        ValueChanged<TripHotel>? onHotel,
        Future<DayLegs> Function(ItineraryDay)? legsFor,
        VoidCallback? onOpenLemon}) async {
      tester.view.physicalSize = Size(width, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ItineraryView(
                  itinerary: trip,
                  onOpenLemon: onOpenLemon ?? () {},
                  onEdit: (_) {},
                  onMove: (_, __, ___) {},
                  onHotel: onHotel,
                  legsFor: legsFor))));
      await tester.pumpAndSettle();
    }

    for (final width in [360.0, 800.0, 1440.0]) {
      testWidgets('Each day starts and ends at the hotel at $width px',
          (tester) async {
        final picked = <TripHotel>[];
        await show(tester, busan(), width: width, onHotel: picked.add);
        expect(find.text('START OF THE DAY'), findsNWidgets(3));
        expect(find.text('Back to Harbour Stay'), findsNWidgets(3));
        expect(find.text('Suggested by Lemon'), findsNWidgets(3));
        expect(
            find.text('Close to your stops. Check prices and reviews before booking.'),
            findsNWidgets(3));
        expect(find.text('12 Pier Road, Busan'), findsNWidgets(3));

        final change = find.byTooltip('Change hotel').first;
        await tester.ensureVisible(change);
        await tester.tap(change);
        await tester.pumpAndSettle();
        final use = find.widgetWithText(ElevatedButton, 'Use this hotel');
        expect(tester.widget<ElevatedButton>(use).onPressed, isNull);
        expect(find.text('Harbour Stay'), findsWidgets); // "Now: …" and the days
        await tester.tap(find.text('Hilltop Inn'));
        await tester.pumpAndSettle();
        await tester.tap(use);
        await tester.pumpAndSettle();
        expect(picked.single.name, 'Hilltop Inn');
      });
    }

    testWidgets('A traveller\'s own hotel is tagged and has no booking note',
        (tester) async {
      final trip = busan().withHotel(mine);
      await show(tester, trip, onHotel: (_) {});
      expect(find.text('Your hotel'), findsNWidgets(3));
      expect(find.textContaining('Check prices and reviews'), findsNothing);
    });

    testWidgets('Travel rows run out from the hotel and back to it',
        (tester) async {
      const drive = LegMode(minutes: 9, metres: 3000);
      Future<DayLegs> legsFor(ItineraryDay day) async => const DayLegs(
          legs: [
            TravelLeg(fromStop: 2, toStop: 3, status: 'ready', drive: drive)
          ],
          fromHotel: TravelLeg(
              fromStop: 0, toStop: 2, via: [1], status: 'ready', drive: drive),
          toHotel: TravelLeg(fromStop: 3, toStop: 0, status: 'ready', drive: drive));
      final trip = ItineraryResponse(
          destination: 'Busan',
          providerUsed: 'groq',
          hotelOptions: const [near],
          days: [busanDay(1)]);
      await show(tester, trip, legsFor: legsFor);
      // Breakfast has no place, so the trip out names where it starts.
      expect(find.text('From Harbour Stay'), findsOneWidget);
      expect(find.text('9 min'), findsNWidgets(3));
      expect(find.bySemanticsLabel(RegExp('^Travel to Harbour Stay')),
          findsOneWidget);
      // Only one hotel in the list: nothing to change to.
      expect(find.byTooltip('Change hotel'), findsNothing);
    });

    testWidgets('A day with no hotel says to tell Lemon', (tester) async {
      Future<DayLegs> legsFor(ItineraryDay day) async => const DayLegs();
      await show(tester, busan(hotels: false), legsFor: legsFor);
      expect(find.textContaining("Lemon couldn't find a hotel near your stops"),
          findsNWidgets(3));
      expect(find.text('START OF THE DAY'), findsNothing);
    });

    testWidgets('Demo plans show no hotel changes', (tester) async {
      await show(tester, busan(provider: 'mock'), onHotel: (_) {});
      expect(find.byTooltip('Change hotel'), findsNothing);
    });

    testWidgets('Tell Lemon in the chat opens the chat', (tester) async {
      var opened = 0;
      await show(tester, busan(), onHotel: (_) {}, onOpenLemon: () => opened++);
      await tester.tap(find.byTooltip('Change hotel').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tell Lemon in the chat'));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(find.text('Use this hotel'), findsNothing);
    });
  });
}
