// The photos and videos a form chose but has not saved, as a draft keeps them.

import 'dart:io';

import 'package:broker_wallet/src/services/offer_media_policy.dart';

List<Map<String, Object?>> encodeMediaDrafts(
  Iterable<OfferMediaDraft> drafts,
) =>
    [
      for (final draft in drafts)
        {
          'id': draft.mediaObjectId,
          'path': draft.path,
          'kind': draft.kind.name,
          'type': draft.contentType,
          'bytes': draft.byteLength,
          'poster': draft.posterPath,
          'name': draft.displayName,
          'duration': draft.durationMs,
        },
    ];

/// The kept files that can be put back, and whether that is all of them. Ids in
/// [skip] are already in the form or in the upload queue.
({List<OfferMediaDraft> drafts, bool complete}) decodeMediaDrafts(
  Object? json, {
  required Set<String> skip,
}) {
  final drafts = <OfferMediaDraft>[];
  var complete = true;
  for (final item in json is List ? json : const <Object?>[]) {
    if (item is! Map) continue;
    final id = item['id'];
    final path = item['path'];
    final type = item['type'];
    final bytes = item['bytes'];
    final kind = OfferMediaKind.values.asNameMap()[item['kind']];
    if (id is! String ||
        path is! String ||
        type is! String ||
        bytes is! int ||
        kind == null) {
      continue;
    }
    if (skip.contains(id)) continue;
    if (!File(path).existsSync()) {
      complete = false;
      continue;
    }
    final poster = item['poster'];
    drafts.add(OfferMediaDraft(
      mediaObjectId: id,
      path: path,
      kind: kind,
      contentType: type,
      byteLength: bytes,
      posterPath: poster is String && File(poster).existsSync() ? poster : null,
      displayName: item['name'] as String?,
      durationMs: item['duration'] as int?,
    ));
  }
  return (drafts: drafts, complete: complete);
}

/// The strings of a kept JSON list.
List<String> keptIds(Object? json) =>
    json is List ? [...json.whereType<String>()] : const <String>[];
