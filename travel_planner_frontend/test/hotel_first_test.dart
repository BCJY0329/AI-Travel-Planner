// Lemon asks about the hotel before planning, fact-checks a named hotel, and
// shows the trip's hotel in the Hotels tab (DECISIONS 079).
// Fake services only; never a live backend.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/chat/lemon_chat_controller.dart';
import 'package:travel_planner_frontend/models/chat_models.dart';
import 'package:travel_planner_frontend/models/itinerary_models.dart';
import 'package:travel_planner_frontend/screens/views/hotels_view.dart';
import 'package:travel_planner_frontend/screens/views/itinerary_view.dart';
import 'package:travel_planner_frontend/services/chat_settings.dart';
import 'package:travel_planner_frontend/services/travel_api_service.dart';
import 'package:travel_planner_frontend/models/travel_models.dart';
import 'package:travel_planner_frontend/widgets/chat_parts.dart';
import 'package:travel_planner_frontend/widgets/lemon_chat_panel.dart';

import 'lemon_free_mode_test.dart'
    show QueueLemonApi, free, said, startIso, endIso, noSpots;

const lotte = TripHotel(
    name: 'Lotte Hotel Seoul',
    address: '30 Eulji-ro, Jung-gu, Seoul',
    lat: 37.5651,
    lon: 126.9810,
    placeId: 'lotte',
    source: 'user');

HotelCheck verified(String name) => const HotelCheck(
    status: 'verified',
    hotel: lotte,
    reply: 'Found it! 🏨 Lotte Hotel Seoul (30 Eulji-ro, Jung-gu, Seoul) is a '
        "real place to stay in Seoul, so I've added it to your trip.");

HotelCheck notFound(String name) => HotelCheck(
    status: 'not_found',
    reply: 'I couldn\'t find a hotel called "$name" in Seoul. 🏨 It may not '
        'exist, or it may be listed under another name. Would you like to '
        'choose another hotel, or shall I pick one for you?');

HotelCheck notAHotel(String name) => const HotelCheck(
    status: 'not_a_hotel',
    foundName: 'Lotte World',
    reply: 'I found Lotte World in Seoul, but it is an attraction, not a '
        'place to stay. 🏨 Would you like to choose another hotel, or shall I '
        'pick one for you?');

/// Seoul with dates; [hotel] and [choice] as the model read them.
LemonChatResult seoul(
        {String? hotel, String? choice, String reply = 'Seoul, lovely!'}) =>
    LemonChatResult(
        reply: reply,
        destination: 'Seoul',
        destinationLabel: 'Seoul, South Korea',
        destinationStatus: 'verified',
        startDate: startIso,
        endDate: endIso,
        nextField: hotel == null && choice == null ? 'hotel' : 'confirm',
        hotelName: hotel,
        hotelChoice: hotel != null ? 'own' : choice);

class HotelFirstApi extends QueueLemonApi {
  ItineraryResponse? plan;

  @override
  Future<ItineraryResponse> planTrip(TripRequest value) async {
    planned = value;
    return plan ?? await super.planTrip(value);
  }
}

LemonChatController guided(HotelFirstApi api) => LemonChatController(
    api: api, mode: ChatMode.guided, settings: MemoryChatSettingsStore());

Future<void> toHotelStep(LemonChatController c) async {
  c.startIfNeeded();
  await c.handleUserInput('Seoul');
  final day = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 20));
  c.setDates(day, day.add(const Duration(days: 2)));
  c.setTravelers(2);
  c.setBudget('medium');
}

