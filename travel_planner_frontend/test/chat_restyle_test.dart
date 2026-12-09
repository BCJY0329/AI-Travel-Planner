// The Lemon.ai chat restyle (DECISIONS 080): the dimmed page, word-only
// buttons, the thin progress bar, Lemon's avatar on the last of her
// messages, and the travel wallpaper. Fake services only; never a live
// backend (the app-level tests only open the chat, which calls nothing).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_planner_frontend/chat/chat_message.dart';
import 'package:travel_planner_frontend/chat/lemon_chat_controller.dart';
import 'package:travel_planner_frontend/config/app_theme.dart';
import 'package:travel_planner_frontend/main.dart';
import 'package:travel_planner_frontend/services/chat_settings.dart';
import 'package:travel_planner_frontend/widgets/chat_wallpaper.dart';
import 'package:travel_planner_frontend/widgets/lemon_avatar_image.dart';
import 'package:travel_planner_frontend/widgets/lemon_bubble.dart';
import 'package:travel_planner_frontend/widgets/lemon_chat_panel.dart';

import 'lemon_free_mode_test.dart' show QueueLemonApi;

Future<LemonChatController> panel(WidgetTester tester,
    {double width = 420,
    ChatMode mode = ChatMode.guided,
    String? field,
    void Function(LemonChatController)? setUp}) async {
  tester.view.physicalSize = Size(width, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  final c = LemonChatController(
      api: QueueLemonApi(), mode: mode, settings: MemoryChatSettingsStore());
  addTearDown(c.dispose);
  c.startIfNeeded();
  if (field != null) c.nextField = field;
  setUp?.call(c);
  await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
          body: SizedBox(
              width: width < 500 ? width : 420,
              height: 900,
              child: LemonChatPanel(controller: c, onClose: () {})))));
  await tester.pumpAndSettle();
  return c;
}

/// Buttons in the panel that carry an icon.
/// The only chat buttons with icons (2026-12-08).
final chromeIcons = <IconData>{
  Icons.settings_outlined,
  Icons.close_rounded,
  Icons.add_photo_alternate_outlined,
  Icons.arrow_upward_rounded,
};

Finder iconButtons() => find.descendant(
    of: find.byType(LemonChatPanel),
    matching: find.descendant(
        of: find.byWidgetPredicate(
            (w) => w is ButtonStyleButton || w is IconButton),
        matching: find.byType(Icon)));

