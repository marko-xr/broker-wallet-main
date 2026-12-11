// The master selection and what is derived from it.
//
// Pure logic, no phone. A person chooses photos and videos once, in the media
// picker; that choice is the master selection, sharing never changes it, and it
// is shared as it is: photos and videos together, in one share. The photos and
// the videos are also told apart, each keeping the relative order of the master,
// for the dialog's summary only.

import 'package:flutter_test/flutter_test.dart';

import 'package:broker_wallet/src/services/offer_media_cache_identity.dart';
import 'package:broker_wallet/src/services/share/share_media_batches.dart';
import 'package:broker_wallet/src/services/share/share_models.dart';

import 'share_fixtures.dart';

List<ShareMediaItem> _items(List<OfferMediaRef> refs) => mediaItems(refs);

List<String> _keys(Iterable<ShareMediaItem> items) =>
    <String>[for (final item in items) item.key];

void main() {
  group('the master selection', () {
    test('is kept as chosen: its order, each item once, named by identity', () {
      final photoA = mediaRef('photo-a');
      final batches = MediaBatches.of(_items(<OfferMediaRef>[
        photoA,
        mediaRef('video-x', video: true),
        mediaRef('photo-b'),
        mediaRef('video-y', video: true),
        // The same photo again, even under a different signed link.
        mediaRef('photo-a', signedUrl: 'https://store.example/a?sig=2'),
      ]));

      expect(_keys(batches.master),
          <String>['photo-a', 'video-x', 'photo-b', 'video-y']);
      expect(batches.isEmpty, isFalse);
    });

    test('is never changed by telling photos and videos apart', () {
      final master = _items(<OfferMediaRef>[
        mediaRef('photo-a'),
        mediaRef('video-x', video: true),
        mediaRef('photo-b'),
        mediaRef('video-y', video: true),
      ]);
      final batches = MediaBatches.of(master);

      expect(_keys(batches.images), <String>['photo-a', 'photo-b']);
      expect(_keys(batches.videos), <String>['video-x', 'video-y']);
      expect(_keys(batches.master), _keys(master));
      expect(() => batches.master.add(master.first), throwsUnsupportedError,
          reason: 'the master selection cannot be edited from outside');
      expect(() => batches.images.clear(), throwsUnsupportedError);
      expect(() => batches.videos.clear(), throwsUnsupportedError);
    });
  });

  group('what is derived', () {
    test('a mixed choice gives its photos and its videos in relative order',
        () {
      final batches = MediaBatches.of(_items(<OfferMediaRef>[
        mediaRef('photo-a'),
        mediaRef('video-x', video: true),
        mediaRef('photo-b'),
        mediaRef('video-y', video: true),
      ]));

      expect(batches.isMixed, isTrue);
      expect(_keys(batches.images), <String>['photo-a', 'photo-b']);
      expect(_keys(batches.videos), <String>['video-x', 'video-y']);
    });

    test('a choice of one family is not mixed; nothing is empty', () {
      expect(
          MediaBatches.of(_items(<OfferMediaRef>[
            mediaRef('photo-a'),
            mediaRef('photo-b'),
          ])).isMixed,
          isFalse);
      final none = MediaBatches.of(const <ShareMediaItem>[]);
      expect(none.isEmpty, isTrue);
      expect(none.isMixed, isFalse);
      expect(none.hasSeveral, isFalse);
    });

    test('a choice holds several files from two on, whatever their kinds', () {
      expect(
          MediaBatches.of(_items(<OfferMediaRef>[
            mediaRef('photo-a'),
          ])).hasSeveral,
          isFalse,
          reason: 'one file carries its own message');
      expect(
          MediaBatches.of(_items(<OfferMediaRef>[
            mediaRef('photo-a'),
            mediaRef('video-x', video: true),
          ])).hasSeveral,
          isTrue,
          reason: 'one photo and one video go together, as one batch');
      expect(
          MediaBatches.of(_items(<OfferMediaRef>[
            mediaRef('video-x', video: true),
            mediaRef('video-y', video: true),
          ])).hasSeveral,
          isTrue);
    });
  });
}
