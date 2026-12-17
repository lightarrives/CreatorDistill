import 'dart:convert';

import '../../core/creator_platform.dart';

/// Parses Chinese shorthand counts like "1.2万", "3.5w", "10万+", or integers.
int? parseXhsCount(dynamic raw) {
  final text =
      '$raw'.trim().replaceAll(',', '').replaceAll('+', '').toLowerCase();
  final factor = text.endsWith('万') || text.endsWith('w')
      ? 10000
      : text.endsWith('亿')
          ? 100000000
          : 1;
  final value =
      double.tryParse(factor == 1 ? text : text.substring(0, text.length - 1));
  if (value == null || value < 0 || !(value * factor).isFinite) return null;
  return (value * factor).round();
}

String xhsHttpsUrl(dynamic raw) {
  final value = '${raw ?? ''}'.trim();
  if (value.startsWith('https://')) return value;
  if (value.startsWith('http://')) return 'https://${value.substring(7)}';
  if (value.startsWith('//')) return 'https:$value';
  return '';
}

int xhsUnixSeconds(dynamic raw) {
  final value = switch (raw) {
    int v => v,
    num v => v.round(),
    String s => int.tryParse(s.trim()) ?? 0,
    _ => 0,
  };
  if (value <= 0) return 0;
  return value > 100000000000 ? value ~/ 1000 : value;
}

dynamic _unwrapRef(dynamic value) {
  var current = value;
  var guard = 0;
  while (current is Map &&
      guard++ < 4 &&
      (current.containsKey('_rawValue') || current.containsKey('_value'))) {
    current = current.containsKey('_rawValue')
        ? current['_rawValue']
        : current['_value'];
  }
  return current;
}

Map<String, dynamic> xhsAsMap(dynamic value) {
  final unwrapped = _unwrapRef(value);
  return unwrapped is Map
      ? Map<String, dynamic>.from(unwrapped)
      : const <String, dynamic>{};
}

List<dynamic> xhsAsList(dynamic value) {
  final unwrapped = _unwrapRef(value);
  return unwrapped is List ? unwrapped : const [];
}

Map<String, dynamic> xhsUnwrapNoteCard(Map<String, dynamic> raw) {
  for (final key in const ['note', 'note_card', 'noteCard']) {
    if (raw[key] case final Map card) return xhsAsMap(card);
  }
  return raw;
}

String xhsNoteId(Map<String, dynamic> raw) {
  final note = xhsUnwrapNoteCard(raw);
  return (note['note_id'] ?? note['noteId'] ?? raw['id'] ?? note['id'] ?? '')
      .toString()
      .trim();
}

