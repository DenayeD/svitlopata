import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:svitlopata/app/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:svitlopata/features/places/data/models/saved_location.dart';
import 'package:svitlopata/features/places/presentation/add_location_screen.dart';
import 'package:timezone/data/latest.dart' as timezone_data;

void main() {
  testWidgets('shows the empty places state', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: SvitlopataApp()));
    await tester.pumpAndSettle();

    expect(find.text('Світлопата'), findsOneWidget);
    expect(find.textContaining('Додайте адресу або підчергу'), findsOneWidget);
    expect(find.text('Графік'), findsNothing);
    expect(find.text('Адреси'), findsNothing);
    expect(find.text('Налаштування'), findsNothing);
  });

  testWidgets('shows the logo and only the active navigation label', (
    tester,
  ) async {
    timezone_data.initializeTimeZones();
    SharedPreferences.setMockInitialValues({
      'saved_locations_v1': jsonEncode([
        {'id': 'home', 'name': 'Дім', 'subqueue': '0', 'isPrimary': true},
      ]),
    });
    await tester.pumpWidget(const ProviderScope(child: SvitlopataApp()));
    await tester.pumpAndSettle();

    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.text('Графік'), findsOneWidget);
    expect(find.text('Адреси'), findsNothing);
    expect(find.text('Налаштування'), findsNothing);

    await tester.tap(find.byIcon(Icons.location_on_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Адреси'), findsOneWidget);
    expect(find.text('Графік'), findsNothing);
    expect(find.text('Налаштування'), findsNothing);
  });

  testWidgets('saves a manually entered subqueue', (tester) async {
    SavedLocation? result;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<SavedLocation>(
                    MaterialPageRoute(
                      builder: (_) => const AddLocationScreen(),
                    ),
                  );
                },
                child: const Text('Open add location'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open add location'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ввести підчергу вручну'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('manual-subqueue-field')),
      '2.1',
    );
    await tester.tap(find.text('Зберегти місце'));
    await tester.pumpAndSettle();

    expect(result?.name, 'Дім');
    expect(result?.subqueue, '2.1');
  });
}
