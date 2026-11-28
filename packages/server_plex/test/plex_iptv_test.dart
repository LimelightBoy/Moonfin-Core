import 'dart:convert';
import 'dart:io' show gzip;

import 'package:dio/dio.dart';
import 'package:server_core/server_core.dart' show ItemsApi;
import 'package:server_plex/src/api/plex_apis.dart';
import 'package:server_plex/src/api/plex_iptv.dart';
import 'package:server_plex/src/api/plex_live_tv_api.dart';
import 'package:server_plex/src/api/plex_playback_api.dart';
import 'package:test/test.dart';

class _FakeServer extends Interceptor {
  _FakeServer(this.handle);

  final void Function(RequestOptions options, RequestInterceptorHandler handler)
  handle;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) =>
      handle(options, handler);
}

const _m3u = '''#EXTM3U x-tvg-url="https://example.com/guide.xml"
#EXTINF:-1 tvg-id="News.uk" tvg-logo="https://example.com/news.png" tvg-chno="7" group-title="News, UK",Daily News, Live
https://cdn.example.com/news/index.m3u8
#EXTVLCOPT:http-user-agent=Test
#EXTINF:-1 tvg-id="",Movies 24
https://cdn.example.com/movies.m3u8
''';

const _xmltv = '''<?xml version="1.0" encoding="UTF-8"?>
<tv>
  <channel id="News.uk"><display-name>Daily News</display-name></channel>
  <programme start="20261127200000 +0000" stop="20261127210000 +0000" channel="News.uk">
    <title lang="en">Evening News &amp; Weather</title>
    <sub-title>Friday</sub-title>
    <desc>The day's news.</desc>
    <category>News</category>
    <episode-num system="xmltv_ns">1.4.</episode-num>
    <icon src="https://example.com/evening.png"/>
  </programme>
  <programme start="20261127210000 +0100" stop="20261127220000 +0100" channel="Other.uk">
    <title>Elsewhere</title>
  </programme>
  <programme start="20261201200000 +0000" stop="20261201210000 +0000" channel="News.uk">
    <title>Too late</title>
  </programme>
</tv>
''';

PlexIptvStore _store(
  List<PlexIptvPlaylist> playlists, [
  Set<String>? favorites,
]) {
  var saved = favorites ?? <String>{};
  var hidden = <String, String>{};
  var recent = <String>[];
  return (
    playlists: () => playlists,
    favoriteChannels: () => saved,
    saveFavoriteChannels: (ids) async => saved = ids,
    hiddenChannels: () => hidden,
    saveHiddenChannels: (channels) async => hidden = channels,
    recentChannels: () => recent,
    saveRecentChannels: (ids) async => recent = ids,
  );
}

String _xmltvTime(DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  final t = time.toUtc();
  return '${t.year}${two(t.month)}${two(t.day)}${two(t.hour)}${two(t.minute)}00 +0000';
}

/// A guide with one programme on now, since the app only keeps programmes
/// around the current time.
String _liveXmltv() {
  final now = DateTime.now().toUtc();
  return '''<tv>
  <programme start="${_xmltvTime(now.subtract(const Duration(minutes: 30)))}" stop="${_xmltvTime(now.add(const Duration(minutes: 30)))}" channel="News.uk">
    <title>On Now</title>
    <category>News</category>
  </programme>
</tv>''';
}

/// Serves the playlist and guide above as bytes, like a real web server.
Dio _web({bool gzipGuide = false}) => Dio(
  BaseOptions(responseType: ResponseType.bytes),
)..interceptors.add(
  _FakeServer((options, handler) {
    final List<int> body;
    if (options.path.endsWith('.m3u')) {
      body = utf8.encode(_m3u);
    } else if (gzipGuide) {
      body = gzip.encode(utf8.encode(_liveXmltv()));
    } else {
      body = utf8.encode(_liveXmltv());
    }
    handler.resolve(
      Response(requestOptions: options, statusCode: 200, data: body),
    );
  }),
);

