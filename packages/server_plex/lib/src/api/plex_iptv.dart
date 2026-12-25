import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';

import 'pluto_tv.dart';
import 'package:xml/xml_events.dart';

/// The source standing in for a DVR key on channels from the user's own M3U
/// playlists, so their ids read `channel-m3u-<key>`.
const plexIptvSource = 'm3u';

/// One M3U playlist the user added, with its optional XMLTV guide.
class PlexIptvPlaylist {
  const PlexIptvPlaylist({
    required this.name,
    required this.url,
    this.epg,
    this.meta,
    this.region,
    this.onlyHosts = const [],
    this.country,
  });

  final String name;
  final String url;

  /// The country its channels come from when they don't say, like `gb`.
  final String? country;
  final String? epg;

  /// A channel list (`.channels.json.gz`, by region) that gives each
  /// channel its genre and guide id, for playlists without them.
  final String? meta;
  final String? region;

  /// When not empty, only channels streamed from one of these hosts (or
  /// hosts ending in them) are kept, such as a broadcaster's own servers.
  final List<String> onlyHosts;

  PlexIptvPlaylist copyWith({String? epg, String? meta, String? region}) =>
      PlexIptvPlaylist(
        name: name,
        url: url,
        epg: epg ?? this.epg,
        meta: meta ?? this.meta,
        region: region ?? this.region,
        onlyHosts: onlyHosts,
        country: country,
      );

  factory PlexIptvPlaylist.fromJson(Map<String, dynamic> json) =>
      PlexIptvPlaylist(
        name: '${json['name'] ?? ''}',
        url: '${json['url'] ?? ''}',
        epg: (json['epg'] as String?)?.trim().isEmpty ?? true
            ? null
            : (json['epg'] as String).trim(),
        meta: json['meta'] as String?,
        region: json['region'] as String?,
        onlyHosts: [
          for (final host in json['onlyHosts'] as List? ?? const []) '$host',
        ],
        country: json['country'] as String?,
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'url': url,
    if (epg != null) 'epg': epg,
    if (meta != null) 'meta': meta,
    if (region != null) 'region': region,
    if (onlyHosts.isNotEmpty) 'onlyHosts': onlyHosts,
    if (country != null) 'country': country,
  };
}

/// Where the playlists and the favorite channels are kept. Plex has nowhere
/// to store either, so the app keeps them on the device.
typedef PlexIptvStore = ({
  List<PlexIptvPlaylist> Function() playlists,
  Set<String> Function() favoriteChannels,
  Future<void> Function(Set<String> channelIds) saveFavoriteChannels,

  /// Channels the user hid from Live TV, by id, with their names.
  Map<String, String> Function() hiddenChannels,
  Future<void> Function(Map<String, String> channels) saveHiddenChannels,

  /// The channels last watched, newest first.
  List<String> Function() recentChannels,
  Future<void> Function(List<String> channelIds) saveRecentChannels,
});

/// Puts [channelId] at the front of the recently watched channels.
Future<void> plexIptvRememberWatched(PlexIptvStore store, String channelId) {
  final recent = [
    channelId,
    for (final id in store.recentChannels())
      if (id != channelId) id,
  ];
  return store.saveRecentChannels(recent.take(20).toList());
}

/// A channel name reduced to what tells channels apart, so the same channel
/// from two services or two lists matches: "BBC News (720p)" and "bbc news"
/// both become "bbcnews".
/// Lenny: playlist channels (by key) whose streams failed "Check channels".
/// Hidden from Live TV unless [plexIptvShowDead]; favourites always show.
Set<String> plexIptvDeadChannels = {};

/// Lenny: playlist channels the weekly check found working, for the guide's
/// Working filter.
Set<String> plexIptvWorkingChannels = {};

/// Lenny: show channels that failed "Check channels" anyway.
bool plexIptvShowDead = false;

/// Lenny: only Plex's own channels and an aerial, as the original Moonfin
/// had, with every playlist left out.
bool plexIptvPlexOnly = false;

/// Lenny: Pluto TV built in, for the country the TV's connection is in. Set
/// by the app at start-up; null when it's switched off.
PlexIptvPlaylist? plexIptvBuiltInPluto;

/// Lenny: whether a channel is one of Pluto TV's, from any playlist.
bool plexIptvIsPluto(PlexIptvChannel c) {
  final host = Uri.tryParse(c.url)?.host ?? '';
  return host.contains('pluto.tv') ||
      c.url.contains('/plu-') ||
      c.name.toLowerCase().replaceAll(RegExp(r'^[^a-z]+'), '').startsWith('pluto tv');
}

/// Lenny: only playlist channels from these countries (lower-case codes,
/// "gb" and "uk" both mean the UK). Null shows every country. Set by the app.
Set<String>? plexIptvCountries = const {'gb', 'uk', 'us'};

