import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:server_core/server_core.dart';

import '../plex_item_mapper.dart';
import 'plex_apis.dart';
import 'plex_iptv.dart';
import 'plex_live_tv_api.dart';

const _plexNames = {
  'ts': 'mpegts',
  'm2ts': 'mpegts',
  'm4v': 'mp4',
  'm4a': 'mp4',
  'm4b': 'mp4',
  'ogm': 'ogg',
  'ogv': 'ogg',
  'oga': 'ogg',
  'wmv': 'asf',
  'wma': 'asf',
  'vob': 'mpeg',
  'dts': 'dca',
  'mpeg': 'mpeg1video',
};
const _anyContainer = 'mkv,mp4,mov,avi,mpegts,webm,asf,ogg,mpeg';
const _anyMusicContainer = 'mp3,flac,mp4,ogg,wav,aac';
const _anyVideoCodec = 'h264,hevc,mpeg1video,mpeg2video,mpeg4,vc1,vp8,vp9,av1';
const _anyAudioCodec = 'aac,ac3,eac3,mp3,dca,truehd,flac,opus,vorbis,pcm';
const _plexBounds = {
  'Width': 'video.width',
  'Height': 'video.height',
  'VideoLevel': 'video.level',
  'VideoBitDepth': 'video.bitDepth',
};

/// A device profile condition as a Plex limitation, or null for one Plex has
/// no way to say. Plex ignores notMatch, so a NotEquals is left out.
String? _plexLimitation(Map condition) {
  final value = condition['Value'];
  return switch ((condition['Condition'], condition['Property'])) {
    ('LessThanEqual', final String property)
        when _plexBounds[property] != null =>
      'type=upperBound&name=${_plexBounds[property]}&value=$value',
    ('Equals' || 'EqualsAny', 'VideoProfile') =>
      'type=match&name=video.profile&list=$value',
    _ => null,
  };
}

/// The app's Jellyfin device profile in Plex's client profile terms, so Plex
/// makes the direct play and transcode calls Jellyfin would. Plex reads a
/// missing codec list as none, where Jellyfin reads it as any.
String plexClientProfile(Map<String, dynamic>? profile) {
  String names(Object? list, String any) {
    final mapped = {
      for (final name in '${list ?? ''}'.split(','))
        if (name.trim().isNotEmpty) _plexNames[name.trim()] ?? name.trim(),
    };
    return mapped.isEmpty ? any : mapped.join(',');
  }

  Map? hls(String type) =>
      (profile?['TranscodingProfiles'] as List? ?? const [])
          .whereType<Map>()
          .where(
            (p) =>
                p['Type'] == type &&
                p['Protocol'] == 'hls' &&
                p['Container'] == 'ts',
          )
          .firstOrNull;
  final videoHls = hls('Video');
  return [
    // The player switches audio tracks itself, so a file whose chosen track
    // isn't the first can still direct play.
    'add-settings(DirectPlayStreamSelection=true)',
    for (final p in profile?['DirectPlayProfiles'] as List? ?? const [])
      if (p is Map && p['Type'] == 'Video')
        'add-direct-play-profile(type=videoProfile'
            '&container=${names(p['Container'], _anyContainer)}'
            '&videoCodec=${names(p['VideoCodec'], _anyVideoCodec)}'
            '&audioCodec=${names(p['AudioCodec'], _anyAudioCodec)})'
      else if (p is Map && p['Type'] == 'Audio')
        'add-direct-play-profile(type=musicProfile'
            '&container=${names(p['Container'], _anyMusicContainer)}'
            '&audioCodec=${names(p['AudioCodec'], _anyAudioCodec)})',
    // The decoder's limits, like its largest size or a missing Main 10, so
    // Plex doesn't direct play what the device can't decode. A limit that
    // only holds for some streams of a codec is skipped, since a Plex
    // limitation can't be narrowed that way.
    for (final p in profile?['CodecProfiles'] as List? ?? const [])
      if (p is Map &&
          p['Type'] == 'Video' &&
          (p['ApplyConditions'] as List? ?? const []).isEmpty)
        for (final codec in names(p['Codec'], '*').split(','))
          for (final condition in p['Conditions'] as List? ?? const [])
            if (condition is Map)
              if (_plexLimitation(condition) case final limit?)
                'add-limitation(scope=videoCodec&scopeName=$codec&$limit'
                    '${condition['IsRequired'] == true ? '&isRequired=true' : ''})',
    'add-transcode-target(type=videoProfile&context=streaming&protocol=hls'
        '&container=mpegts'
        '&videoCodec=${names(videoHls?['VideoCodec'], 'h264')}'
        '&audioCodec=${names(videoHls?['AudioCodec'], 'aac')})',
    'add-transcode-target(type=musicProfile&context=streaming&protocol=hls'
        '&container=mpegts'
        '&audioCodec=${names(hls('Audio')?['AudioCodec'], 'aac')})',
  ].join('+');
}

