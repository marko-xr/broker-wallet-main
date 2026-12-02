// TASK 03A, Issue 01: the Requests list's Sale category count.
//
// Root cause: the stat card compared request.requestType against the literal
// 'sale', but the only values the app ever writes or reads are 'rent' and
// 'sell' (public.listing_transaction_type; RequestTab.sell in
// add_requested_viewmodel.dart). 'sale' never matched, so the Sale count was
// always 0 and tapping the Sale card to filter also silently showed nothing.
// The parallel Offers screen already compared against 'sell' correctly.
//
// These tests pump the real RequestedListView with a real
// RequestedListViewModel and a fake RequestService stream (as in
// requests_local_first_test.dart), and read the rendered counts through the
// Keys added to the stat cards for this purpose.
import 'dart:async';
import 'dart:io';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/themes/app_theme.dart';
import 'package:broker_wallet/src/data/models/ScreensModel/request_model.dart';
import 'package:broker_wallet/src/data/models/property_status.dart';
import 'package:broker_wallet/src/services/ScreenServices/request_service.dart';
import 'package:broker_wallet/src/services/encrypted_account_list_cache.dart';
import 'package:broker_wallet/src/services/requests_local_cache.dart';
import 'package:broker_wallet/src/viewmodels/ListScreens/list_requests_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/ViewLists/requests_list_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _saleCountKey = ValueKey('requests-sale-count');
const _rentCountKey = ValueKey('requests-rent-count');
const _saleCardKey = ValueKey('requests-sale-stat-card');

RequestModel _request(
  String id, {
  required String requestType,
  PropertyStatus status = PropertyStatus.active,
}) =>
    RequestModel(
      id: id,
      userId: 'owner-1',
      requestType: requestType,
      selectedCity: 'Dubai',
      selectedAreas: const ['Marina'],
      location: 'Tower 1',
      phoneNumber: '500000000',
      countryCode: '+971',
      minPrice: '1000',
      maxPrice: '2000',
      notes: 'note $id',
      propertyType: 'residential',
      specificPropertyType: 'apartment',
      rooms: 2,
      bathrooms: 1,
      status: status,
      createdAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
      updatedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
    );

/// A row exactly as PostgREST returns it for `requests`, the same shape
/// `RequestModel.fromSupabaseMap` and the live `_requestFromRow` (in
/// SupabaseCoreEntitiesService) both parse — not a hand-built RequestModel.
Map<String, dynamic> _supabaseRow(
  String id, {
  required String requestType,
  String status = 'active',
}) =>
    {
      'id': id,
      'owner_id': 'owner-1',
      'request_type': requestType,
      'selected_city': 'Dubai',
      'location_text': 'Tower 1',
      'phone_number': '500000000',
      'country_code': '+971',
      'min_price': 1000,
      'max_price': 2000,
      'square_footage': 900,
      'notes': 'note $id',
      'property_type': 'residential',
      'specific_property_type': 'apartment',
      'rooms': 2,
      'bathrooms': 1,
      'status': status,
      'created_at': '2026-01-02T03:04:05.000Z',
      'updated_at': '2026-01-02T03:04:05.000Z',
      'request_areas': [
        {'area': 'Marina', 'ordinal': 0},
      ],
    };

class _Requests extends RequestService {
  _Requests(this.c);
  final StreamController<List<RequestModel>> c;
  @override
  Stream<List<RequestModel>> watchUserRequestsLocalFirst() => c.stream;
}

Widget _app(Widget child, Locale locale) => MaterialApp(
      locale: locale,
      theme: AppTheme.lightTheme,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: child,
    );

class _Harness {
  _Harness(this.vm, this._controller);
  final RequestedListViewModel vm;
  final StreamController<List<RequestModel>> _controller;

  Future<void> emit(WidgetTester tester, List<RequestModel> items) async {
    _controller.add(items);
    await tester.pump();
    await tester.pump();
  }
}