/// The same channel's key whatever its quality label, so "BBC One HD" and
/// "BBC One" count as one channel.
String plexIptvSameChannelKey(String name) => plexIptvNameKey(
  name.toLowerCase().replaceAll(
    RegExp(r'\b(fhd|uhd|hd|sd|4k|hevc|h265|1080p|720p)\b'),
    '',
  ),
);

String plexIptvNameKey(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), '')
    .replaceAll(RegExp(r'[^a-z0-9]'), '');

/// A channel from a playlist.
class PlexIptvChannel {
  const PlexIptvChannel({
    required this.key,
    required this.name,
    required this.url,
    required this.playlist,
    this.service,
    this.logo,
    this.number,
    this.group,
    this.guideId,
    this.country,
    this.web,
  });

  /// Lenny: the channel's page on its own website (Pluto TV's live page),
  /// where it plays in Lenny's browser when the stream itself doesn't.
  final String? web;

  PlexIptvChannel copyWith({
    String? service,
    String? logo,
    String? group,
    String? guideId,
    String? country,
  }) => PlexIptvChannel(
    key: key,
    name: name,
    url: url,
    playlist: playlist,
    service: service ?? this.service,
    logo: logo ?? this.logo,
    number: number,
    group: group ?? this.group,
    guideId: guideId ?? this.guideId,
    country: country ?? this.country,
    web: web,
  );

  /// Stable across refreshes: it comes from the playlist and the channel's
  /// guide id or name, not its stream address, which can change.
  final String key;
  final String name;
  final String url;
  final String playlist;

  /// The name of the playlist it came from, like "Pluto TV".
  final String? service;
  final String? logo;
  final String? number;
  final String? group;

  /// The `tvg-id` the XMLTV guide lists the channel's programmes under.
  final String? guideId;

  /// The country the channel comes from, as a two-letter code like `gb`.
  final String? country;
}

/// One programme from an XMLTV guide.
class PlexIptvProgramme {
  const PlexIptvProgramme({
    required this.channel,
    required this.start,
    required this.stop,
    required this.title,
    this.subTitle,
    this.description,
    this.icon,
    this.categories = const [],
    this.season,
    this.episode,
  });

  final String channel;
  final DateTime start;
  final DateTime stop;
  final String title;
  final String? subTitle;
  final String? description;
  final String? icon;
  final List<String> categories;
  final int? season;
  final int? episode;
}

/// A short, stable key for [text] (32-bit FNV-1a, in hex).
String plexIptvKey(String text) {
  var hash = 0x811c9dc5;
  for (final unit in utf8.encode(text)) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

final _attribute = RegExp(r'([A-Za-z0-9_-]+)="([^"]*)"');

/// The channels an M3U playlist lists. Lines that aren't a channel, like
/// `#EXTVLCOPT` options, are skipped.
List<PlexIptvChannel> parseM3u(String text, {required String playlistUrl}) {
  final channels = <PlexIptvChannel>[];
  final seen = <String>{};
  Map<String, String>? attributes;
  String? title;
  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('#EXTINF')) {
      // Commas can sit inside the quoted attributes, so the title is what
      // follows the last quote.
      final lastQuote = line.lastIndexOf('"');
      final comma = line.indexOf(',', lastQuote < 0 ? 0 : lastQuote);
      title = comma < 0 ? null : line.substring(comma + 1).trim();
      attributes = {
        for (final match in _attribute.allMatches(
          comma < 0 ? line : line.substring(0, comma),
        ))
          match.group(1)!.toLowerCase(): match.group(2)!.trim(),
      };
      continue;
    }
    if (line.startsWith('#')) continue;
    if (attributes == null) continue;
    final name = (title?.isNotEmpty ?? false)
        ? title!
        : attributes['tvg-name'] ?? line;
    final guideId = attributes['tvg-id'];
    var key = plexIptvKey(
      '$playlistUrl|${(guideId?.isNotEmpty ?? false) ? guideId : name}',
    );
    // Two channels can share a guide id (an HD and SD copy, say).
    for (var n = 2; !seen.add(key); n++) {
      key = plexIptvKey('$playlistUrl|$guideId|$name|$n');
    }
    String? nonEmpty(String? value) =>
        value == null || value.isEmpty ? null : value;
    // Lenny: radio stations stay out of live TV.
    if (plexIptvIsRadio(name, attributes)) {
      attributes = null;
      title = null;
      continue;
    }
    channels.add(
      PlexIptvChannel(
        key: key,
        name: name,
        url: line,
        playlist: playlistUrl,
        // Lenny: a logo found by name when the playlist has none.
        logo: nonEmpty(attributes['tvg-logo']) ?? plexIptvLogoFallback[plexIptvLogoKey(name)],
        number: nonEmpty(attributes['tvg-chno'] ?? attributes['channel-number']),
        group: nonEmpty(attributes['group-title']),
        guideId: nonEmpty(guideId),
        country: _countryOf(attributes['tvg-country'], guideId),
        web: nonEmpty(attributes['lenny-web']),
      ),
    );
    attributes = null;
    title = null;
  }
  return channels;
}