/// Lenny: gets a film or episode's link ready before OK is pressed, so play
/// starts sooner. Set by the Plex client; null for other servers.
Future<void> Function(String itemId)? plexPrewarm;

class PlexPlaybackApi implements PlaybackApi {
  final Dio _dio;
  final Map<String, String> _identity;
  final PlexIptv? _iptv;

  PlexPlaybackApi(this._dio, this._identity, {PlexIptv? iptv}) : _iptv = iptv {
    plexPrewarm = prewarm;
    plexLiveRecordUrl = (channelId) {
      final channel = plexChannelOf(channelId);
      if (channel == null || channel.source != plexCloudSource) return null;
      return '$plexCloudEpg/library/parts/${channel.channel}.m3u8'
          '?${_query({'includeAllStreams': '1', ..._identity})}';
    };
  }

  static final _random = Random.secure();

  static String _newSession() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  /// The tuned session each live play session watches, which its timeline
  /// reports have to name to keep the tuner.
  final _live = <String, ({Object? ratingKey, String key})>{};

  /// Plex doesn't know a tuner stream's bitrate, so any cap makes it convert
  /// the video. Broadcast HD tops out at 19.4 Mbps, so only a cap below that
  /// is sent.
  static const _broadcastBitrate = 20000000;

  /// A free channel plays plex.tv's own stream. A DVR channel is tuned
  /// first, which can take a while as the tuner starts, and then plays
  /// through the transcoder like any other stream.
  Future<Map<String, dynamic>> _livePlaybackInfo(
    String itemId,
    ({String source, String channel}) channel,
    Map<String, dynamic> request,
  ) async {
    // Moonfin Plus keeps the channels last watched for its home row.
    if (_iptv?.store case final store?) {
      unawaited(
        plexIptvRememberWatched(store, itemId).catchError((Object _) {}),
      );
    }
    Map<String, dynamic> source(String url) => {
      'Id': itemId,
      'SupportsDirectPlay': false,
      'SupportsTranscoding': true,
      'TranscodingUrl': url,
      'Container': 'ts',
      'MediaStreams': const <Map<String, dynamic>>[],
    };
    // A playlist channel plays its own stream address, straight from the
    // channel's server.
    if (channel.source == plexIptvSource) {
      final stream = await _iptv?.channel(channel.channel);
      if (stream == null) {
        throw StateError("The playlist channel $itemId isn't there any more");
      }
      // Lenny: played through the TV's own pause buffer when it's on, so
      // live TV can be paused and rewound. Falls back to the stream itself.
      var url = stream.url;
      final rewrite = PlexIptv.liveUrlRewriter;
      if (rewrite != null) {
        try {
          url = await rewrite(stream.url);
        } catch (_) {}
      }
      return {
        'MediaSources': [source(url)],
      };
    }
    if (channel.source == plexCloudSource) {
      return {
        'MediaSources': [
          source(
            '$plexCloudEpg/library/parts/${channel.channel}.m3u8'
            '?${_query({'includeAllStreams': '1', ..._identity})}',
          ),
        ],
      };
    }

    final session = _newSession();
    final tune = await _dio.post<Map<String, dynamic>>(
      '/livetv/dvrs/${channel.source}/channels/'
      '${Uri.encodeComponent(channel.channel)}/tune',
      queryParameters: {'X-Plex-Session-Identifier': session},
      options: Options(receiveTimeout: const Duration(minutes: 5)),
    );
    final container = tune.data?['MediaContainer'] as Map?;
    final grab = _first(
      _first(container?['MediaSubscription'])?['MediaGrabOperation'],
    );
    final metadata = grab?['Metadata'] as Map?;
    final path = metadata?['key'];
    if (path is! String) {
      throw StateError(
        container?['message'] as String? ?? "Plex couldn't tune $itemId",
      );
    }
    final params = {
      ..._identity,
      'path': path,
      'hasMDE': '1',
      'mediaIndex': '0',
      'partIndex': '0',
      'protocol': 'hls',
      'fastSeek': '1',
      'directPlay': '0',
      'directStream': '1',
      'directStreamAudio': '1',
      'X-Plex-Incomplete-Segments': '1',
      if (request['MaxStreamingBitrate'] case final int bitrate
          when bitrate < _broadcastBitrate)
        'maxVideoBitrate': '${bitrate ~/ 1000}',
      'session': session,
      'X-Plex-Session-Identifier': session,
      'X-Plex-Platform': 'Generic',
      'X-Plex-Client-Profile-Extra': plexClientProfile(
        request['DeviceProfile'] as Map<String, dynamic>?,
      ),
    };
    // Plex refuses a start whose session has no decision of its own.
    await _dio.get<dynamic>(
      '/video/:/transcode/universal/decision?${_query(params)}',
    );
    _live[session] = (ratingKey: metadata?['ratingKey'], key: path);
    return {
      'PlaySessionId': session,
      'MediaSources': [
        source('/video/:/transcode/universal/start.m3u8?${_query(params)}'),
      ],
    };
  }