/// Maps a single Xiaohongshu note card (from `user_posted` or `__INITIAL_STATE__`)
/// or full note detail (from `/explore/<id>` or `/api/sns/web/v1/feed`) into the
/// unified work schema consumed by the roundtable pipeline.
Map<String, dynamic> parseXhsNoteItem(
  Map<String, dynamic> raw, {
  required String fallbackAuthorId,
  String fallbackNoteId = '',
  String? fallbackXsecToken,
  String? fallbackXsecSource,
}) {
  final note = xhsUnwrapNoteCard(raw);
  final parsedId = xhsNoteId(raw);
  final id = parsedId.isEmpty ? fallbackNoteId : parsedId;
  String parameter(String snake, String camel, String? fallback) =>
      [raw[snake], raw[camel], note[snake], note[camel], fallback]
          .map((value) => (value?.toString() ?? '').trim())
          .firstWhere((value) => value.isNotEmpty, orElse: () => '');
  final xsecToken = parameter('xsec_token', 'xsecToken', fallbackXsecToken);
  final xsecSource = parameter('xsec_source', 'xsecSource', fallbackXsecSource);
  final user = xhsAsMap(note['user']);
  final authorId =
      '${user['user_id'] ?? user['userId'] ?? fallbackAuthorId}'.trim();
  final title =
      '${note['display_title'] ?? note['displayTitle'] ?? note['title'] ?? ''}'
          .trim();
  final desc = '${note['desc'] ?? ''}'.trim();
  final tags = xhsAsList(note['tag_list'] ?? note['tagList'])
      .map((e) => '${xhsAsMap(e)['name'] ?? ''}'.trim())
      .where((t) => t.isNotEmpty)
      .toList();
  final bodyBuffer = StringBuffer(desc);
  if (tags.isNotEmpty) {
    final tagLine = tags.map((t) => '#$t').join(' ');
    if (bodyBuffer.isNotEmpty && !desc.contains('#${tags.first}')) {
      bodyBuffer.write('\n\n$tagLine');
    } else if (bodyBuffer.isEmpty) {
      bodyBuffer.write(tagLine);
    }
  }
  final body = bodyBuffer.toString().trim();

  final rawType = '${note['type'] ?? ''}'.trim().toLowerCase();
  final images = <String>[];
  for (final item in xhsAsList(note['image_list'] ?? note['imageList'])) {
    final map = xhsAsMap(item);
    final url = xhsHttpsUrl(
      map['url_default'] ??
          map['urlDefault'] ??
          map['url_pre'] ??
          map['urlPre'] ??
          map['url'],
    );
    if (url.isNotEmpty && !images.contains(url)) {
      images.add(url);
    }
  }
  final coverMap = xhsAsMap(note['cover']);
  final coverCandidate = xhsHttpsUrl(
    coverMap['url_default'] ??
        coverMap['urlDefault'] ??
        coverMap['url_pre'] ??
        coverMap['urlPre'] ??
        coverMap['url'],
  );
  final cover = coverCandidate.isNotEmpty
      ? coverCandidate
      : (images.isNotEmpty ? images.first : '');

  String videoUrl = '';
  String subtitleUrl = '';
  final video = xhsAsMap(note['video']);
  final media = xhsAsMap(video['media']);
  final stream = xhsAsMap(media['stream']);
  // Collect all stream entries across all codec keys (e.g. EF4, EF5, h264, h265, av1).
  // Prefer muxed MP4 with audio (format == 'mp4' and audioChannels > 0) over video-only fmp4/m4s.
  final candidates = <({String url, int score})>[];
  for (final rawList in stream.values) {
    for (final entry in xhsAsList(rawList)) {
      final m = xhsAsMap(entry);
      final format = '${m['format'] ?? ''}'.trim().toLowerCase();
      final audioChannels = (m['audioChannels'] as num?)?.toInt() ??
          (m['audio_channels'] as num?)?.toInt() ??
          0;
      final audioCodec =
          '${m['audioCodec'] ?? m['audio_codec'] ?? ''}'.trim().toLowerCase();
      final urls = <String>[
        xhsHttpsUrl(m['master_url'] ?? m['masterUrl']),
        for (final backup in xhsAsList(m['backup_urls'] ?? m['backupUrls']))
          xhsHttpsUrl(backup),
      ].where((u) => u.isNotEmpty).toList();
      if (urls.isEmpty) continue;
      final isMp4 =
          format == 'mp4' || urls.first.toLowerCase().contains('.mp4');
      final hasAudio = audioChannels > 0 || audioCodec.isNotEmpty;
      final score = (isMp4 ? 4 : 0) + (hasAudio ? 2 : 0);
      candidates.add((url: urls.first, score: score));
    }
  }
  if (candidates.isNotEmpty) {
    candidates.sort((a, b) => b.score.compareTo(a.score));
    videoUrl = candidates.first.url;
  }
  if (video['mediaV2'] case final String mediaV2Raw
      when mediaV2Raw.isNotEmpty) {
    try {
      final mv2 = xhsAsMap(jsonDecode(mediaV2Raw));
      final subs = xhsAsMap(xhsAsMap(mv2['video'])['subtitles']);
      for (final lang in ['zh-CN', 'zh', ...subs.keys]) {
        final list = xhsAsList(subs[lang]);
        if (list.isEmpty) continue;
        final u = xhsHttpsUrl(xhsAsMap(list.first)['url']);
        if (u.isNotEmpty) {
          subtitleUrl = u;
          break;
        }
      }
    } catch (_) {}
  }
  if (videoUrl.isEmpty) {
    final consumer = xhsAsMap(video['consumer']);
    final originKey =
        '${consumer['origin_video_key'] ?? consumer['originVideoKey'] ?? ''}'
            .trim();
    if (originKey.isNotEmpty) {
      videoUrl = 'https://sns-video-bd.xhscdn.com/$originKey';
    }
  }

  final isVideo = rawType == 'video' || videoUrl.isNotEmpty;
  final interact = xhsAsMap(note['interact_info'] ?? note['interactInfo']);
  final publishedAt = xhsUnixSeconds(
    note['time'] ?? note['last_update_time'] ?? note['lastUpdateTime'],
  );
  final pinned = interact['sticky'] == true ||
      note['sticky'] == true ||
      raw['sticky'] == true;
  final sourceUrl = CreatorPlatformSpec.workSourceUrl(
    channel: CreatorPlatform.xiaohongshu.id,
    sourceWorkId: id,
    isImageOrArticle: !isVideo,
    xsecToken: xsecToken,
    xsecSource: xsecSource,
  );

  return <String, dynamic>{
    'id': id,
    'author_id': authorId,
    'title': title.isNotEmpty ? title : (body.split('\n').first),
    'body': body,
    'type': isVideo ? 'video' : 'images',
    'published_at': publishedAt,
    'cover': cover,
    'images': isVideo ? const <String>[] : images,
    if (isVideo && videoUrl.isNotEmpty) 'media_url': videoUrl,
    'subtitle_url': subtitleUrl,
    'source_url': sourceUrl,
    if (xsecToken.isNotEmpty) 'xsec_token': xsecToken,
    if (xsecSource.isNotEmpty) 'xsec_source': xsecSource,
    'likes': parseXhsCount(interact['liked_count'] ?? interact['likedCount']),
    'comments':
        parseXhsCount(interact['comment_count'] ?? interact['commentCount']),
    'collects': parseXhsCount(
        interact['collected_count'] ?? interact['collectedCount']),
    'shares': parseXhsCount(interact['share_count'] ?? interact['shareCount']),
    'pinned': pinned,
  };
}