/// Lenny: logos by channel name for channels whose playlist has none, keyed
/// by [plexIptvLogoKey]. Filled by the app from Lenny's daily guide file.
Map<String, String> plexIptvLogoFallback = const {};

/// Lenny: a channel name boiled down for matching logos (the same as the
/// app's website-guide key).
String plexIptvLogoKey(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'\((.*?)\)'), ' ')
    .replaceAll(RegExp(r'\b(hd|uhd|4k|east|west|us|usa|uk|live|tv|channel|network)\b'), ' ')
    .replaceAll('&', 'and')
    .replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Lenny: whether a playlist entry is a radio station rather than TV.
bool plexIptvIsRadio(String name, Map<String, String> attributes) {
  final group = (attributes['group-title'] ?? '').toLowerCase();
  if (RegExp(r'\bradio\b').hasMatch(group)) return true;
  if ((attributes['radio'] ?? '').toLowerCase() == 'true') return true;
  if ((attributes['tvg-type'] ?? '').toLowerCase() == 'radio') return true;
  final n = name.toLowerCase();
  if (RegExp(r'\bradio\b').hasMatch(n) && !RegExp(r'radio times').hasMatch(n)) return true;
  // "Heart 106.2 FM", "Capital FM", "Kiss FM".
  if (RegExp(r'\b\d{2,3}(\.\d)?\s?fm\b|\bfm\b$').hasMatch(n)) return true;
  return false;
}

/// A channel's country from its `tvg-country`, or from an iptv-org style
/// `tvg-id` such as `BBCOne.uk@East`, as a lower-case two-letter code.
String? _countryOf(String? tvgCountry, String? tvgId) {
  final listed = tvgCountry?.trim().toLowerCase() ?? '';
  if (RegExp(r'^[a-z]{2}').hasMatch(listed)) return listed.substring(0, 2);
  final match = RegExp(r'\.([a-z]{2})(?:@|$)').firstMatch(
    tvgId?.toLowerCase() ?? '',
  );
  return match?.group(1);
}

/// A two-letter country code as its flag, `uk` counting as Britain.
String plexIptvFlag(String? code) {
  if (code == null) return '';
  var c = code.trim().toUpperCase();
  if (c == 'UK') c = 'GB';
  if (!RegExp(r'^[A-Z]{2}$').hasMatch(c)) return '';
  return String.fromCharCodes([
    for (final unit in c.codeUnits) 0x1F1E6 + unit - 0x41,
  ]);
}

/// Countries whose channels are in English.
const _englishCountries = {'gb', 'uk', 'us', 'ie', 'ca', 'au', 'nz'};

final _nonLatinScript = RegExp(
  '[\u0400-\u04FF\u0590-\u06FF\u0900-\u0DFF\u0E00-\u0E7F'
  '\u3040-\u30FF\u4E00-\u9FFF\uAC00-\uD7AF]',
);

/// Words in channel names and genres that mark a channel in another
/// language, mostly the Spanish ones in the free lineups.
const _foreignWords = [
  'español', 'espanol', 'en vivo', 'latino', 'latina', 'novela', 'película',
  'pelicula', 'cine ', 'noticias', 'deportes', 'acción', 'clásic', 'clasic',
  'infantil', 'música', 'comedia', 'deutsch', 'français', 'francais',
  'italiano', 'italia ', 'türk', 'arabic', 'hindi', 'tamil', 'telugu',
  'punjabi', 'bollywood', 'urdu', 'portugu', 'brasil', 'en français',
];

/// Whether a Live TV channel, as the guide gets it, looks to be in English:
/// from an English-speaking country when it says, with a name in Latin
/// letters and no tell-tale foreign words.
bool plexIptvLooksEnglish(Map<String, dynamic> channel) {
  final country = '${channel['PlusCountry'] ?? ''}'.toLowerCase();
  if (country.isNotEmpty && !_englishCountries.contains(country)) return false;
  // Lenny: only channels from the chosen countries (see plexIptvCountries). Channels
  // that don't say where they're from are kept.
  final allowed = plexIptvCountries;
  if (allowed != null && country.isNotEmpty && !allowed.contains(country)) {
    return false;
  }
  final text =
      ' ${channel['Name'] ?? ''} ${channel['ChannelGroup'] ?? ''} '
          .toLowerCase();
  if (_nonLatinScript.hasMatch(text)) return false;
  return !_foreignWords.any(text.contains);
}

/// An XMLTV time, `20261127210000 +0000`, as UTC.
DateTime? parseXmltvTime(String? value) {
  if (value == null) return null;
  final match = RegExp(
    r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})?(?:\s*([+-]\d{2}):?(\d{2})?)?',
  ).firstMatch(value.trim());
  if (match == null) return null;
  int part(int i) => int.parse(match.group(i) ?? '0');
  final local = DateTime.utc(
    part(1),
    part(2),
    part(3),
    part(4),
    part(5),
    part(6),
  );
  final sign = match.group(7);
  if (sign == null) return local;
  final offset = Duration(
    hours: int.parse(sign.substring(1)),
    minutes: int.tryParse(match.group(8) ?? '') ?? 0,
  );
  // The time is local to its offset, so UTC is that time less the offset.
  return sign.startsWith('-') ? local.add(offset) : local.subtract(offset);
}

