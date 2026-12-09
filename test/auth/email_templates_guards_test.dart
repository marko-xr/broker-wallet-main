// Source guards for the authentication email templates and the public brand
// assets. They read the files the owner will paste into Supabase and deploy
// to Cloudflare, and hold the rules that made the old setup fail: a link
// pointing at a different domain than the sender, and a logo URL that a
// single-page host answered with 200 text/html instead of 404.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// A line break, as one character.
final String _newline = String.fromCharCode(10);

File _file(String path) {
  final file = File(path);
  if (!file.existsSync()) fail('missing $path');
  return file;
}

String _read(String path) => _file(path).readAsStringSync();

/// The templates that carry a code for the user to type.
const _codeTemplates = <String>[
  'supabase/templates/confirm_signup.html',
  'supabase/templates/recovery.html',
  'supabase/templates/email_change.html',
  'supabase/templates/reauthentication.html',
];

/// The final (stage 2) templates: codes and notices, no links.
List<String> _allTemplates() => _htmlIn('supabase/templates', recursive: false);

/// The stage 1 transition templates: the same code plus the existing link.
List<String> _hybridTemplates() =>
    _htmlIn('supabase/templates/stage1-hybrid', recursive: false);

List<String> _htmlIn(String folder, {required bool recursive}) =>
    Directory(folder)
        .listSync(recursive: recursive)
        .whereType<File>()
        .map((f) => f.path.replaceAll(r'\', '/'))
        .where((p) => p.endsWith('.html'))
        .toList()
      ..sort();

/// Every template file of every stage, as paths relative to the folder.
List<String> _everyTemplateFile() =>
    _htmlIn('supabase/templates', recursive: true)
        .map((p) => p.split('supabase/templates/').last)
        .toList();

/// Any promise of a fixed validity: the app shows the configured expiry.
final RegExp _fixedExpiry = RegExp(
  r'\d+\s*(minutes?|hours?|دقيقة|دقائق|ساعة|ساعات)',
  caseSensitive: false,
);

/// The asset host, versioned path only: a published version never changes.
final RegExp _logoUrl = RegExp(
  r'^https://assets\.brokerwallet\.ae/brand/v[0-9]+/[a-z0-9\-]+\.png$',
);

void main() {
  group('an authentication email carries a code, and nothing to click', () {
    test('each code template has exactly one token placeholder', () {
      for (final path in _codeTemplates) {
        expect(
          RegExp(r'\{\{\s*\.Token\s*\}\}').allMatches(_read(path)).length,
          1,
          reason: '$path must show the code once',
        );
      }
    });

    test('no template builds a link, of any kind', () {
      // This is the whole point. A link in these messages points at the
      // Supabase project host while the sender is brokerwallet.ae - the shape
      // of a phishing mail - and a mail scanner that follows it spends the
      // one-time link before the user ever sees the message.
      for (final path in _allTemplates()) {
        final html = _read(path);
        expect(html, isNot(contains('ConfirmationURL')), reason: path);
        expect(html, isNot(contains('TokenHash')), reason: path);
        expect(html, isNot(contains('.SiteURL')), reason: path);
        expect(html, isNot(contains('.RedirectTo')), reason: path);
        expect(RegExp(r'<a[\s>]').hasMatch(html), isFalse, reason: path);
        expect(html, isNot(contains('href=')), reason: path);
      }
    });

    test('a security notice never carries a code', () {
      final html =
          _read('supabase/templates/password_changed_notification.html');
      expect(html, isNot(contains('.Token')));
    });

    test('the only thing loaded from the network is the brand logo', () {
      // One host, and it is the asset host: no tracking pixel, no remote
      // stylesheet, no web font, no script.
      final allowed = _logoUrl;
      for (final path in [..._allTemplates(), ..._hybridTemplates()]) {
        final html = _read(path);
        for (final match in RegExp(r'https?://[^"\s>]+').allMatches(html)) {
          final url = match.group(0)!;
          if (url.startsWith('http://www.w3.org/')) continue; // xmlns
          expect(allowed.hasMatch(url), isTrue, reason: '$path loads $url');
        }
        expect(html, isNot(contains('<script')), reason: path);
        expect(html, isNot(contains('<link ')), reason: path);
        expect(html.toLowerCase(), isNot(contains('nmodigital.com')),
            reason: '$path still points at the old host');
        expect(html.toLowerCase(), isNot(contains('app.brokerwallet.ae')),
            reason: '$path serves brand art from the app host');
      }
    });

    test('both languages are present, each in its own direction', () {
      for (final path in _codeTemplates) {
        final html = _read(path);
        expect(html, contains('dir="rtl"'), reason: path);
        expect(html, contains('dir="ltr"'), reason: path);
        // Arabic letters really are in the file, not a placeholder.
        expect(RegExp(r'[\u0600-\u06FF]').hasMatch(html), isTrue,
            reason: '$path has no Arabic');
        expect(RegExp(r'[A-Za-z]{4,}').hasMatch(html), isTrue, reason: path);
      }
    });

    test('nothing in a template could be a secret or a real person', () {
      for (final path in _allTemplates()) {
        final html = _read(path);
        expect(html, isNot(contains('eyJhbGciOi')), reason: path);
        for (final pattern in const [
          'api_key',
          'apikey',
          'service_role',
          'sb_secret',
          'password=',
          'Bearer '
        ]) {
          expect(html, isNot(contains(pattern)), reason: '$path has $pattern');
        }
        // The only address a template may mention is the one GoTrue fills in.
        for (final match
            in RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+').allMatches(html)) {
          fail('$path contains the address ${match.group(0)}');
        }
      }
    });
  });

  group('the local config describes local, and says so', () {
    final config = _read('supabase/config.toml');

    test('every template file is wired up and exists', () {
      for (final path in _codeTemplates) {
        expect(config, contains(path.replaceFirst('supabase/', './supabase/')),
            reason: '$path is not referenced by config.toml');
      }
      // Only the lines that are actually in force: the file keeps the CLI's
      // own commented-out samples, which name files this project has no
      // reason to own.
      final active = config
          .split(_newline)
          .where((line) => !line.trimLeft().startsWith('#'))
          .join(_newline);
      for (final match
          in RegExp(r'content_path\s*=\s*"\./([^"]+)"').allMatches(active)) {
        final referenced = match.group(1)!;
        expect(File(referenced).existsSync(), isTrue,
            reason: 'config.toml points at a missing $referenced');
      }
    });

    test('the warning about pushing this file is still there', () {
      // Removing it is how a local default silently becomes production.
      expect(config, contains('supabase config push'));
      expect(config, contains('site_url = "http://127.0.0.1:3000"'),
          reason: 'this file is local, and must stay obviously local');
    });

    test('the password-changed notice stays off until the owner says', () {
      final enabled = RegExp(
        r'^\s*\[auth\.email\.notification\.password_changed\]',
        multiLine: true,
      ).hasMatch(config);
      expect(enabled, isFalse, reason: 'it would start emailing real accounts');
    });
  });

  group('the public brand assets are public, static and separate', () {
    test('both logo files are real PNGs', () {
      for (final name in const [
        'brand-assets/public/brand/v1/broker-wallet-logo.png',
        'brand-assets/public/brand/v1/broker-wallet-logo-email.png',
      ]) {
        final bytes = _file(name).readAsBytesSync();
        expect(bytes.sublist(0, 8),
            [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
            reason: '$name is not a PNG');
        expect(utf8.decode(bytes.sublist(12, 16)), 'IHDR', reason: name);
      }
    });

    test('the email logo is opaque, because the mark sinks into dark', () {
      // Byte 25 of a PNG is the IHDR colour type: 2 is RGB, 6 is RGBA.
      final email =
          _file('brand-assets/public/brand/v1/broker-wallet-logo-email.png')
              .readAsBytesSync();
      expect(email[25], 2,
          reason: 'an email client chooses its own background');
      final plain = _file('brand-assets/public/brand/v1/broker-wallet-logo.png')
          .readAsBytesSync();
      expect(plain[25], 6, reason: 'the general-purpose mark keeps its alpha');
    });

    test('the asset host has no single-page fallback', () {
      // A fallback is what turned a missing file into 200 text/html and hid
      // the broken logo from every monitor. Cloudflare Pages falls back to
      // the root index.html unless the project has a top-level 404.html.
      expect(File('brand-assets/public/_redirects').existsSync(), isFalse);
      final notFound = _read('brand-assets/public/404.html');
      expect(notFound, contains('noindex'));
      expect(RegExp(r'https?://').hasMatch(notFound), isFalse,
          reason: 'the 404 page loads nothing');
      final index = _read('brand-assets/public/index.html');
      expect(index, isNot(contains('404')));
      expect(index, contains('src="/brand/v1/'));
    });

    test('each header is set by exactly one rule', () {
      // Pages merges every matching rule and joins a repeated header with a
      // comma, which would turn two Cache-Control lines into a conflict.
      final headers = _read('brand-assets/public/_headers');
      final names = headers
          .split(_newline)
          .where((l) => l.startsWith('  ') && l.contains(':'))
          .map((l) => l.trim().split(':').first.toLowerCase())
          .toList();
      expect(names.toSet().length, names.length, reason: names.join(', '));
      expect(headers,
          contains('Cache-Control: public, max-age=31536000, immutable'));
      expect(headers, contains('X-Content-Type-Options: nosniff'));
      expect(headers, isNot(contains('Set-Cookie')));
    });

    test('only public files are in the deploy root', () {
      final files = Directory('brand-assets/public')
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) =>
              f.path.replaceAll(r'\', '/').split('brand-assets/public/').last)
          .toList()
        ..sort();
      expect(files, [
        '404.html',
        '_headers',
        'brand/v1/broker-wallet-logo-email.png',
        'brand/v1/broker-wallet-logo.png',
        'index.html',
      ]);
    });

    test('the manifest matches the bytes that would be deployed', () {
      final manifest = jsonDecode(_read('brand-assets/manifest.json'))
          as Map<String, dynamic>;
      expect(manifest['deploy_root'], 'brand-assets/public');
      expect(manifest['status'], 'implemented locally; not deployed');
      final source = manifest['source'] as Map<String, dynamic>;
      expect(
          sha256
              .convert(_file(source['path'] as String).readAsBytesSync())
              .toString(),
          source['sha256'],
          reason: 'the approved source logo changed: regenerate and review');
      final assets = (manifest['assets'] as List).cast<Map<String, dynamic>>();
      for (final asset in assets) {
        final bytes =
            _file('brand-assets/public/${asset['path']}').readAsBytesSync();
        expect(sha256.convert(bytes).toString(), asset['sha256'],
            reason: '${asset['path']} changed without a new version');
        expect(bytes.length, asset['bytes'], reason: asset['path'] as String);
        expect(asset['url'], 'https://assets.brokerwallet.ae/${asset['path']}');
      }
      final email = assets
          .singleWhere((a) => (a['path'] as String).endsWith('-email.png'));
      for (final path in [..._allTemplates(), ..._hybridTemplates()]) {
        final html = _read(path);
        for (final match in RegExp(r'https://assets[^"]+').allMatches(html)) {
          expect(match.group(0), email['url'], reason: path);
        }
      }
    });
  });

  group('no template promises a validity the server might not have', () {
    test('no fixed number of minutes or hours, in any stage', () {
      for (final path in [..._allTemplates(), ..._hybridTemplates()]) {
        expect(_fixedExpiry.hasMatch(_read(path)), isFalse,
            reason: '$path promises a fixed validity; the app shows the '
                'configured expiry instead');
      }
    });
  });

  group('stage 1 keeps the link the installed apps need, beside the code', () {
    test('the transition set is exactly sign-up, recovery and email change',
        () {
      expect(
        _hybridTemplates().map((p) => p.split('/').last).toList(),
        ['confirm_signup.html', 'email_change.html', 'recovery.html'],
      );
    });

    test('one code, and the link once per language, only as a link', () {
      for (final path in _hybridTemplates()) {
        final html = _read(path);
        expect(RegExp(r'\{\{\s*\.Token\s*\}\}').allMatches(html).length, 1,
            reason: path);
        expect(
          RegExp(r'\{\{\s*\.ConfirmationURL\s*\}\}').allMatches(html).length,
          2,
          reason: '$path: one link in Arabic, one in English',
        );
        expect(
          RegExp(r'href="\{\{ \.ConfirmationURL \}\}"').allMatches(html).length,
          2,
          reason: '$path: the link is only ever an href',
        );
        expect(RegExp(r'<a[\s>]').allMatches(html).length, 2, reason: path);
        expect(html, isNot(contains('TokenHash')), reason: path);
        expect(html, isNot(contains('.SiteURL')), reason: path);
        expect(html, contains('dir="rtl"'), reason: path);
        expect(html, contains('dir="ltr"'), reason: path);
      }
    });

    test('apart from the link, a transition template is the final one', () {
      // The only difference may be the link lines, the version marker and
      // the header comment, so stage 2 changes nothing else the user sees.
      for (final path in _hybridTemplates()) {
        final name = path.split('/').last;
        final finalLines = _read('supabase/templates/$name')
            .split(_newline)
            .where((l) => !l.contains('template-version'))
            .toSet();
        final extra = _read(path)
            .split(_newline)
            .where((l) =>
                !finalLines.contains(l) &&
                !l.contains('template-version') &&
                !l.trimLeft().startsWith('No tracking') &&
                !l.trimLeft().startsWith('STAGE 1') &&
                !l.trimLeft().startsWith('version without code entry'))
            .toList();
        expect(extra.length, 2, reason: '$path differs by more than its links');
        for (final line in extra) {
          expect(line, contains('ConfirmationURL'), reason: path);
        }
      }
    });
  });

  group('the template inventory is the one record of what exists', () {
    final inventory = jsonDecode(_read('supabase/templates/inventory.json'))
        as Map<String, dynamic>;
    final records =
        (inventory['templates'] as List).cast<Map<String, dynamic>>();

    test('every template file has exactly one record, and no record is stale',
        () {
      final files = _everyTemplateFile()..sort();
      final recorded = records.map((r) => r['file'] as String).toList()..sort();
      expect(recorded, files);
    });

    test('each file carries the version its record states', () {
      for (final record in records) {
        final html = _read('supabase/templates/${record['file']}');
        expect(html, contains('template-version: ${record['version']} '),
            reason: record['file'] as String);
      }
    });

    test('each record is complete, and nothing is claimed as deployed', () {
      const fields = [
        'supabase_template',
        'dashboard_name',
        'purpose',
        'subject',
        'subject_en',
        'subject_ar',
        'variables',
        'verification',
        'version',
        'stage',
        'previous_version',
        'rollback',
        'deployment_status',
      ];
      for (final record in records) {
        for (final field in fields) {
          expect(record[field], isNotNull,
              reason: '${record['file']} has no $field');
        }
        expect(
            RegExp(r'[\u0600-\u06FF]').hasMatch(record['subject_ar']), isTrue,
            reason: '${record['file']}: the Arabic subject is not Arabic');
        expect(record['deployment_status'], 'implemented locally; not deployed',
            reason: 'only the owner can move a template past "local"');
        for (final variable in (record['variables'] as List).cast<String>()) {
          expect(
              _read('supabase/templates/${record['file']}'), contains(variable),
              reason: '${record['file']} does not use $variable');
        }
      }
    });

    test('the active subjects in config.toml are the recorded ones', () {
      final config = _read('supabase/config.toml');
      for (final record in records.where((r) =>
          !(r['file'] as String).contains('/') &&
          r['supabase_template'] != 'password_changed_notification')) {
        final section = RegExp(
          r'^\[auth\.email\.template\.' +
              (record['supabase_template'] as String) +
              r'\]\s*\nsubject = "([^"]+)"',
          multiLine: true,
        ).firstMatch(config.replaceAll(String.fromCharCode(13), ''));
        expect(section, isNotNull, reason: record['file'] as String);
        expect(section!.group(1), record['subject'],
            reason: record['file'] as String);
      }
    });
  });
}