/// Parses author profile & initial notes from `window.__INITIAL_STATE__`
/// plus optional intercepted `/api/sns/web/v1/user_posted` response.
Map<String, dynamic> parseXhsProfileSnapshot(
  Map<String, dynamic> initialState, {
  required String authorId,
  Map<String, dynamic>? capturedUserPosted,
}) {
  final userSection = xhsAsMap(initialState['user']);
  final userPageData = xhsAsMap(userSection['userPageData']);
  final basic = xhsAsMap(userPageData['basicInfo']);
  final interactions = xhsAsList(userPageData['interactions']);
  var followers = 0;
  for (final item in interactions) {
    final m = xhsAsMap(item);
    final type = '${m['type'] ?? ''}'.toLowerCase();
    final name = '${m['name'] ?? ''}';
    if (type == 'fans' || name.contains('粉丝')) {
      followers = parseXhsCount(m['count']) ?? 0;
      break;
    }
  }
  final rawGender = basic['gender'];
  final gender = rawGender == 0
      ? 'male'
      : rawGender == 1
          ? 'female'
          : '';
  final avatar = xhsHttpsUrl(basic['imageb'] ?? basic['images']);

  final posts = <Map<String, dynamic>>[];
  final seen = <String>{};
  String? nextCursor;

  if (capturedUserPosted != null) {
    final page = parseXhsUserPostedPayload(capturedUserPosted, authorId);
    for (final post in (page['posts'] as List).cast<Map<String, dynamic>>()) {
      final id = post['id'] as String;
      if (id.isNotEmpty && seen.add(id)) posts.add(post);
    }
    nextCursor = page['next_cursor'] as String?;
  }

  // Fallback/merge from __INITIAL_STATE__.user.notes (usually nested [[...]])
  final rawNotes = xhsAsList(userSection['notes']);
  final flatNotes = <dynamic>[];
  for (final entry in rawNotes) {
    if (entry is List) {
      flatNotes.addAll(entry);
    } else if (entry is Map) {
      flatNotes.add(entry);
    }
  }
  for (final item in flatNotes) {
    if (item is! Map) continue;
    final mapped = parseXhsNoteItem(
      Map<String, dynamic>.from(item),
      fallbackAuthorId: authorId,
    );
    final id = mapped['id'] as String;
    if (id.isNotEmpty && seen.add(id)) posts.add(mapped);
  }

  if (capturedUserPosted == null && posts.length >= 20) {
    nextCursor = 'scroll:1';
  }

  return <String, dynamic>{
    'channel': CreatorPlatform.xiaohongshu.id,
    'author': <String, dynamic>{
      'id': authorId,
      'name': '${basic['nickname'] ?? ''}'.trim(),
      'bio': '${basic['desc'] ?? ''}'.trim(),
      'avatar': avatar,
      'gender': gender,
      'followers': followers,
      'works': posts.length,
    },
    'posts': posts,
    'next_cursor': nextCursor,
  };
}

