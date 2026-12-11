import 'package:broker_wallet/src/services/share/share_models.dart';
import 'package:broker_wallet/src/services/share/share_payload.dart';

/// The photos and videos a person chose in the media picker, kept as chosen and
/// told apart by kind.
///
/// [master] is the choice itself, in the record's own (gallery) order, each item
/// once, named by the stable identity of the item and never by its position. It
/// is never changed by sharing, and it is what is shared: photos and videos
/// together, in one share. [images] and [videos] are derived from it, each
/// keeping the relative order of [master], for the dialog's summary.
class MediaBatches {
  const MediaBatches._(this.master, this.images, this.videos);

  /// The batches of [selected], in the order given, each item once.
  factory MediaBatches.of(Iterable<ShareMediaItem> selected) {
    final master = <ShareMediaItem>[];
    final images = <ShareMediaItem>[];
    final videos = <ShareMediaItem>[];
    final seen = <String>{};
    for (final item in selected) {
      if (!seen.add(item.key)) continue;
      master.add(item);
      (item.isVideo ? videos : images).add(item);
    }
    return MediaBatches._(
      List<ShareMediaItem>.unmodifiable(master),
      List<ShareMediaItem>.unmodifiable(images),
      List<ShareMediaItem>.unmodifiable(videos),
    );
  }

  /// Everything that was chosen, as chosen.
  final List<ShareMediaItem> master;

  /// The chosen photos, in the order of [master].
  final List<ShareMediaItem> images;

  /// The chosen videos, in the order of [master].
  final List<ShareMediaItem> videos;

  bool get isEmpty => master.isEmpty;

  /// Whether both photos and videos were chosen.
  bool get isMixed => images.isNotEmpty && videos.isNotEmpty;

  /// Whether the choice holds several files, which is when it goes as one batch
  /// with no message of its own and the message is copied for the person to
  /// paste once.
  bool get hasSeveral => master.length >= SharePayload.severalFiles;
}