Future<_Harness> _pumpRequests(
  WidgetTester tester,
  List<RequestModel> initial, {
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(412, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = StreamController<List<RequestModel>>();
  addTearDown(controller.close);
  final vm = RequestedListViewModel(requestService: _Requests(controller));
  await tester.pumpWidget(_app(RequestedListView(viewModel: vm), locale));
  await tester.pump();
  final harness = _Harness(vm, controller);
  await harness.emit(tester, initial);
  return harness;
}

int _countAt(WidgetTester tester, Key key) =>
    int.parse((tester.widget(find.byKey(key)) as Text).data!);

void main() {
  setUpAll(() async {
    await AppLocalizations.preloadAllLanguages();
  });

  testWidgets('Sale and Rent counts match each category exactly',
      (tester) async {
    // The table from the task: [saleCount, rentCount].
    const cases = [
      [1, 3],
      [5, 2],
      [4, 0],
      [0, 4],
      [10, 10]
    ];
    for (final c in cases) {
      final sale = c[0];
      final rent = c[1];
      final items = [
        for (var i = 0; i < sale; i++) _request('s$i', requestType: 'sell'),
        for (var i = 0; i < rent; i++) _request('r$i', requestType: 'rent'),
      ];
      await _pumpRequests(tester, items);
      expect(_countAt(tester, _saleCountKey), sale,
          reason: 'sale=$sale rent=$rent');
      expect(_countAt(tester, _rentCountKey), rent,
          reason: 'sale=$sale rent=$rent');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets(
      'Zero counts show correctly in the archived view when nothing is '
      'archived (no cross-status leakage)', (tester) async {
    final harness = await _pumpRequests(tester, [
      _request('r1', requestType: 'rent'),
      _request('s1', requestType: 'sell'),
    ]);
    expect(_countAt(tester, _saleCountKey), 1);
    expect(_countAt(tester, _rentCountKey), 1);

    await tester.tap(find.byIcon(Icons.archive));
    await tester.pump();
    expect(harness.vm.showInactiveOnly, isTrue);
    expect(_countAt(tester, _saleCountKey), 0);
    expect(_countAt(tester, _rentCountKey), 0);
  });

  testWidgets('Tapping the Sale card filters the list to sale requests only',
      (tester) async {
    final harness = await _pumpRequests(tester, [
      _request('r1', requestType: 'rent'),
      _request('r2', requestType: 'rent'),
      _request('s1', requestType: 'sell'),
    ]);
    expect(_countAt(tester, _saleCountKey), 1);
    expect(_countAt(tester, _rentCountKey), 2);

    await tester.tap(find.byKey(_saleCardKey));
    await tester.pump();

    expect(harness.vm.selectedFilter, 'sale');
    expect(harness.vm.filteredRequests.map((r) => r.id), ['s1']);
    expect(find.byKey(const ValueKey('request_s1')), findsWidgets);
    expect(find.byKey(const ValueKey('request_r1')), findsNothing);
    expect(find.byKey(const ValueKey('request_r2')), findsNothing);

    await tester.tap(find.byKey(_saleCardKey));
    await tester.pump();
    expect(harness.vm.selectedFilter, isNull);
  });

  testWidgets(
      'Counts stay correct through create, edit, type change and '
      'delete (a refresh/cache replace is exactly this stream pattern)',
      (tester) async {
    final harness = await _pumpRequests(tester, [
      _request('r1', requestType: 'rent'),
      _request('r2', requestType: 'rent'),
    ]);
    expect(_countAt(tester, _rentCountKey), 2);
    expect(_countAt(tester, _saleCountKey), 0);

    // Create: a new sale request arrives.
    await harness.emit(tester, [
      _request('r1', requestType: 'rent'),
      _request('r2', requestType: 'rent'),
      _request('s1', requestType: 'sell'),
    ]);
    expect(_countAt(tester, _rentCountKey), 2);
    expect(_countAt(tester, _saleCountKey), 1);

    // Edit: r2's type changes from Rent to Sale.
    await harness.emit(tester, [
      _request('r1', requestType: 'rent'),
      _request('r2', requestType: 'sell'),
      _request('s1', requestType: 'sell'),
    ]);
    expect(_countAt(tester, _rentCountKey), 1);
    expect(_countAt(tester, _saleCountKey), 2);

    // Delete: s1 is removed.
    await harness.emit(tester, [
      _request('r1', requestType: 'rent'),
      _request('r2', requestType: 'sell'),
    ]);
    expect(_countAt(tester, _rentCountKey), 1);
    expect(_countAt(tester, _saleCountKey), 1);

    // Edit: r2's type changes back from Sale to Rent.
    await harness.emit(tester, [
      _request('r1', requestType: 'rent'),
      _request('r2', requestType: 'rent'),
    ]);
    expect(_countAt(tester, _rentCountKey), 2);
    expect(_countAt(tester, _saleCountKey), 0);
  });

  testWidgets('Tapping the Rent card filters to rent requests only',
      (tester) async {
    final harness = await _pumpRequests(tester, [
      _request('r1', requestType: 'rent'),
      _request('s1', requestType: 'sell'),
      _request('s2', requestType: 'sell'),
    ]);
    await tester.tap(find.byKey(const ValueKey('requests-rent-stat-card')));
    await tester.pump();
    expect(harness.vm.selectedFilter, 'rent');
    expect(harness.vm.filteredRequests.map((r) => r.id), ['r1']);
    expect(find.byKey(const ValueKey('request_s1')), findsNothing);
    expect(_countAt(tester, _saleCountKey), 2,
        reason: 'the counts keep their scope while a category is selected');
    expect(_countAt(tester, _rentCountKey), 1);
  });

  testWidgets('Counts are correct in Arabic too', (tester) async {
    await _pumpRequests(
      tester,
      [
        _request('r1', requestType: 'rent'),
        _request('s1', requestType: 'sell'),
        _request('s2', requestType: 'sell'),
      ],
      locale: const Locale('ar'),
    );
    expect(_countAt(tester, _rentCountKey), 1);
    expect(_countAt(tester, _saleCountKey), 2);
  });

  group(
      'realistic Supabase rows through the real model and encrypted cache '
      '(the owner-reported table, not hand-built mocks)', () {
    late Directory tempDir;
    const cache = RequestsLocalCache();
    // The account of [_supabaseRow]: the cache keeps no other account's rows.
    const uid = 'owner-1';
    String listsDir() => '${tempDir.path}${Platform.pathSeparator}'
        '${EncryptedAccountListCache.directoryName}';

    setUpAll(() {
      tempDir =
          Directory.systemTemp.createTempSync('requests_sale_realistic_test');
      Hive.init(tempDir.path);
      EncryptedAccountListCache.debugStorageRoot = tempDir.path;
    });

    tearDownAll(() async {
      await Hive.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
    });

    tearDown(() async {
      for (var attempt = 0;; attempt++) {
        try {
          await Hive.deleteBoxFromDisk(RequestsLocalCache.boxNameForUid(uid),
              path: listsDir());
          break;
        } on FileSystemException {
          if (attempt == 20) rethrow;
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
    });

    // The exact table from the owner's correction request.
    const cases = [
      [1, 3],
      [2, 3],
      [3, 0],
      [0, 3],
      [0, 0],
    ];
    for (final c in cases) {
      final sale = c[0];
      final rent = c[1];
      testWidgets(
          'sale=$sale rent=$rent: row -> RequestModel.fromSupabaseMap -> '
          'encrypted cache round trip -> view', (tester) async {
        final rows = [
          for (var i = 0; i < sale; i++)
            _supabaseRow('s$i', requestType: 'sell'),
          for (var i = 0; i < rent; i++)
            _supabaseRow('r$i', requestType: 'rent'),
        ];
        final models = rows.map(RequestModel.fromSupabaseMap).toList();
        // The real factory keeps the DB value exactly as the enum stores it.
        expect(models.where((m) => m.requestType == 'sell').length, sale);
        expect(models.where((m) => m.requestType == 'rent').length, rent);

        // The same encrypted local cache the offline-first read uses. It
        // does real file I/O, which never completes in the fake-async zone
        // of a widget test, so it runs outside that zone.
        final cached = await tester.runAsync(() async {
          await cache.write(uid, models);
          return cache.read(uid);
        });
        expect(cached, isNotNull);

        if (sale + rent == 0) {
          await _pumpRequests(tester, cached!);
          expect(find.byKey(_saleCountKey), findsNothing,
              reason: 'no requests at all shows the empty state, not 0/0 '
                  'stat cards');
          return;
        }
        await _pumpRequests(tester, cached!);
        expect(_countAt(tester, _saleCountKey), sale,
            reason: 'sale=$sale rent=$rent');
        expect(_countAt(tester, _rentCountKey), rent,
            reason: 'sale=$sale rent=$rent');

        // Leave the screen and open it again from the saved copy.
        await tester.pumpWidget(const SizedBox());
        final reopened = await tester.runAsync(() => cache.read(uid));
        await _pumpRequests(tester, reopened!);
        expect(_countAt(tester, _saleCountKey), sale,
            reason: 'reopened: sale=$sale rent=$rent');
        expect(_countAt(tester, _rentCountKey), rent,
            reason: 'reopened: sale=$sale rent=$rent');
      });
    }
  });
}