/// Parses one `/api/sns/web/v1/user_posted` response payload.
Map<String, dynamic> parseXhsUserPostedPayload(
  Map<String, dynamic> payload,
  String authorId,
) {
  final data = payload['data'] is Map ? xhsAsMap(payload['data']) : payload;
  final notes = xhsAsList(data['notes']);
  final posts = <Map<String, dynamic>>[];
  for (final item in notes) {
    if (item is! Map) continue;
    final mapped = parseXhsNoteItem(
      Map<String, dynamic>.from(item),
      fallbackAuthorId: authorId,
    );
    if ((mapped['id'] as String).isNotEmpty) {
      posts.add(mapped);
    }
  }
  final hasMore = data['has_more'] == true || data['hasMore'] == true;
  final cursor = '${data['cursor'] ?? ''}'.trim();
  return <String, dynamic>{
    'channel': CreatorPlatform.xiaohongshu.id,
    'author': <String, dynamic>{'id': authorId, 'profile_complete': false},
    'posts': posts,
    'next_cursor': hasMore && cursor.isNotEmpty ? cursor : null,
  };
}

/// Parses `/api/sns/web/v2/comment/page` response payload.
Map<String, dynamic> parseXhsCommentsPayload(Map<String, dynamic> payload) {
  final data = payload['data'] is Map ? xhsAsMap(payload['data']) : payload;
  final rawComments = xhsAsList(data['comments']);
  final comments = <Map<String, dynamic>>[];
  for (final item in rawComments) {
    final m = xhsAsMap(item);
    final text = '${m['content'] ?? ''}'.trim();
    if (text.isEmpty) continue;
    final user = xhsAsMap(m['user_info'] ?? m['userInfo']);
    comments.add(<String, dynamic>{
      'id': '${m['id'] ?? ''}',
      'author': '${user['nickname'] ?? ''}'.trim(),
      'text': text,
      'likes': parseXhsCount(m['like_count'] ?? m['likeCount']),
      'created_at': xhsUnixSeconds(m['create_time'] ?? m['createTime']),
    });
  }
  final hasMore = data['has_more'] == true || data['hasMore'] == true;
  final cursor = '${data['cursor'] ?? ''}'.trim();
  return <String, dynamic>{
    'items': comments,
    'next_cursor': hasMore && cursor.isNotEmpty ? cursor : null,
  };
}
