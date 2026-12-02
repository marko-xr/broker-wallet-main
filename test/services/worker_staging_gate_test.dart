// Task 02D: the whole-app staging Worker route for DEBUG acceptance builds.
// The staging gate key is honored only in a debug build, only for an https
// *.workers.dev Worker that is not production, and reaches only that Worker's
// own origin; Supabase, signed storage links and other hosts never see it.
import 'package:broker_wallet/src/config/r2_config.dart';
import 'package:broker_wallet/src/services/app_access_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _staging = 'https://r2-profile-upload-staging.example.workers.dev';
const _key = 'test-gate-key-0123456789';

void main() {
  setUp(AppAccessPolicy.debugReset);

  group('the staging gate key', () {
    String resolve(String worker, {String key = _key, bool debug = true}) =>
        R2Config.resolveWorkerStagingKey(
            worker: worker, key: key, debugBuild: debug);

    test('is used by a debug build pointed at an https workers.dev Worker', () {
      expect(resolve(_staging), _key);
      expect(resolve('$_staging/'), _key);
      expect(resolve(_staging, key: '  $_key  '), _key);
    });

    test('is never used by a profile or release build', () {
      expect(resolve(_staging, debug: false), '');
    });

    test('is never used for production or any other kind of address', () {
      expect(resolve(R2Config.productionWorkerUrl), '');
      expect(resolve('https://MEDIA-API.brokerwallet.ae'), '');
      expect(resolve('https://staging.brokerwallet.ae'), '',
          reason: 'not workers.dev');
      expect(
          resolve('http://r2-profile-upload-staging.example.workers.dev'), '',
          reason: 'not https');
      expect(
          resolve('https://user@r2-profile-upload-staging.example.workers.dev'),
          '');
      expect(resolve('$_staging?x=1'), '');
      expect(resolve('not a url'), '');
    });

    test('is empty without a key, and a test build has none', () {
      expect(resolve(_staging, key: ''), '');
      expect(resolve(_staging, key: '   '), '');
      expect(R2Config.workerStagingKey, '',
          reason: 'no WORKER_STAGING_KEY is defined for the test run');
    });
  });

  group('the guarded client', () {
    Future<List<http.BaseRequest>> sendAll(
      List<http.BaseRequest> requests, {
      String worker = _staging,
      String key = _key,
    }) async {
      final sent = <http.BaseRequest>[];
      final client = PolicyGuardedClient(
        MockClient((request) async {
          sent.add(request);
          return http.Response('{}', 200);
        }),
        workerUrl: () => worker,
        workerStagingKey: () => key,
      );
      for (final request in requests) {
        await client.send(request);
      }
      return sent;
    }

    String? gateOf(http.BaseRequest request) =>
        request.headers[R2Config.stagingGateHeader];

    test('adds the gate only to the staging Worker\'s own origin', () async {
      final sent = await sendAll([
        http.Request('POST', Uri.parse('$_staging/account/delete')),
        http.Request('POST', Uri.parse('$_staging/authorize')),
        http.Request('GET',
            Uri.parse('https://rbvcnvqpdqrhywcgxkne.supabase.co/auth/v1/user')),
        http.Request(
            'PUT',
            Uri.parse(
                'https://acct.r2.cloudflarestorage.com/broker-wallet-media-staging/profiles/x.jpg?X-Amz-Signature=s')),
        http.Request(
            'GET',
            Uri.parse(
                'https://r2-profile-upload-staging.example.workers.dev:8443/authorize')),
        http.Request(
            'GET',
            Uri.parse(
                'http://r2-profile-upload-staging.example.workers.dev/authorize')),
        http.Request(
            'GET', Uri.parse('https://evil.example.workers.dev/authorize')),
      ]);
      expect(sent.map(gateOf).toList(),
          [_key, _key, null, null, null, null, null]);
    });

    test('keeps a gate header the caller set itself', () async {
      final request = http.Request(
          'POST', Uri.parse('$_staging/toolkit-documents/authorize'))
        ..headers[R2Config.stagingGateHeader] = 'toolkit-own-key';
      final sent = await sendAll([request]);
      expect(gateOf(sent.single), 'toolkit-own-key');
    });

    test('adds nothing when no key applies (production, profile or release)',
        () async {
      final production = await sendAll(
        [
          http.Request('POST',
              Uri.parse('${R2Config.productionWorkerUrl}/account/delete'))
        ],
        worker: R2Config.productionWorkerUrl,
        key: '',
      );
      expect(gateOf(production.single), isNull);
      final noKey = await sendAll(
          [http.Request('POST', Uri.parse('$_staging/account/delete'))],
          key: '');
      expect(gateOf(noKey.single), isNull);
    });

    test(
        'the default client reads the build configuration: no key in a test build',
        () async {
      final sent = <http.BaseRequest>[];
      final client = PolicyGuardedClient(MockClient((request) async {
        sent.add(request);
        return http.Response('{}', 200);
      }));
      await client.send(http.Request(
          'POST', Uri.parse('${R2Config.workerUrl}/account/delete')));
      expect(gateOf(sent.single), isNull);
    });
  });
}