void main() {
  group('Free text', () {
    test(
        'Lemon asks about the hotel after the dates, before spots and the brief',
        () async {
      final api = HotelFirstApi()..replies.add(seoul());
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('Seoul from Dec 3 for 4 days');
      expect(c.nextField, 'hotel');
      expect(c.controlField, 'hotel');
      expect(said(c, 'Have you booked a hotel yet?'), isTrue);
      await c.confirmTrip();
      expect(api.planned, isNull); // no plan before the hotel is answered
      expect(api.hotelChecks, isEmpty);
    });

    test(
        'A named hotel is checked on the map, then the brief shows and the plan uses it',
        () async {
      final api = HotelFirstApi()
        ..hotelAnswer = verified
        ..replies.addAll([seoul(), seoul(hotel: 'Lotte Hotel')]);
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('Seoul from Dec 3 for 4 days');
      await c.handleUserInput('Lotte Hotel');
      expect(api.hotelChecks, [('Lotte Hotel', 'Seoul, South Korea')]);
      expect(said(c, 'Found it! 🏨 Lotte Hotel Seoul'), isTrue);
      // Then Lemon asks about places (DECISIONS 088), then the brief.
      expect((c.hotelChoice, c.tripHotel?.name, c.nextField),
          ('own', 'Lotte Hotel Seoul', 'must_visit'));
      await noSpots(c);
      expect(c.nextField, 'confirm');
      await c.confirmTrip();
      expect(api.planned!.hotel!.name, 'Lotte Hotel Seoul');
      expect(api.planned!.toJson()['hotel']['source'], 'user');
    });

    for (final (label, answer) in [
      ('does not exist', notFound),
      ('is not a place to stay', notAHotel),
    ]) {
      test('A hotel that $label stops Lemon until the traveller chooses again',
          () async {
        final api = HotelFirstApi()
          ..hotelAnswer = answer
          ..replies.addAll([
            seoul(),
            seoul(hotel: 'Lotte World'),
            // The model reads the old name again: it isn't checked twice.
            seoul(hotel: 'Lotte World', reply: 'Lovely, Lotte World it is!'),
            seoul(choice: 'lemon'),
          ]);
        final c = free(api);
        addTearDown(c.dispose);
        await c.handleUserInput('Seoul from Dec 3 for 4 days');
        await c.handleUserInput('Lotte World');
        expect(said(c, 'Would you like to choose another hotel'), isTrue);
        expect(
            (c.hotelChoice, c.tripHotel, c.nextField), (null, null, 'hotel'));
        await c.confirmTrip();
        expect(api.planned, isNull);

        await c.handleUserInput('and we love food');
        expect(api.hotelChecks, hasLength(1));
        expect(c.nextField, 'hotel');
        expect(c.messages.last.text, LemonChatController.hotelQuestion);
        expect(said(c, 'Lotte World it is'), isFalse);

        await c.handleUserInput('you pick');
        expect((c.hotelChoice, c.nextField), ('lemon', 'must_visit'));
        await noSpots(c);
        expect(c.nextField, 'confirm');
        await c.confirmTrip();
        expect(api.planned!.hotel, isNull);
        expect(api.planned!.toJson().containsKey('hotel'), isFalse);
      });
    }

    test('A hotel that could not be checked is never accepted', () async {
      final api = HotelFirstApi()
        ..replies.addAll([seoul(), seoul(hotel: 'Lotte Hotel')]);
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('Seoul from Dec 3 for 4 days');
      await c.handleUserInput('Lotte Hotel');
      expect(said(c, "I can't check hotels on the map right now"), isTrue);
      expect((c.hotelChoice, c.nextField), (null, 'hotel'));
    });

    test('"You pick" (tapped or typed) answers the question, then spots',
        () async {
      for (final tapped in [true, false]) {
        final api = HotelFirstApi()..replies.add(seoul());
        final c = free(api);
        addTearDown(c.dispose);
        await c.handleUserInput('Seoul from Dec 3 for 4 days');
        expect(c.suggestedReplies, ['You pick']);
        if (tapped) {
          c.handleQuickReply('You pick');
        } else {
          await c.handleUserInput('you pick');
        }
        await pumpEventQueue();
        expect(api.chats, 1); // answered on the device
        expect((c.hotelChoice, c.nextField), ('lemon', 'must_visit'));
        expect(said(c, "I'll pick a hotel near the places you want to see"),
            isTrue);
        expect(said(c, LemonChatController.spotsQuestion('Seoul, South Korea')),
            isTrue);
        await noSpots(c);
        expect(c.nextField, 'confirm');
      }
    });

    test('A hotel question passed over gets the default, asked once',
        () async {
      final api = HotelFirstApi()
        ..replies.addAll([
          seoul(),
          LemonChatResult(
              reply: 'Food, lovely!',
              interests: ['Food'],
              destination: 'Seoul',
              destinationLabel: 'Seoul, South Korea',
              destinationStatus: 'verified',
              nextField: 'hotel'),
          LemonChatResult(
              reply: 'Two of you!', travelers: 2, nextField: 'confirm'),
        ]);
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('Seoul from Dec 3 for 4 days');
      expect(c.nextField, 'hotel');
      await c.handleUserInput('we love food');
      expect(c.hotelChoice, 'lemon');
      expect(c.isDefaulted('hotel'), isTrue);
      expect(c.nextField, 'must_visit');
      await noSpots(c);
      expect(c.nextField, 'confirm');
      expect(said(c, "my own pick of hotel"), isTrue);
      await c.handleUserInput('there are 2 of us');
      // The transcript carries the answer, before the latest turn.
      final turns = api.histories.last;
      final at = turns.indexWhere((t) => t.content == 'Hotel: you pick');
      expect(at, isNonNegative);
      expect(turns.last.content, 'there are 2 of us');
      expect(at, lessThan(turns.length - 1));
    });

    test('The brief\'s hotel row checks a typed hotel; a new place clears it',
        () async {
      final api = HotelFirstApi()
        ..hotelAnswer = verified
        ..replies.addAll([
          seoul(choice: 'lemon'),
          LemonChatResult(
              reply: 'Busan instead!',
              destination: 'Busan',
              destinationLabel: 'Busan, South Korea',
              destinationStatus: 'verified',
              nextField: 'confirm'),
        ]);
      final c = free(api);
      addTearDown(c.dispose);
      await c
          .handleUserInput('Seoul from Dec 3 for 4 days, you pick the hotel');
      expect(c.nextField, 'must_visit');
      await noSpots(c);
      expect(c.nextField, 'confirm');
      c.editField('hotel');
      expect(c.controlField, 'hotel');
      await c.handleUserInput('Lotte Hotel Seoul');
      expect(api.chats, 1); // checked directly, not sent to the chat
      expect(api.hotelChecks.single.$1, 'Lotte Hotel Seoul');
      expect((c.hotelChoice, c.editingField, c.nextField),
          ('own', null, 'confirm'));
      expect(c.stays.single.hotel.name, 'Lotte Hotel Seoul');

      await c.handleUserInput('actually make it Busan');
      expect((c.tripHotel, c.hotelChoice, c.nextField), (null, null, 'hotel'));
      expect(c.stays, isEmpty);
    });
  });

  group('Guided', () {
    test('The hotel step comes right after the budget', () async {
      final api = HotelFirstApi()
        ..hotelAnswer = ((name) =>
            name.contains('World') ? notAHotel(name) : verified(name))
        ..replies.add(LemonChatResult(
            reply: 'ok', destination: 'Seoul', destinationStatus: 'verified'));
      final c = guided(api);
      addTearDown(c.dispose);
      await toHotelStep(c);
      expect((c.nextField, c.controlField, c.showsChatBox),
          ('hotel', 'hotel', true));

      await c.handleUserInput('Lotte World');
      expect(said(c, 'not a place to stay'), isTrue);
      expect(c.nextField, 'hotel'); // Lemon stops and asks again

      await c.handleUserInput('Lotte Hotel Seoul');
      expect((c.hotelChoice, c.nextField), ('own', 'interests'));
      c.setInterests(['Food']);
      c.setPace('balanced');
      expect(c.nextField, 'must_visit');
      c.confirmSpots();
      await c.confirmTrip();
      expect(api.planned!.hotel!.placeId, 'lotte');
    });
  });

  group('Where the traveller stays', () {
    ItineraryResponse plan(List<TripHotel?> hotels) => ItineraryResponse(
            destination: 'Seoul, South Korea',
            providerUsed: 'groq',
            hotelOptions: const [],
            days: [
              for (var i = 0; i < hotels.length; i++)
                ItineraryDay(
                    day: i + 1,
                    date: startIso,
                    hotel: hotels[i],
                    activities: [
                      ItineraryActivity(time: '09:00', activity: 'Walk')
                    ])
            ]);

    const pick = TripHotel(
        name: 'Grand Seoul',
        address: '1 Grand Road',
        lat: 37.56,
        lon: 126.98,
        reason: 'A well-known hotel a short walk from your must-visits.');

    test('Lemon\'s pick for the whole trip, then per day after a change',
        () async {
      final api = HotelFirstApi()
        ..replies.add(seoul(choice: 'lemon'))
        ..plan = plan([pick, pick, pick]);
      final c = free(api);
      addTearDown(c.dispose);
      await c.handleUserInput('Seoul from Dec 3, you pick the hotel');
      await noSpots(c);
      await c.confirmTrip();
      expect(c.stayNotifier.value.single.hotel.reason, pick.reason);
      expect(c.stayNotifier.value.single.days, isEmpty);
      expect(c.setHotel(lotte, days: const [3]), isNull);
      expect(
          [for (final s in c.stayNotifier.value) '${s.hotel.name} ${s.days}'],
          ['Grand Seoul [1, 2]', 'Lotte Hotel Seoul [3]']);
      expect(c.undoMove(), isTrue);
      expect(c.stayNotifier.value.single.days, isEmpty);
    });

    for (final width in [360.0, 800.0, 1440.0]) {
      testWidgets('The Hotels tab shows the trip\'s hotels at $width px',
          (tester) async {
        tester.view.physicalSize = Size(width, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: HotelsView(apiService: _NoHotels(), stays: const [
          HotelStay(pick, [1, 2]),
          HotelStay(lotte, [3]),
        ]))));
        await tester.pumpAndSettle();
        expect(find.text("YOUR TRIP'S HOTEL"), findsOneWidget);
        expect(find.text('Days 1–2'), findsOneWidget);
        expect(find.text('Day 3'), findsOneWidget);
        expect(find.text("Lemon's pick"), findsOneWidget);
        expect(find.text('Your hotel'), findsOneWidget);
        expect(
            find.text('A well-known hotel a short walk from your must-visits. '
                'Check prices and reviews before booking.'),
            findsOneWidget);
        expect(find.text('Lemon checked it on the map.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('The hotel step in the chat fits at $width px',
          (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        final api = HotelFirstApi()..replies.add(seoul());
        final c = free(api);
        addTearDown(c.dispose);
        await tester.pumpWidget(MaterialApp(
            home: Scaffold(
                body: Align(
                    alignment: Alignment.bottomRight,
                    child: SizedBox(
                        width: width < 500 ? width : 420,
                        height: 900,
                        child:
                            LemonChatPanel(controller: c, onClose: () {}))))));
        await c.handleUserInput('Seoul from Dec 3 for 4 days');
        await tester.pumpAndSettle();
        expect(find.widgetWithText(SuggestedReply, 'You pick'), findsOneWidget);
        expect(find.text("Your hotel's name and area"), findsOneWidget);
        await tester.tap(find.widgetWithText(SuggestedReply, 'You pick'));
        await tester.pumpAndSettle();
        expect(c.hotelChoice, 'lemon');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('The itinerary shows Lemon\'s reason for her pick',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ItineraryView(
                  itinerary: plan([pick]),
                  onOpenLemon: () {},
                  onEdit: (_) {},
                  onMove: (_, __, ___) {},
                  legsFor: (_) async => const DayLegs()))));
      await tester.pumpAndSettle();
      expect(find.text("Lemon's pick"), findsOneWidget);
      expect(
          find.text('A well-known hotel a short walk from your must-visits. '
              'Check prices and reviews before booking.'),
          findsOneWidget);
    });
  });

  test('JSON: reasons, checks, chat fields and the plan request', () {
    final hotel = TripHotel.fromJson(
        {'name': 'Grand', 'lat': 1.0, 'lon': 2.0, 'reason': ' Close by. '})!;
    expect(
        (hotel.reason, hotel.toJson()['reason']), ('Close by.', 'Close by.'));
    final check = HotelCheck.fromJson({
      'status': 'verified',
      'hotel': {'name': 'Lotte', 'lat': 1, 'lon': 2, 'source': 'user'},
      'reply': 'Found **it**!'
    });
    expect((check.verified, check.hotel!.isUsers, check.reply),
        (true, true, 'Found it!'));
    expect(HotelCheck.fromJson({'status': 'weird'}).status, 'unavailable');
    final result = LemonChatResult.fromJson(
        {'reply': 'ok', 'hotel_name': ' Lotte ', 'hotel_choice': 'own'});
    expect((result.hotelName, result.hotelChoice), ('Lotte', 'own'));
    expect(
        LemonChatResult.fromJson({'reply': 'ok', 'hotel_choice': 'x'})
            .hotelChoice,
        isNull);
  });
}

class _NoHotels extends TravelApiService {
  @override
  Future<List<HotelItem>> searchHotels(
          {required String city, int radiusKm = 5}) async =>
      const [];
}