void main() {
  group('The dimmed page', () {
    Future<void> openChat(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const TravelPlannerApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byType(LemonBubble));
      await tester.pumpAndSettle();
    }

    testWidgets('Wide screens dim the page; a tap there minimises the chat',
        (tester) async {
      await openChat(tester, 1440);
      final scrim = find.byKey(const ValueKey('chat-scrim'));
      expect(scrim, findsOneWidget);
      final box = tester.widget<ColoredBox>(
          find.descendant(of: scrim, matching: find.byType(ColoredBox)));
      expect(box.color.a, closeTo(.35, .01));
      expect(box.color.withValues(alpha: 1), AppTheme.chatScrim);
      await tester.tapAt(const Offset(40, 400));
      await tester.pumpAndSettle();
      expect(find.byType(LemonChatPanel), findsNothing);
      expect(find.byType(LemonBubble), findsOneWidget);
      expect(scrim, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Minimise closes the chat and the dim', (tester) async {
      await openChat(tester, 1440);
      await tester.tap(find.byTooltip('Close assistant'));
      await tester.pumpAndSettle();
      expect(find.byType(LemonChatPanel), findsNothing);
      expect(find.byKey(const ValueKey('chat-scrim')), findsNothing);
    });

    for (final width in [360.0, 800.0]) {
      testWidgets('No dim on a full-screen chat at $width px', (tester) async {
        await openChat(tester, width);
        expect(find.byType(LemonChatPanel), findsOneWidget);
        expect(find.byKey(const ValueKey('chat-scrim')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Words only, but for the four icon buttons', () {
    for (final width in [360.0, 800.0, 1440.0]) {
      testWidgets(
          'Only settings, close, photos and send have icons at $width px',
          (tester) async {
        for (final field in [
          'destination',
          'dates',
          'travelers',
          'budget_level',
          'hotel',
          'interests',
          'pace',
          'must_visit',
          'confirm',
        ]) {
          await panel(tester, width: width, field: field, setUp: (c) {
            c
              ..destination = 'Kyoto'
              ..startDate = '2026-12-20'
              ..endDate = '2026-12-22';
          });
          // Some steps hide the typing bar, so check no other icon shows.
          expect(tester.widgetList<Icon>(iconButtons()).map((i) => i.icon),
              everyElement(isIn(chromeIcons)),
              reason: field);
          expect(tester.takeException(), isNull, reason: field);
        }
      });
    }

    for (final width in [360.0, 800.0, 1440.0]) {
      testWidgets('Header: Lemon on the left, icons on the right at $width px',
          (tester) async {
        await panel(tester, width: width, field: 'destination');
        final panelBox = tester.getRect(find.byType(LemonChatPanel));
        final avatar = tester.getRect(find.byType(LemonAvatarImage).first);
        final close = tester.getRect(find.byTooltip('Close assistant'));
        final gear = tester.getRect(find.byTooltip('Chat settings'));
        expect(avatar.left - panelBox.left, lessThan(40));
        expect(panelBox.right - close.right, lessThan(24));
        expect(gear.right, lessThanOrEqualTo(close.left));
        expect((avatar.center.dy - close.center.dy).abs(), lessThan(4));
        // A flat lemon-sand header, no gradient (DECISIONS 081, 085).
        final header = tester
            .widgetList<Container>(find.ancestor(
                of: find.byType(LemonAvatarImage).first,
                matching: find.byType(Container)))
            .firstWhere((w) => w.color != null);
        expect(header.color, AppTheme.chatHeader);
        expect(AppTheme.chatHeader, const Color(0xFFF8E6A0));
        expect(header.decoration, isNull);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('The header, message box and brief use words', (tester) async {
      final c = await panel(tester, field: 'confirm', mode: ChatMode.free,
          setUp: (c) {
        c
          ..destination = 'Kyoto'
          ..startDate = '2026-12-20'
          ..endDate = '2026-12-22'
          ..hotelChoice = 'lemon';
      });
      final semantics = tester.ensureSemantics();
      for (final tip in [
        'Chat settings',
        'Close assistant',
        'Add photos (up to ${LemonChatController.maxPhotos})',
        'Send message',
      ]) {
        expect(find.byTooltip(tip), findsOneWidget, reason: tip);
      }
      expect(find.text('Change'), findsWidgets);
      for (final label in [
        'Change destination',
        'Change dates',
        'Change travelers',
        'Change hotel',
        'Change must-visit spots',
      ]) {
        // Rows scrolled out of view have no semantics yet; the widget
        // carries the label either way.
        expect(
            find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.label == label),
            findsOneWidget,
            reason: label);
      }
      final travelers = find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Change travelers');
      await tester.ensureVisible(travelers);
      await tester.pumpAndSettle();
      await tester.tap(travelers);
      await tester.pumpAndSettle();
      expect(c.editingField, 'travelers');
      semantics.dispose();
    });
  });

  group('Progress', () {
    testWidgets('Guided counts its nine steps; free text its four',
        (tester) async {
      await panel(tester, field: 'hotel');
      expect(find.text('Step 5 of 9 · Hotel'), findsOneWidget);
      await panel(tester, field: 'must_visit');
      expect(find.text('Step 8 of 9 · Spots'), findsOneWidget);
      await panel(tester, mode: ChatMode.free, field: 'hotel');
      expect(find.text('Step 3 of 4 · Hotel'), findsOneWidget);
      await panel(tester, mode: ChatMode.free, field: 'confirm');
      expect(find.text('Step 4 of 4 · Brief'), findsOneWidget);
    });
  });

  group('Messages', () {
    testWidgets('Lemon\'s avatar shows only beside her last message in a row',
        (tester) async {
      await panel(tester, field: 'destination', setUp: (c) {
        c.messages.addAll([
          ChatMessage.text(ChatSender.bot, 'One'),
          ChatMessage.text(ChatSender.bot, 'Two'),
          ChatMessage.text(ChatSender.user, 'Kyoto'),
          ChatMessage.text(ChatSender.bot, 'Three'),
        ]);
      });
      // The greeting plus 'One' and 'Two' are one run: one avatar for it,
      // and one for 'Three'. The header has its own.
      final inList = find.descendant(
          of: find.byType(ListView), matching: find.byType(LemonAvatarImage));
      expect(inList, findsNWidgets(2));
      final two = tester.getRect(find.text('Two'));
      final avatar = tester.getRect(inList.first);
      expect((avatar.bottom - two.bottom).abs(), lessThan(14));
    });

    for (final width in [360.0, 800.0, 1440.0]) {
      testWidgets('The travel wallpaper sits behind the messages at $width px',
          (tester) async {
        await panel(tester, width: width, field: 'destination');
        expect(find.byType(ChatWallpaper), findsOneWidget);
        final painter = tester
            .widgetList<CustomPaint>(find.descendant(
                of: find.byType(ChatWallpaper),
                matching: find.byType(CustomPaint)))
            .map((p) => p.painter)
            .whereType<TravelWallpaperPainter>()
            .single;
        expect((painter.background, painter.stroke),
            (AppTheme.chatWallpaper, AppTheme.chatDoodle));
        expect(tester.takeException(), isNull);
      });
    }
  });
}
