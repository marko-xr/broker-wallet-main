// Source guards for the authentication email templates and the public brand
// assets. They read the files the owner will paste into Supabase and deploy
// to Cloudflare, and hold the rules that made the old setup fail: a link
// pointing at a different domain than the sender, and a logo URL that a
// single-page host answered with 200 text/html instead of 404.
import 'dart:convert';
import 'dart:io';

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

/// Everything in the folder, codes and notices alike.
List<String> _allTemplates() => Directory('supabase/templates')
    .listSync()
    .whereType<File>()
    .map((f) => f.path.replaceAll(r'\', '/'))
    .where((p) => p.endsWith('.html'))
    .toList()
  ..sort();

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
      final allowed = RegExp(
        r'https://assets\.brokerwallet\.ae/brand/[a-z0-9\-]+\.png',
      );
      for (final path in _allTemplates()) {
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
        'brand-assets/brand/broker-wallet-logo.png',
        'brand-assets/brand/broker-wallet-logo-email.png',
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
      final email = _file('brand-assets/brand/broker-wallet-logo-email.png')
          .readAsBytesSync();
      expect(email[25], 2,
          reason: 'an email client chooses its own background');
      final plain =
          _file('brand-assets/brand/broker-wallet-logo.png').readAsBytesSync();
      expect(plain[25], 6, reason: 'the general-purpose mark keeps its alpha');
    });

    test('the asset host has no single-page fallback', () {
      // A fallback is what turned a missing file into 200 text/html and hid
      // the broken logo from every monitor.
      expect(File('brand-assets/_redirects').existsSync(), isFalse);
      final index = _read('brand-assets/index.html');
      expect(index, isNot(contains('404')));
    });

    test('the headers are public-cache and nosniff', () {
      final headers = _read('brand-assets/_headers');
      expect(headers, contains('X-Content-Type-Options: nosniff'));
      expect(headers, contains('Cache-Control: public'));
      expect(headers, isNot(contains('Set-Cookie')));
    });

    test('nothing private was copied in beside the logos', () {
      final files = Directory('brand-assets')
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => f.path.replaceAll(r'\', '/').split('brand-assets/').last)
          .toList()
        ..sort();
      expect(files, [
        'README.md',
        '_headers',
        'brand/broker-wallet-logo-email.png',
        'brand/broker-wallet-logo.png',
        'index.html',
      ]);
    });
  });
}
