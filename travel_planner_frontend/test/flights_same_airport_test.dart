// DECISIONS 086: a trip to the traveller's home airport (Kuala Lumpur with
// From = KUL) no longer searches KUL → KUL, which Duffel refuses with 422.
// The page asks where they fly from; a typed same-airport search says no
// flight is needed; a 422 gets a plain message without Retry. Fake services
// only; never a live backend.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/models/travel_models.dart';
import 'package:travel_planner_frontend/screens/views/flights_view.dart';
import 'package:travel_planner_frontend/services/travel_api_service.dart';

class AirportApi extends TravelApiService {
  final searches = <(String, String)>[];
  int? failWith;

  @override
  Future<List<Airport>> searchAirports(String place) async => [
        Airport(iataCode: 'KUL', name: 'Kuala Lumpur International Airport'),
        Airport(iataCode: 'SZB', name: 'Sultan Abdul Aziz Shah Airport'),
      ];

  @override
  Future<List<FlightOffer>> searchFlights({
    required String origin,
    required String destination,
    required String departureDate,
    int adults = 1,
  }) async {
    searches
        .add((origin.trim().toUpperCase(), destination.trim().toUpperCase()));
    if (failWith != null) throw TravelApiException(failWith!);
    return [];
  }
}

Future<void> pumpFlights(WidgetTester tester, AirportApi api,
    {TripContext? trip, double width = 1440}) async {
  tester.view.physicalSize = Size(width, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: FlightsView(
              apiService: api, trip: trip, now: () => DateTime(2026, 12, 8)))));
  await tester.pumpAndSettle();
}

Finder field(String label) => find.descendant(
    of: find
        .ancestor(of: find.text(label), matching: find.byType(Column))
        .first,
    matching: find.byType(TextField));

void main() {
  for (final width in [360.0, 800.0, 1440.0]) {
    testWidgets('A trip to the home airport asks where from at $width px',
        (tester) async {
      final api = AirportApi();
      await pumpFlights(tester, api,
          width: width,
          trip: TripContext(
              destination: 'Kuala Lumpur, Malaysia',
              startDate: DateTime(2026, 12, 26),
              travelers: 4));
      expect(api.searches, isEmpty);
      final from = tester.widget<TextField>(field('From (IATA)'));
      final to = tester.widget<TextField>(field('To (IATA)'));
      expect(from.controller!.text, isEmpty);
      expect(to.controller!.text, 'KUL');
      expect(
          find.text('Where are you flying from? Enter your airport code. '
              "Already in Kuala Lumpur? You won't need a flight."),
          findsOneWidget);
      expect(find.text(FlightsViewNotices.fromNeeded), findsOneWidget);
      expect(find.textContaining('Unable to load flights'), findsNothing);
      expect(find.textContaining('No flight offers found'), findsNothing);
      expect(tester.takeException(), isNull);

      // A local from Penang types their airport and searches.
      await tester.enterText(field('From (IATA)'), 'PEN');
      await tester.ensureVisible(find.text('Find Flights'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find Flights'));
      await tester.pumpAndSettle();
      expect(api.searches, [('PEN', 'KUL')]);
    });
  }

  testWidgets('A typed same-airport search needs no flight', (tester) async {
    final api = AirportApi();
    await pumpFlights(tester, api);
    expect(api.searches, [('KUL', 'NRT')]);
    await tester.enterText(field('To (IATA)'), 'kul');
    await tester.ensureVisible(find.text('Find Flights'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find Flights'));
    await tester.pumpAndSettle();
    expect(api.searches, hasLength(1));
    expect(find.text(FlightsViewNotices.sameAirport), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('A 422 says to check the search; other failures offer Retry',
      (tester) async {
    final api = AirportApi()..failWith = 422;
    await pumpFlights(tester, api);
    expect(find.text(FlightsViewNotices.badSearch), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    api.failWith = 502;
    await tester.ensureVisible(find.text('Find Flights'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find Flights'));
    await tester.pumpAndSettle();
    expect(
        find.text('Unable to load flights. Please try again.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });
}