void main() {
  test('channel names match across services', () {
    expect(plexIptvNameKey('BBC News (720p)'), 'bbcnews');
    expect(plexIptvNameKey('bbc news [Geo-blocked]'), 'bbcnews');
  });

  test('a channel list gives playlist channels their genre and guide id', () async {
    const m3u = '''#EXTM3U
#EXTINF:-1 tvg-id="Cops.us@UK",5 Cops
https://jmp2.uk/plu-5d2c571faeb3e2738ae27933.m3u8
#EXTINF:-1 tvg-id="",Cartoon Club (720p)
https://cdn.example.com/cartoons.m3u8
#EXTINF:-1,Unknown Channel
https://cdn.example.com/unknown.m3u8
''';
    final meta = jsonEncode({
      'regions': {
        'gb': {
          'channels': {
            '5d2c571faeb3e2738ae27933': {
              'name': '5 Cops',
              'group': 'True Crime',
              'logo': 'https://example.com/cops.png',
            },
            'GB123': {'name': 'Cartoon Club', 'group': 'Kids'},
          },
        },
      },
    });
    final web = Dio(BaseOptions(responseType: ResponseType.bytes))
      ..interceptors.add(
        _FakeServer((options, handler) {
          final body = options.path.endsWith('.m3u') ? m3u : meta;
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: utf8.encode(body),
            ),
          );
        }),
      );
    final store = _store([
      const PlexIptvPlaylist(
        name: 'Pluto TV',
        url: 'https://example.com/pluto.m3u',
        meta: 'https://example.com/.channels.json.gz',
        region: 'gb',
      ),
    ]);
    final channels = await PlexIptv(store, web).channels();

    expect(channels.map((c) => c.guideId), [
      '5d2c571faeb3e2738ae27933',
      'GB123',
      null,
    ]);
    expect(channels.map((c) => c.group), ['True Crime', 'Kids', null]);
    expect(channels.first.logo, 'https://example.com/cops.png');
    expect(channels.every((c) => c.service == 'Pluto TV'), isTrue);

    final liveTv = PlexLiveTvApi(
      Dio()
        ..interceptors.add(
          _FakeServer(
            (options, handler) => handler.reject(
              DioException(requestOptions: options, message: 'offline'),
            ),
          ),
        ),
      iptv: PlexIptv(store, web),
    );
    final items = (await liveTv.getChannels())['Items'] as List;
    expect(items.map((c) => c['PlusGenre']), ['True Crime', 'Kids', null]);
  });

  test('an M3U playlist becomes channels with stable keys', () {
    final channels = parseM3u(_m3u, playlistUrl: 'https://example.com/a.m3u');

    expect(channels, hasLength(2));
    final news = channels.first;
    expect(news.name, 'Daily News, Live');
    expect(news.url, 'https://cdn.example.com/news/index.m3u8');
    expect(news.logo, 'https://example.com/news.png');
    expect(news.number, '7');
    expect(news.group, 'News, UK');
    expect(news.guideId, 'News.uk');
    expect(channels[1].name, 'Movies 24');
    expect(channels[1].guideId, isNull);
    expect(
      parseM3u(_m3u, playlistUrl: 'https://example.com/a.m3u').first.key,
      news.key,
    );
    expect(
      parseM3u(_m3u, playlistUrl: 'https://example.com/b.m3u').first.key,
      isNot(news.key),
    );
  });

  test('XMLTV times are read with their offset', () {
    expect(
      parseXmltvTime('20261127210000 +0100'),
      DateTime.utc(2026, 11, 27, 20),
    );
    expect(
      parseXmltvTime('20261127210000 -0500'),
      DateTime.utc(2026, 11, 28, 2),
    );
    expect(parseXmltvTime('202611272100'), DateTime.utc(2026, 11, 27, 21));
  });

  test('an XMLTV guide keeps only the wanted channels and window', () {
    final programmes = parseXmltv(
      _xmltv,
      channels: {'News.uk'},
      from: DateTime.utc(2026, 11, 27),
      to: DateTime.utc(2026, 11, 28),
    );

    expect(programmes, hasLength(1));
    final evening = programmes.single;
    expect(evening.title, 'Evening News & Weather');
    expect(evening.subTitle, 'Friday');
    expect(evening.description, "The day's news.");
    expect(evening.categories, ['News']);
    expect(evening.season, 2);
    expect(evening.episode, 5);
    expect(evening.icon, 'https://example.com/evening.png');
    expect(evening.start, DateTime.utc(2026, 11, 27, 20));
    expect(evening.stop, DateTime.utc(2026, 11, 27, 21));
  });

  test(
    'playlist channels join Live TV with favorites, a guide and a stream',
    () async {
      final playlist = const PlexIptvPlaylist(
        name: 'Mine',
        url: 'https://example.com/a.m3u',
        epg: 'https://example.com/guide.xml.gz',
      );
      final keys = parseM3u(_m3u, playlistUrl: playlist.url);
      final newsId = 'channel-m3u-${keys.first.key}';
      final store = _store([playlist], {newsId});
      final iptv = PlexIptv(store, _web(gzipGuide: true));
      // Plex itself has no DVR or free channels here.
      final plex = Dio()
        ..interceptors.add(
          _FakeServer(
            (options, handler) => handler.reject(
              DioException(requestOptions: options, message: 'offline'),
            ),
          ),
        );
      final liveTv = PlexLiveTvApi(plex, iptv: iptv);

      final channels = (await liveTv.getChannels())['Items'] as List;
      expect(channels.map((c) => c['Name']), [
        '\u{1F1EC}\u{1F1E7} Daily News, Live',
        'Movies 24',
      ]);
      expect(channels.first['PlusCountry'], 'uk');
      expect(channels.first['Id'], newsId);
      expect(channels.first['ChannelNumber'], '7');
      expect(channels.first['ImageTags'], {
        'Primary': 'https://example.com/news.png',
        'Logo': 'https://example.com/news.png',
      });
      expect(channels.first['UserData'], {'IsFavorite': true});
      expect(channels.last['UserData'], {'IsFavorite': false});

      final now = DateTime.now();
      final guide = (await liveTv.getGuide(
        startDate: now.subtract(const Duration(hours: 1)),
        endDate: now.add(const Duration(hours: 1)),
        channelIds: [newsId],
      ))['Items'] as List;
      expect(guide, hasLength(1));
      expect(guide.single['Name'], 'On Now');
      expect(guide.single['ChannelId'], newsId);
      expect(guide.single['IsNews'], true);
      expect(
        (await liveTv.getProgram(guide.single['Id'] as String))['Name'],
        'On Now',
      );
      final onNow = (await liveTv.getRecommendedPrograms(
        isAiring: true,
      ))['Items'] as List;
      expect(onNow.single['Name'], 'On Now');

      final playback = PlexPlaybackApi(plex, const {}, iptv: iptv);
      final info = await playback.getPlaybackInfo(newsId);
      expect(
        (info['MediaSources'] as List).single['TranscodingUrl'],
        'https://cdn.example.com/news/index.m3u8',
      );

      await Future<void>.delayed(Duration.zero);
      expect(store.recentChannels(), [newsId]);
      final watched = (await liveTv.getChannels())['Items'] as List;
      expect(watched.first['UserData']['LastPlayedDate'], isNotNull);
      expect(watched.first['PlusService'], 'Mine');

      await store.saveHiddenChannels({newsId: 'Daily News, Live'});
      final shown = (await liveTv.getChannels())['Items'] as List;
      expect(shown.map((c) => c['Name']), ['Movies 24']);
      expect(plexIptvFlag('us'), '\u{1F1FA}\u{1F1F8}');
      await store.saveHiddenChannels({});

      final library = PlexUserLibraryApi(plex, _NoItems(), channelStore: store);
      await library.unmarkFavorite(newsId);
      expect(store.favoriteChannels(), isEmpty);
      await library.markFavorite('channel-m3u-${keys.last.key}');
      expect(store.favoriteChannels(), {'channel-m3u-${keys.last.key}'});
    },
  );
}

class _NoItems implements ItemsApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