  /// Plex keeps one resume point for a movie split over several files, so a
  /// file's progress goes out as time into the whole movie. These say where
  /// each playing file sits, by play session.
  final _spans = <String, ({String key, int offset, int total})>{};

  // ---- Lenny: faster start ----
  //
  // Starting play asks Plex for the item's files and then for its decision
  // on how to play them. Both answers are kept for a few minutes, and are
  // fetched ahead when a film or episode's page opens, so pressing Play only
  // waits for what's left.

  static const _keepFor = Duration(minutes: 3);
  final _ahead = <String, (DateTime, Future<Map<String, dynamic>>)>{};

  /// The last play's settings (device profile, bitrate), so a fetch ahead
  /// asks Plex the same question the real start will.
  Map<String, dynamic>? _lastRequest;

  Future<Map<String, dynamic>> _kept(String path) {
    final now = DateTime.now();
    _ahead.removeWhere((_, v) => now.difference(v.$1) > _keepFor);
    final hit = _ahead[path];
    if (hit != null) return hit.$2;
    final fetch = plexContainer(_dio, path);
    _ahead[path] = (now, fetch);
    // A failed fetch isn't kept.
    fetch.catchError((Object _) {
      _ahead.remove(path);
      return const <String, dynamic>{};
    });
    return fetch;
  }

  void _forget(String key) =>
      _ahead.removeWhere((path, _) => path.contains('/library/metadata/$key'));

  /// Fetches ahead what pressing Play on [itemId] will need.
  Future<void> prewarm(String itemId) async {
    if (plexChannelOf(itemId) != null) return;
    final key = plexPartOf(itemId)?.$1 ?? itemId;
    try {
      final last = _lastRequest;
      if (last == null) {
        await _kept('/library/metadata/$key');
      } else {
        await getPlaybackInfo(itemId, requestBody: last, prewarming: true);
      }
    } catch (_) {}
  }