/// The programmes an XMLTV guide lists for [channels] that overlap [from] to
/// [to]. Everything else is skipped as it's read, since a country's guide
/// can run to many megabytes.
/// Lenny: big guides and playlists are read on a thread of their own, so the
/// app stays responsive. These are top-level so nothing else is sent along.
Future<List<PlexIptvProgramme>> _parseXmltvOff(
  String xml,
  Set<String> channels,
  DateTime from,
  DateTime to,
) => Isolate.run(
  () => parseXmltv(xml, channels: channels, from: from, to: to),
);

Future<List<PlexIptvChannel>> _parseM3uOff(String text, String url) =>
    Isolate.run(() => parseM3u(text, playlistUrl: url));

List<PlexIptvProgramme> parseXmltv(
  String xml, {
  required Set<String> channels,
  required DateTime from,
  required DateTime to,
}) {
  final programmes = <PlexIptvProgramme>[];
  String? channel;
  DateTime? start;
  DateTime? stop;
  String? element;
  final text = StringBuffer();
  var keep = false;
  String? title;
  String? subTitle;
  String? description;
  String? icon;
  var categories = <String>[];
  int? season;
  int? episode;

  void finishField() {
    if (!keep || element == null) return;
    final value = text.toString().trim();
    switch (element) {
      case 'title':
        title ??= value;
      case 'sub-title':
        subTitle ??= value;
      case 'desc':
        description ??= value;
      case 'category':
        if (value.isNotEmpty) categories.add(value);
      case 'episode-num':
        // xmltv_ns counts from zero: "1.4." is season 2, episode 5.
        final parts = value.split('.');
        if (parts.length >= 2) {
          final s = int.tryParse(parts[0].split('/').first.trim());
          final e = int.tryParse(parts[1].split('/').first.trim());
          if (s != null) season ??= s + 1;
          if (e != null) episode ??= e + 1;
        }
    }
  }

  for (final event in parseEvents(xml)) {
    switch (event) {
      case XmlStartElementEvent(
        :final name,
        :final attributes,
        :final isSelfClosing,
      ):
        String? attribute(String key) {
          for (final a in attributes) {
            if (a.name == key) return a.value;
          }
          return null;
        }
        if (name == 'programme') {
          channel = attribute('channel');
          start = parseXmltvTime(attribute('start'));
          stop = parseXmltvTime(attribute('stop'));
          keep =
              channel != null &&
              channels.contains(channel) &&
              start != null &&
              stop != null &&
              stop.isAfter(from) &&
              start.isBefore(to);
          title = subTitle = description = icon = null;
          categories = <String>[];
          season = episode = null;
        } else if (keep) {
          if (name == 'icon') icon ??= attribute('src');
          element = name;
          text.clear();
          if (isSelfClosing) element = null;
        }
      case XmlTextEvent(:final value) when keep && element != null:
        text.write(value);
      case XmlCDATAEvent(:final value) when keep && element != null:
        text.write(value);
      case XmlEndElementEvent(:final name):
        if (name == 'programme') {
          if (keep) {
            programmes.add(
              PlexIptvProgramme(
                channel: channel!,
                start: start!,
                stop: stop!,
                title: (title?.isNotEmpty ?? false) ? title! : 'Unknown',
                subTitle: subTitle,
                description: description,
                icon: icon,
                categories: categories,
                season: season,
                episode: episode,
              ),
            );
          }
          keep = false;
          element = null;
        } else if (name == element) {
          finishField();
          element = null;
        }
      default:
        break;
    }
  }
  return programmes;
}