  /// Answers in Jellyfin's PlaybackInfo shape from Plex's own transcode
  /// decision, with the original file as Path for direct play.
  @override
  Future<Map<String, dynamic>> getPlaybackInfo(
    String itemId, {
    Map<String, dynamic>? requestBody,
    String? userId,
    int? startTimeTicks,
    bool waitForMediaProbe = false,
    bool prewarming = false,
  }) async {
    final request = requestBody ?? const <String, dynamic>{};
    if (plexChannelOf(itemId) case final channel?) {
      return _livePlaybackInfo(itemId, channel, request);
    }
    if (!prewarming && request['DeviceProfile'] != null) {
      _lastRequest = {
        for (final e in request.entries)
          if (!const {
            'AudioStreamIndex',
            'SubtitleStreamIndex',
            'MediaSourceId',
            'StartTimeTicks',
            'ItemId',
          }.contains(e.key))
            e.key: e.value,
      };
    }
    // A part id names its own file. Anything else plays the first file of
    // the version its source id names.
    final target = plexPartOf(itemId);
    final key = target?.$1 ?? itemId;
    final container = await _kept('/library/metadata/$key');
    final item = _first(container['Metadata']);
    final medias = (item?['Media'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (item == null || medias.isEmpty) {
      throw StateError('Plex item $itemId has no media');
    }
    // Lenny: with no version named, the best one plays, not Plex's first.
    final sourceId = '${request['MediaSourceId'] ?? key}';
    final mediaIndex = min(
      target?.$2 ??
          (sourceId.contains('-')
              ? plexSourceOf(sourceId).$2
              : plexBestMediaIndex(medias)),
      medias.length - 1,
    );
    final media = medias[mediaIndex];
    final parts = (media['Part'] as List)
        .whereType<Map<String, dynamic>>()
        .toList();
    final partIndex = target?.$3 ?? 0;
    final part = parts[partIndex];
    // Closed captions stay out here too, as they do in the item's streams.
    final streams = (part['Stream'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((s) => s['embeddedInVideo'] == null)
        .toList();

    // The app picks tracks by the Index the mapper gave them, while Plex
    // selects them by its own stream ids.
    Map<String, dynamic>? byIndex(Object? index) =>
        streams.where((s) => (s['index'] ?? s['id']) == index).firstOrNull;
    Map<String, dynamic>? selected(int streamType) => streams
        .where((s) => s['streamType'] == streamType && s['selected'] == true)
        .firstOrNull;
    final audioIndex = request['AudioStreamIndex'] as int?;
    final subtitleIndex = request['SubtitleStreamIndex'] as int?;
    if (audioIndex != null || subtitleIndex != null) {
      // The kept answers name the old tracks.
      _forget(key);
      await _dio.put<dynamic>(
        '/library/parts/${part['id']}',
        queryParameters: {
          if (byIndex(audioIndex) case final audio?)
            'audioStreamID': audio['id'],
          if (subtitleIndex != null)
            'subtitleStreamID': byIndex(subtitleIndex)?['id'] ?? 0,
          'allParts': 1,
        },
      );
    }
    final audio = byIndex(audioIndex) ?? selected(2);
    final subtitle = subtitleIndex == null
        ? selected(3)
        : (subtitleIndex < 0 ? null : byIndex(subtitleIndex));
    final shownSubtitle = subtitle == null
        ? -1
        : subtitle['index'] ?? subtitle['id'];

    final session = _newSession();
    if (parts.length > 1 && !prewarming) {
      _spans[session] = (
        key: key,
        offset: parts
            .take(partIndex)
            .fold(0, (sum, p) => sum + (p['duration'] as int? ?? 0)),
        total: media['duration'] as int? ?? 0,
      );
    }
    // Burning an embedded subtitle in rules out a direct play, so only the
    // transcode asks for it. Plex can't decode a track it lists as codec none
    // (WebVTT), and burning one kills its transcoder, so a transcode leaves
    // it out. A sidecar file reaches the player on its own.
    final burnSubtitle =
        subtitle != null &&
        subtitle['key'] == null &&
        subtitle['codec'] != 'none';
    final directStream = request['EnableDirectStream'] == false ? '0' : '1';
    final params = {
      ..._identity,
      'path': '/library/metadata/$key',
      'mediaIndex': '$mediaIndex',
      'partIndex': '$partIndex',
      'protocol': 'hls',
      'fastSeek': '1',
      'directPlay': request['EnableDirectPlay'] == false ? '0' : '1',
      'directStream': directStream,
      'directStreamAudio': directStream,
      if (request['MaxStreamingBitrate'] case final int bitrate)
        'maxVideoBitrate': '${bitrate ~/ 1000}',
      'subtitles': 'none',
      'X-Plex-Platform': 'Generic',
      'X-Plex-Client-Profile-Extra': plexClientProfile(
        request['DeviceProfile'] as Map<String, dynamic>?,
      ),
    };
    // Plex turns down an HLS start for a track on the video transcoder.
    final transcoder = item['type'] == 'track'
        ? '/music/:/transcode/universal'
        : '/video/:/transcode/universal';
    Future<({bool directPlay, String? why})> decide(
      Map<String, String> query,
    ) async {
      final path = '$transcoder/decision?${_query(query)}';
      // Lenny: the first decision has no session, so the same question
      // gets the same answer and can be kept from a fetch ahead.
      final decision = query.containsKey('session')
          ? await plexContainer(_dio, path)
          : await _kept(path);
      final decided = _first(
        _first(_first(decision['Metadata'])?['Media'])?['Part'],
      )?['decision'];
      if (decided != 'directplay' && decided != 'transcode') {
        throw StateError(
          decision['generalDecisionText'] as String? ??
              "Plex can't play item $itemId",
        );
      }
      return (
        directPlay: decided == 'directplay',
        why: decision['directPlayDecisionText'] as String?,
      );
    }

    // The first decision goes without a session or a burn, because Plex keeps
    // a session's first answer and a burn would rule out direct play. It's
    // also the one whose reason counts, since the start always turns direct
    // play off.
    final (:directPlay, :why) = await decide(params);
    if (prewarming) {
      return const {'MediaSources': <Object>[]};
    }
    final start = {
      ...params,
      'directPlay': '0',
      if (burnSubtitle) 'subtitles': 'burn',
      'session': session,
      'X-Plex-Session-Identifier': session,
    };
    // Plex can refuse a start whose session has no decision of its own.
    if (!directPlay) await decide(start);

    final source =
        (target == null
                // Lenny: sources are listed best first, so find this
                // version by its id rather than its place.
                ? ((plexItemToJellyfin(item)['MediaSources'] as List)
                          .whereType<Map>()
                          .where((m) => '${m['Id']}'.endsWith('-$mediaIndex'))
                          .firstOrNull ??
                      (plexItemToJellyfin(item)['MediaSources'] as List)[0])
                : plexPartItem(item, mediaIndex, partIndex)['MediaSources'][0])
            as Map<String, dynamic>;
    return {
      'PlaySessionId': session,
      'MediaSources': [
        {
          ...source,
          'Path': part['key'],
          'SupportsDirectPlay': directPlay,
          'SupportsTranscoding': !directPlay,
          if (!directPlay) ...{
            'TranscodingUrl': '$transcoder/start.m3u8?${_query(start)}',
            'TranscodeReasons': [?why],
          },
          'DefaultAudioStreamIndex': audio?['index'] ?? audio?['id'],
          'DefaultSubtitleStreamIndex': shownSubtitle,
          if (!directPlay && burnSubtitle)
            'MediaStreams': [
              for (final stream in source['MediaStreams'] as List)
                stream['Type'] == 'Subtitle' && stream['Index'] == shownSubtitle
                    ? {
                        ...stream as Map<String, dynamic>,
                        'DeliveryMethod': 'Encode',
                      }
                    : stream,
            ],
        },
      ],
    };
  }

  /// Plex reads a + in the profile as the break between two directives, so a
  /// space has to go as %20, where Dio and Uri would send it as +.
  static String _query(Map<String, String> query) => [
    for (final MapEntry(:key, :value) in query.entries)
      '${Uri.encodeComponent(key)}=${Uri.encodeComponent(value)}',
  ].join('&');

  static Map<String, dynamic>? _first(Object? list) =>
      list is List && list.isNotEmpty && list.first is Map<String, dynamic>
      ? list.first as Map<String, dynamic>
      : null;

  /// Plex keeps resume points and watched state through its timeline, which
  /// ignores a report that has no runtime.
  Future<void> _timeline(Map<String, dynamic> info, String state) {
    final session = info['PlaySessionId'];
    final live = state == 'stopped' ? _live.remove(session) : _live[session];
    if (live != null) {
      return _dio.get<dynamic>(
        '/:/timeline',
        queryParameters: {
          'ratingKey': live.ratingKey,
          'key': live.key,
          'state': state,
          'hasMDE': 1,
          'time': (info['PositionTicks'] as int? ?? 0) ~/ 10000,
          'X-Plex-Session-Identifier': session,
        },
      );
    }
    // A free channel has nothing on the server to report to.
    if (plexChannelOf('${info['ItemId']}') != null) return Future.value();
    final span = state == 'stopped' ? _spans.remove(session) : _spans[session];
    final key = span?.key ?? info['ItemId'];
    final runTime = info['RunTimeTicks'] as int?;
    final duration = span?.total ?? (runTime == null ? null : runTime ~/ 10000);
    final time =
        (span?.offset ?? 0) + (info['PositionTicks'] as int? ?? 0) ~/ 10000;
    return _dio.get<dynamic>(
      '/:/timeline',
      queryParameters: {
        'ratingKey': key,
        'key': '/library/metadata/$key',
        'state': state,
        // Plex turns down a report past the end, and the last report of a
        // file often runs a frame over, which would leave the session open.
        'time': duration == null ? time : min(time, duration),
        'duration': ?duration,
        if (session is String) 'X-Plex-Session-Identifier': session,
      },
    );
  }

  @override
  Future<void> reportPlaybackStart(Map<String, dynamic> info) =>
      _timeline(info, 'playing');

  @override
  Future<void> reportPlaybackProgress(Map<String, dynamic> info) =>
      _timeline(info, info['IsPaused'] == true ? 'paused' : 'playing');

  @override
  Future<void> reportPlaybackStopped(Map<String, dynamic> info) {
    // A stop without a play session, like progress saved offline, stays a
    // resume point on Plex even at the very end, so one past 90% is marked
    // watched instead.
    final runTime = info['RunTimeTicks'] as int? ?? 0;
    final position = info['PositionTicks'] as int? ?? 0;
    if (info['PlaySessionId'] == null &&
        runTime > 0 &&
        position >= runTime * 0.9) {
      return _dio.get<dynamic>(
        '/:/scrobble',
        queryParameters: {
          'key': info['ItemId'],
          'identifier': 'com.plexapp.plugins.library',
        },
      );
    }
    return _timeline(info, 'stopped');
  }

  @override
  Future<void> closeLiveStream(String liveStreamId) async {}

  @override
  Future<void> stopActiveEncodings({
    required String deviceId,
    String? playSessionId,
  }) async {
    if (playSessionId == null) return;
    // This ends a track's transcode too.
    await _dio.get<dynamic>(
      '/video/:/transcode/universal/stop',
      queryParameters: {'session': playSessionId},
    );
  }

  @override
  String getStreamUrl(
    String itemId, {
    String? mediaSourceId,
    String? audioStreamIndex,
    String? subtitleStreamIndex,
    String? liveStreamId,
  }) => throw UnsupportedError(
    'Plex stream URLs come from getPlaybackInfo, which picks the file part',
  );
}