/// Fetches and keeps the user's playlists and their guides.
class PlexIptv {
  PlexIptv(this.store, [Dio? dio, this.cacheDir])
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 60),
              responseType: ResponseType.bytes,
            ),
          );

  final PlexIptvStore store;
  final Dio _dio;

  /// Where downloaded lists and guides are kept between launches, so Live TV
  /// opens from the saved copy and the fresh one is fetched behind it.
  final String? cacheDir;

  /// Playlists and guides are fetched again after this long.
  static const _life = Duration(hours: 6);

  /// How far around now a guide is kept: the guide screen shows a few hours
  /// back and a day ahead.
  static const _guideBehind = Duration(hours: 3);
  static const _guideAhead = Duration(hours: 30);

  final _playlists =
      <String, ({DateTime at, Future<List<PlexIptvChannel>> channels})>{};
  final _guides =
      <String, ({DateTime at, Future<List<PlexIptvProgramme>> programmes})>{};
  final _metas =
      <String, ({DateTime at, Future<Map<String, Map<String, dynamic>>> channels})>{};

  /// A channel list's channels for [region], by id.
  Future<Map<String, Map<String, dynamic>>> _meta(String url, String? region) {
    final cacheKey = '$url|$region';
    final cached = _metas[cacheKey];
    if (cached != null && DateTime.now().difference(cached.at) < _life) {
      return cached.channels;
    }
    final channels = _text(url).then((text) {
      final json = jsonDecode(text);
      final regions = json is Map ? json['regions'] : null;
      final picked = regions is Map
          ? (region != null ? regions[region] : regions.values.firstOrNull)
          : null;
      // Some lists have no regions, only their channels.
      final list = picked is Map
          ? picked['channels']
          : json is Map
          ? json['channels']
          : null;
      return <String, Map<String, dynamic>>{
        if (list is Map)
          for (final MapEntry(:key, :value) in list.entries)
            if (value is Map<String, dynamic>) '$key': value,
      };
    });
    _metas[cacheKey] = (at: DateTime.now(), channels: channels);
    channels.catchError((Object _) {
      _metas.remove(cacheKey);
      return <String, Map<String, dynamic>>{};
    });
    return channels;
  }

  static final _plutoId = RegExp(r'(?:plu-|/channel/)([0-9a-f]{24})');

  /// [channels] with the genre, guide id and logo [playlist]'s channel list
  /// gives them, matched by the id in a Pluto TV address or else by name.
  Future<List<PlexIptvChannel>> _enrich(
    PlexIptvPlaylist playlist,
    List<PlexIptvChannel> channels,
  ) async {
    bool allowed(PlexIptvChannel channel) {
      if (playlist.onlyHosts.isEmpty) return true;
      final host = Uri.tryParse(channel.url)?.host.toLowerCase() ?? '';
      return playlist.onlyHosts.any((h) => host == h || host.endsWith('.$h'));
    }

    final named = [
      for (final channel in channels)
        if (allowed(channel))
          channel.copyWith(
            service: playlist.name,
            country: channel.country ?? playlist.country,
          ),
    ];
    final metaUrl = playlist.meta;
    if (metaUrl == null) {
      // Lenny: iptv-org's full logo list is too big to read on a TV every
      // time the channels load, so it isn't fetched.
      return named;
    }
    Map<String, Map<String, dynamic>> meta;
    try {
      meta = await _meta(metaUrl, playlist.region);
    } catch (_) {
      return named;
    }
    final byName = <String, String>{
      for (final MapEntry(:key, :value) in meta.entries)
        if (value['name'] case final String name) plexIptvNameKey(name): key,
    };
    return [
      for (final channel in named)
        if ((_plutoId.firstMatch(channel.url)?.group(1) ??
                byName[plexIptvNameKey(channel.name)])
            case final id? when meta.containsKey(id))
          channel.copyWith(
            guideId: id,
            group: meta[id]!['group'] as String?,
            logo: channel.logo ?? meta[id]!['logo'] as String?,
          )
        else
          channel,
    ];
  }

  Future<String> _text(String url) async {
    final file = _cacheFile(url);
    if (file != null) {
      try {
        final stat = await file.stat();
        if (stat.type == FileSystemEntityType.file && stat.size > 0) {
          final bytes = await file.readAsBytes();
          // Old but there: use it now and fetch a fresh copy behind it.
          if (DateTime.now().difference(stat.modified) >= _life) {
            unawaited(_download(url, file).catchError((Object _) => ''));
          }
          return _decodeOff(bytes);
        }
      } catch (_) {}
    }
    return _download(url, file);
  }

  Future<String> _download(String url, File? file) async {
    final response = await _dio.get<List<int>>(url);
    final bytes = response.data ?? const <int>[];
    if (file != null && bytes.isNotEmpty) {
      try {
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes, flush: true);
      } catch (_) {}
    }
    return _decodeOff(bytes);
  }

  /// Lenny: unzipping and reading a big guide or playlist off the app's main
  /// thread, so the screen and Plex keep responding meanwhile.
  static Future<String> _decodeOff(List<int> bytes) => bytes.length < 200000
      ? Future.value(_decode(bytes))
      : Isolate.run(() => _decode(bytes));

  static String _decode(List<int> bytes) {
    final unzipped = bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b
        ? GZipDecoder().decodeBytes(bytes)
        : bytes;
    return utf8.decode(unzipped, allowMalformed: true);
  }

  /// A stable file name for [url]: FNV-1a over its characters.
  File? _cacheFile(String url) {
    final dir = cacheDir;
    if (dir == null) return null;
    var hash = 0xcbf29ce484222325;
    for (final unit in url.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & 0x7fffffffffffffff;
    }
    return File('$dir/${hash.toRadixString(16)}.cache');
  }

  /// Lenny: Free-TV's worldwide list is read as its English-speaking
  /// countries' lists instead, a fifteenth of the size. The channels keep
  /// the worldwide list's address, so their favourites and hidden flags stay.
  static const _lennyNarrowed = {
    'https://raw.githubusercontent.com/Free-TV/IPTV/master/playlist.m3u8': [
      'https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_uk.m3u8',
      'https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_usa.m3u8',
      'https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_ireland.m3u8',
      'https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_australia.m3u8',
      'https://raw.githubusercontent.com/Free-TV/IPTV/master/playlists/playlist_canada.m3u8',
      // Lenny's own list of free, official UK channels Free-TV doesn't
      // carry (Samsung TV Plus and Rakuten style channels).
      'https://raw.githubusercontent.com/LimelightBoy/Moonfin-Core/main/.github/plus/lenny-extra-uk.m3u8',
    ],

    // Pluto's channels follow where the TV appears to be (the VPN), so its
    // listings cover both the UK and the US.
    'https://raw.githubusercontent.com/matthuisman/i.mjh.nz/master/PlutoTV/gb.xml.gz': [
      'https://raw.githubusercontent.com/matthuisman/i.mjh.nz/master/PlutoTV/gb.xml.gz',
      'https://raw.githubusercontent.com/matthuisman/i.mjh.nz/master/PlutoTV/us.xml.gz',
    ],
  };

  Future<String> _lennyText(String url) async {
    final parts = _lennyNarrowed[url];
    if (parts == null) return _text(url);
    final texts = await Future.wait([
      for (final part in parts) _text(part).catchError((Object _) => ''),
    ]);
    final kept = texts.where((t) => t.contains('#EXTINF') || t.contains('<programme')).toList();
    // Listings files after the first lose their XML header, so the joined
    // text reads as one file.
    for (var i = 1; i < kept.length; i++) {
      kept[i] = kept[i]
          .replaceFirst(RegExp(r'<\?xml[^>]*\?>'), '')
          .replaceFirst(RegExp(r'<!DOCTYPE[^>]*>'), '');
    }
    final joined = kept.join('\n');
    // None of them could be read: the whole list, as before.
    return joined.isEmpty ? _text(url) : joined;
  }

  Future<List<PlexIptvChannel>> _playlist(String url) {
    final cached = _playlists[url];
    if (cached != null && DateTime.now().difference(cached.at) < _life) {
      return cached.channels;
    }
    // Lenny: Pluto TV's list is built from Pluto itself. Its stream links
    // carry a session that lasts a few hours, so it's kept for two.
    final isPluto = url.startsWith('lenny-pluto:');
    // Pluto is asked twice before giving up, as its start-up call sometimes
    // fails once when the connection has just changed (a VPN coming up).
    final channels = isPluto
        ? PlutoTv()
              .m3u()
              .catchError(
                (Object _) => Future<void>.delayed(const Duration(seconds: 2))
                    .then((_) => PlutoTv().m3u()),
              )
              .then((text) => parseM3u(text, playlistUrl: url))
        : _lennyText(url).then((text) => _parseM3uOff(text, url));
    _playlists[url] = (
      at: isPluto
          ? DateTime.now().subtract(_life - const Duration(hours: 2))
          : DateTime.now(),
      channels: channels,
    );
    // A failed fetch is tried again next time rather than kept.
    channels.catchError((Object _) {
      _playlists.remove(url);
      return const <PlexIptvChannel>[];
    });
    return channels;
  }

  /// Every channel across the playlists. A playlist that can't be fetched
  /// just adds nothing.
  Future<List<PlexIptvChannel>> channels() async {
    final built = plexIptvBuiltInPluto;
    // Lenny: Pluto TV is built in, so a Pluto preset added earlier is the
    // same thing and isn't loaded twice.
    final playlists = [
      for (final p in store.playlists())
        if (built == null || !p.url.startsWith('lenny-pluto:')) p,
      ?built,
    ];
    // Lenny: Pluto TV channels in other people's playlists are usually for
    // another country, so they play Pluto's "not available in your region"
    // card. With Lenny's own Pluto source, which asks Pluto for the line-up
    // where the TV is, those copies are left out.
    // Only when Lenny's own Pluto list actually came back with channels,
    // so a failed Pluto fetch doesn't leave you with no Pluto at all.
    final ownPlutoList = playlists
        .where((p) => p.url.startsWith('lenny-pluto:'))
        .firstOrNull;
    var ownPluto = false;
    if (ownPlutoList != null) {
      try {
        ownPluto = (await _playlist(ownPlutoList.url)).isNotEmpty;
      } catch (_) {}
    }
    final lists = await Future.wait([
      for (final playlist in playlists)
        if (playlist.url.isNotEmpty)
          _playlist(playlist.url)
              .then((channels) => _enrich(playlist, channels))
              .then(
                (channels) =>
                    ownPluto && !playlist.url.startsWith('lenny-pluto:')
                    ? [
                        for (final c in channels)
                          if (!plexIptvIsPluto(c)) c,
                      ]
                    : channels,
              )
              .catchError((Object _) => const <PlexIptvChannel>[]),
    ]);
    return [for (final list in lists) ...list];
  }

  Future<PlexIptvChannel?> channel(String key) async {
    for (final channel in await channels()) {
      if (channel.key == key) return channel;
    }
    return null;
  }

  Future<List<PlexIptvProgramme>> _guide(
    PlexIptvPlaylist playlist,
    Set<String> guideIds,
  ) {
    final url = playlist.epg!;
    final cached = _guides[url];
    if (cached != null && DateTime.now().difference(cached.at) < _life) {
      return cached.programmes;
    }
    final now = DateTime.now().toUtc();
    final programmes = _lennyText(url).then(
      (xml) => _parseXmltvOff(
        xml,
        {...guideIds},
        now.subtract(_guideBehind),
        now.add(_guideAhead),
      ),
    );
    _guides[url] = (at: DateTime.now(), programmes: programmes);
    programmes.catchError((Object _) {
      _guides.remove(url);
      return const <PlexIptvProgramme>[];
    });
    return programmes;
  }

  /// Lenny: guides every channel can be matched against when its own list
  /// has none, or none for it: EPGTalk's UK and US guides, plus any the
  /// viewer's playlists bring. Added to by the app.
  static List<String> pooledGuides = const [
    'https://raw.githubusercontent.com/acidjesuz/EPGTalk/master/UK_guide.xml.gz',
  ];

  /// Lenny: turns a channel's stream address into the one to play, for the
  /// pause buffer. Set by the app; null plays the stream as it is.
  static Future<String> Function(String url)? liveUrlRewriter;

  /// Lenny: channels the viewer matched to a guide by hand in Fix guide, by
  /// channel key: the guide's address and its channel id there.
  static Map<String, ({String url, String id})> guideOverrides = {};

  final _guideNames = <String, Future<Map<String, String>>>{};

  /// A guide's channels, id to display name, read from its <channel> list.
  Future<Map<String, String>> guideChannels(String url) {
    return _guideNames[url] ??= _text(url).then((xml) {
      final out = <String, String>{};
      final re = RegExp(
        r'<channel\s+id="([^"]+)"[^>]*>(.*?)</channel>',
        dotAll: true,
      );
      final nameRe = RegExp(r'<display-name[^>]*>([^<]*)</display-name>');
      for (final m in re.allMatches(xml)) {
        final name = nameRe.firstMatch(m.group(2) ?? '')?.group(1);
        out[m.group(1)!] = _unescape(name ?? m.group(1)!);
      }
      return out;
    }).catchError((Object _) {
      _guideNames.remove(url);
      return <String, String>{};
    });
  }

  final _indexes = <String, Future<List<(String, String, String, String)>>>{};

  /// A guide's channels with their name keys and bare ids worked out once.
  Future<List<(String, String, String, String)>> _guideIndex(String url) =>
      _indexes[url] ??= guideChannels(url).then(
        (names) => [
          for (final MapEntry(key: id, value: name) in names.entries)
            (id, name, plexIptvNameKey(name), _bareId(id)),
        ],
      );

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&apos;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');

  static const _iptvOrgApi = 'https://iptv-org.github.io/api';
  Future<Map<String, String>>? _orgLogos;
  Future<Map<String, String>>? _orgGuides;

  /// iptv-org's logo for each channel id, preferring the one in use.
  Future<Map<String, String>> _iptvOrgLogos() => _orgLogos ??= _text(
    '$_iptvOrgApi/logos.json',
  ).then((text) {
    final out = <String, String>{};
    for (final e in jsonDecode(text) as List) {
      if (e is! Map || e['channel'] is! String || e['url'] is! String) continue;
      final id = (e['channel'] as String).toLowerCase();
      if (!out.containsKey(id) || e['in_use'] == true) out[id] = e['url'] as String;
    }
    return out;
  }).catchError((Object _) {
    _orgLogos = null;
    return <String, String>{};
  });

  /// A ready-made XMLTV guide address for each iptv-org channel id, where
  /// its guide list names one.
  Future<Map<String, String>> _iptvOrgGuides() => _orgGuides ??= _text(
    '$_iptvOrgApi/guides.json',
  ).then((text) {
    final out = <String, String>{};
    for (final e in jsonDecode(text) as List) {
      if (e is! Map || e['channel'] is! String) continue;
      for (final source in e['sources'] as List? ?? const []) {
        if (source is Map &&
            source['url'] is String &&
            '${source['format'] ?? 'xml'}'.toLowerCase().contains('xml')) {
          out[(e['channel'] as String).toLowerCase()] = source['url'] as String;
          break;
        }
      }
    }
    return out;
  }).catchError((Object _) {
    _orgGuides = null;
    return <String, String>{};
  });

  /// A guide id without its feed suffix, like `bbcone.uk` for
  /// `BBCOne.uk@East`.
  static String _bareId(String id) => id.split('@').first.toLowerCase();

  /// Every pooled guide's channel that looks like [channel], best first, for
  /// automatic matching and the Fix guide list.
  Future<List<({String url, String id, String name})>> guideCandidates(
    PlexIptvChannel channel, {
    String? search,
  }) async {
    final urls = {
      ...pooledGuides,
      for (final p in store.playlists())
        if (p.epg != null) p.epg!,
    };
    final want = plexIptvNameKey(search ?? channel.name);
    final wantId = channel.guideId == null ? null : _bareId(channel.guideId!);
    final country = channel.country?.toLowerCase();
    final scored = <(int, ({String url, String id, String name}))>[];
    for (final url in urls) {
      final index = await _guideIndex(url);
      for (final (id, name, key, bare) in index) {
        var score = 0;
        if (wantId != null && bare == wantId) score += 100;
        if (key == want) {
          score += 60;
        } else if (want.length >= 3 && (key.contains(want) || want.contains(key)) && key.length >= 3) {
          score += 25;
        }
        if (score == 0) continue;
        if (country != null && id.toLowerCase().contains('.$country')) {
          score += 10;
        }
        scored.add((score, (url: url, id: id, name: name)));
      }
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final s in scored.take(30)) s.$2];
  }

  /// The programmes on the channels with [keys] between [from] and [to], by
  /// channel key.
  Future<List<(PlexIptvChannel, PlexIptvProgramme)>> programmes(
    DateTime from,
    DateTime to, {
    Set<String>? keys,
  }) async {
    final all = await channels();
    final wanted = [
      for (final channel in all)
        if (channel.guideId != null && (keys == null || keys.contains(channel.key)))
          channel,
    ];
    if (wanted.isEmpty) return const [];
    final results = <(PlexIptvChannel, PlexIptvProgramme)>[];
    for (final playlist in store.playlists()) {
      if (playlist.epg == null) continue;
      final onPlaylist = [
        for (final channel in wanted)
          if (channel.playlist == playlist.url) channel,
      ];
      if (onPlaylist.isEmpty) continue;
      // The guide is read once for every channel on its playlist, so asking
      // for one channel later doesn't need it again.
      final guideIds = {
        for (final channel in all)
          if (channel.playlist == playlist.url && channel.guideId != null)
            channel.guideId!,
      };
      List<PlexIptvProgramme> guide;
      try {
        guide = await _guide(playlist, guideIds);
      } catch (_) {
        continue;
      }
      final byGuideId = <String, List<PlexIptvChannel>>{};
      for (final channel in onPlaylist) {
        (byGuideId[channel.guideId!] ??= []).add(channel);
      }
      for (final programme in guide) {
        if (!programme.stop.isAfter(from) || !programme.start.isBefore(to)) {
          continue;
        }
        for (final channel in byGuideId[programme.channel] ?? const []) {
          results.add((channel, programme));
        }
      }
    }
    // Lenny: channels still without a guide are matched against the pooled
    // guides, by Fix guide choice, then guide id, then name.
    final covered = {for (final r in results) r.$1.key};
    final missing = [
      for (final channel in all)
        if (!covered.contains(channel.key) &&
            guideOverrides.containsKey(channel.key) &&
            (keys == null || keys.contains(channel.key)))
          channel,
    ];
    if (missing.isEmpty) return results;
    final byUrl = <String, Map<String, List<PlexIptvChannel>>>{};
    for (final channel in missing.take(400)) {
      // Lenny: only guides picked by hand in Fix guide. Matching every
      // channel against every big guide automatically was too heavy for a
      // TV, so it only happens when Fix guide is opened on a channel.
      final match = guideOverrides[channel.key];
      if (match == null) continue;
      ((byUrl[match.url] ??= {})[match.id] ??= []).add(channel);
    }
    for (final MapEntry(key: url, value: ids) in byUrl.entries) {
      List<PlexIptvProgramme> guide;
      try {
        guide = await _pooledGuide(url, ids.keys.toSet());
      } catch (_) {
        continue;
      }
      for (final programme in guide) {
        if (!programme.stop.isAfter(from) || !programme.start.isBefore(to)) {
          continue;
        }
        for (final channel in ids[programme.channel] ?? const []) {
          results.add((channel, programme));
        }
      }
    }
    return results;
  }

  final _pooled = <String, ({DateTime at, Set<String> ids, Future<List<PlexIptvProgramme>> programmes})>{};

  /// A pooled guide's programmes for [ids], kept like the others. Asking for
  /// ids it wasn't read for reads it again.
  Future<List<PlexIptvProgramme>> _pooledGuide(String url, Set<String> ids) {
    final cached = _pooled[url];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _life &&
        cached.ids.containsAll(ids)) {
      return cached.programmes;
    }
    final all = {...ids, ...?cached?.ids};
    final now = DateTime.now().toUtc();
    final programmes = _text(url).then(
      (xml) => _parseXmltvOff(
        xml,
        {...all},
        now.subtract(_guideBehind),
        now.add(_guideAhead),
      ),
    );
    _pooled[url] = (at: DateTime.now(), ids: all, programmes: programmes);
    programmes.catchError((Object _) {
      _pooled.remove(url);
      return const <PlexIptvProgramme>[];
    });
    return programmes;
  }
}
