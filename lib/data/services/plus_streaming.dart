import 'dart:async';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../preference/preference_constants.dart';
import '../../util/seasonal_country.dart';
import '../../ui/navigation/app_router.dart';
import '../../ui/screens/plus/plus_web_screen.dart';
import '../models/aggregated_item.dart';

/// Moonfin Plus: a streaming service whose new and popular titles get a home
/// row, and whose app opens when one is picked.
class PlusStreamingService {
  const PlusStreamingService({
    required this.name,
    required this.tmdbProvider,
    required this.packages,
    required this.searchUrl,
    this.region,
    this.monetization = 'flatrate',
    this.providerName,
  });

  final String name;

  /// Lenny: the country whose catalogue is used, for a service that isn't
  /// in the viewer's own (Philo is US-only). Null: the viewer's country.
  final String? region;

  /// Which kinds of offer count: 'flatrate', or 'flatrate|free|ads' for a
  /// service that's partly free.
  final String monetization;

  /// Lenny: when set, the provider id is looked up by this name in TMDB's
  /// list for [region], in case [tmdbProvider] has changed.
  final String? providerName;

  /// The catalogue's country.
  String regionOr(String fallback) => region ?? fallback;

  /// TMDB's watch provider id.
  final int tmdbProvider;

  /// The service's Android app, by device: TV and Fire TV first, then phone.
  final List<String> packages;

  /// A web search on the service, which its app may take over and open on.
  final String Function(String title) searchUrl;
}

String _q(String title) => Uri.encodeQueryComponent(title);

/// The rows Moonfin Plus fills straight from TMDB, so they work on Plex
/// without the Moonbase companion.
final plusStreamingServices = <HomeSectionType, PlusStreamingService>{
  HomeSectionType.tmdbNetflix: PlusStreamingService(
    name: 'Netflix',
    tmdbProvider: 8,
    packages: const ['com.netflix.ninja', 'com.netflix.mediaclient'],
    searchUrl: (t) => 'https://www.netflix.com/search?q=${_q(t)}',
  ),
  HomeSectionType.tmdbPrimeVideo: PlusStreamingService(
    name: 'Prime Video',
    tmdbProvider: 9,
    packages: const [
      'com.amazon.amazonvideo.livingroom',
      'com.amazon.avod',
      'com.amazon.firebat',
      'com.amazon.avod.thirdpartyclient',
    ],
    searchUrl: (t) =>
        'https://www.primevideo.com/search/ref=atv_nb_sug?phrase=${_q(t)}',
  ),
  HomeSectionType.tmdbDisneyPlus: PlusStreamingService(
    name: 'Disney+',
    tmdbProvider: 337,
    packages: const ['com.disney.disneyplus'],
    searchUrl: (t) => 'https://www.disneyplus.com/search?q=${_q(t)}',
  ),
  HomeSectionType.tmdbAppleTv: PlusStreamingService(
    name: 'Apple TV',
    tmdbProvider: 350,
    packages: const [
      'com.apple.atve.androidtv.appletv',
      'com.apple.atve.amazon.appletv',
      'com.apple.atve.androidphone',
    ],
    searchUrl: (t) => 'https://tv.apple.com/search?term=${_q(t)}',
  ),
};

/// Lenny: a service's TMDB provider id, looked up by name once when it has
/// [PlusStreamingService.providerName], else its fixed id.
final _providerIds = <String, int>{};

Future<int> plusProviderId(PlusStreamingService s, String apiKey) async {
  final name = s.providerName;
  if (name == null || apiKey.isEmpty) return s.tmdbProvider;
  final known = _providerIds[s.name];
  if (known != null) return known;
  try {
    final r = await Dio(
      BaseOptions(
        baseUrl: 'https://api.themoviedb.org/3',
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    ).get<Map<String, dynamic>>(
      '/watch/providers/tv',
      queryParameters: {'api_key': apiKey, 'watch_region': s.region ?? 'GB'},
    );
    for (final p in (r.data?['results'] as List? ?? const [])) {
      if (p is Map && '${p['provider_name']}'.toLowerCase() == name.toLowerCase()) {
        final id = (p['provider_id'] as num).toInt();
        _providerIds[s.name] = id;
        return id;
      }
    }
  } catch (_) {}
  return s.tmdbProvider;
}

/// Lenny: free and other services shown only on the Trending tab.
final plusExtraTrendingServices = <PlusStreamingService>[
  // Lenny: US-only, with free channels and shows (no account needed) and
  // paid plans. Its US catalogue is used.
  PlusStreamingService(
    name: 'Philo',
    tmdbProvider: 2383,
    providerName: 'Philo',
    region: 'US',
    monetization: 'flatrate|free|ads',
    packages: const ['com.philo.philo.google', 'com.philo.philo'],
    searchUrl: (t) => 'https://www.philo.com/free',
  ),
  // Lenny: free, with ads, no account needed. Its films and shows on
  // demand; its live channels are already in Lenny's guide.
  PlusStreamingService(
    name: 'Pluto TV',
    tmdbProvider: 300,
    providerName: 'Pluto TV',
    monetization: 'free|ads',
    packages: const ['tv.pluto.android', 'tv.pluto.android.leanback'],
    searchUrl: (t) => 'https://pluto.tv/search/details?query=${_q(t)}',
  ),
  PlusStreamingService(
    name: 'BBC iPlayer',
    tmdbProvider: 38,
    packages: const ['uk.co.bbc.iplayer', 'bbc.iplayer.android'],
    searchUrl: (t) => 'https://www.bbc.co.uk/iplayer/search?q=${_q(t)}',
  ),
  PlusStreamingService(
    name: 'ITVX',
    tmdbProvider: 41,
    packages: const ['air.ITVMobilePlayer', 'com.itv.itvx'],
    searchUrl: (t) => 'https://www.itv.com/watch/search?q=${_q(t)}',
  ),
  PlusStreamingService(
    name: 'Tubi',
    tmdbProvider: 73,
    packages: const ['com.tubitv.ott', 'com.tubitv'],
    searchUrl: (t) => 'https://tubitv.com/search/${Uri.encodeComponent(t)}',
  ),
  PlusStreamingService(
    name: 'Channel 4',
    tmdbProvider: 103,
    packages: const ['com.channel4.ondemand'],
    searchUrl: (t) => 'https://www.channel4.com/search?q=${_q(t)}',
  ),
  PlusStreamingService(
    name: 'Channel 5',
    tmdbProvider: 333,
    packages: const ['com.channel5.my5'],
    searchUrl: (t) => 'https://www.channel5.com/search?q=${_q(t)}',
  ),
  PlusStreamingService(
    name: 'Shudder',
    tmdbProvider: 99,
    packages: const [
      'com.dramafever.shudder.androidtv',
      'com.dramafever.shudder',
    ],
    searchUrl: (t) => 'https://www.shudder.com/search?q=${_q(t)}',
  ),
];

/// Lenny: apps on Home's services row that just open, with no catalogue
/// to browse or Trending row (YouTube).
final plusAppOnlyServices = <PlusStreamingService>[
  PlusStreamingService(
    name: 'YouTube',
    tmdbProvider: 192,
    packages: const [
      'com.google.android.youtube.tv',
      'com.google.android.youtube.googletv',
      'com.amazon.firetv.youtube',
      'com.google.android.youtube',
    ],
    searchUrl: (t) => 'https://www.youtube.com/results?search_query=${_q(t)}',
  ),
];

bool plusIsAppOnly(PlusStreamingService s) => plusAppOnlyServices.contains(s);

/// Every service the Trending tab can show, in its order.
List<PlusStreamingService> get plusTrendingServices => [
  ...plusStreamingServices.values,
  ...plusExtraTrendingServices,
];

/// The service a card came from, by name, for opening its app.
PlusStreamingService? plusStreamingServiceNamed(String? name) {
  for (final service in plusTrendingServices) {
    if (service.name == name) return service;
  }
  for (final service in plusAppOnlyServices) {
    if (service.name == name) return service;
  }
  return null;
}

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// New and popular films and shows on [service] in the viewer's country:
/// films out in the last six months and shows with episodes in the last two,
/// most popular first, films and shows taking turns.
Future<List<AggregatedItem>> loadPlusStreamingRow(
  PlusStreamingService service,
  String apiKey, {
  Dio? dio,
}) async {
  final client =
      dio ??
      Dio(
        BaseOptions(
          baseUrl: 'https://api.themoviedb.org/3',
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
  final region = service.regionOr(deviceCountryCode() ?? 'GB');
  final providerId = await plusProviderId(service, apiKey);
  final now = DateTime.now();
  final common = {
    'api_key': apiKey,
    'watch_region': region,
    'with_watch_providers': '$providerId',
    'with_watch_monetization_types': service.monetization,
    'sort_by': 'popularity.desc',
    'include_adult': 'false',
    'language': 'en-GB',
    'page': 1,
  };

  Future<List<Map<String, dynamic>>> discover(
    String type,
    Map<String, Object> extra,
  ) async {
    try {
      final response = await client.get<Map<String, dynamic>>(
        '/discover/$type',
        queryParameters: {...common, ...extra},
      );
      return [
        for (final result in response.data?['results'] as List? ?? const [])
          if (result is Map<String, dynamic>) result,
      ];
    } catch (e) {
      debugPrint('[PlusStreaming] ${service.name} $type: $e');
      return const [];
    }
  }

  final results = await Future.wait([
    discover('movie', {
      'primary_release_date.gte': _date(now.subtract(const Duration(days: 180))),
      'primary_release_date.lte': _date(now),
    }),
    discover('tv', {
      'air_date.gte': _date(now.subtract(const Duration(days: 60))),
      'air_date.lte': _date(now.add(const Duration(days: 7))),
    }),
  ]);

  AggregatedItem card(Map<String, dynamic> result, bool isTv) {
    final title = (isTv ? result['name'] : result['title']) as String? ?? '';
    final date =
        (isTv ? result['first_air_date'] : result['release_date']) as String?;
    final id = '${result['id']}';
    return AggregatedItem(
      id: id,
      serverId: 'seerr',
      rawData: {
        'Name': title,
        'Type': isTv ? 'Series' : 'Movie',
        'Overview': result['overview'] ?? '',
        'PosterPath': result['poster_path'] ?? '',
        'BackdropPath': result['backdrop_path'] ?? '',
        'ProductionYear': date != null && date.length >= 4
            ? int.tryParse(date.substring(0, 4))
            : null,
        'SeerrMediaType': isTv ? 'tv' : 'movie',
        'CommunityRating': (result['vote_average'] as num?)?.toDouble(),
        'Popularity': (result['popularity'] as num?)?.toDouble(),
        'ProviderIds': {'Tmdb': id},
        'PlusStreamingService': service.name,
      },
    );
  }

  final movies = [for (final r in results[0]) card(r, false)];
  final shows = [for (final r in results[1]) card(r, true)];
  return [
    for (var i = 0; i < movies.length || i < shows.length; i++) ...[
      if (i < shows.length) shows[i],
      if (i < movies.length) movies[i],
    ],
  ];
}

const _platform = MethodChannel('org.moonfin.androidtv/platform');

/// Opens [service]'s app, on a search for [title] where the app takes one.
/// Says how far it got: `search`, `app`, or `missing` when the app isn't
/// installed.
/// Lenny: other names a service's app goes by on the TV's home screen.
const _plusAppNames = <String, List<String>>{
  'Netflix': ['Netflix'],
  'Prime Video': ['Prime Video', 'Amazon Prime Video'],
  'Apple TV': ['Apple TV'],
  'Disney+': ['Disney+', 'Disney Plus'],
  'Tubi': ['Tubi', 'Tubi TV'],
  'ITVX': ['ITVX', 'ITV Hub', 'ITV'],
  'Channel 4': ['Channel 4', 'All 4', 'All4'],
  'Channel 5': ['Channel 5', 'My5', '5'],
  'Shudder': ['Shudder'],
  'YouTube': ['YouTube'],
  'Pluto TV': ['Pluto TV'],
};

final _plusFoundPackages = <String, Future<List<String>>>{};

/// The service's app packages: any app on the TV with its name first (so a
/// different package name for the TV version is still found), then the
/// usual ones.
Future<List<String>> plusServicePackages(PlusStreamingService service) {
  return _plusFoundPackages.putIfAbsent(service.name, () async {
    var found = <String>[];
    if (defaultTargetPlatform == TargetPlatform.android && !kIsWeb) {
      try {
        found = [
          for (final p
              in await _platform.invokeMethod<List<dynamic>>('lennyFindApp', {
                    'names': _plusAppNames[service.name] ?? [service.name],
                  }) ??
                  const [])
            '$p',
        ];
      } catch (_) {}
    }
    return [
      ...found,
      for (final p in service.packages)
        if (!found.contains(p)) p,
    ];
  });
}

const _inBrowserKey = 'lenny_streaming_in_browser';

/// Lenny: whether films and shows on a streaming service open on the
/// service's website in Lenny's browser instead of its app. On unless
/// switched off.
Future<bool> plusStreamingInBrowser() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_inBrowserKey) ?? true;
  } catch (_) {
    return true;
  }
}

Future<void> setPlusStreamingInBrowser(bool v) async =>
    (await SharedPreferences.getInstance()).setBool(_inBrowserKey, v);

Future<String> openPlusStreamingApp(
  PlusStreamingService service,
  String title, {
  bool browser = false,
}) async {
  if (browser || await plusStreamingInBrowser()) {
    final context = appRouter.routerDelegate.navigatorKey.currentContext;
    if (context != null && context.mounted) {
      unawaited(PlusWebScreen.open(context, url: service.searchUrl(title), title: title));
      return 'browser';
    }
  }
  if (defaultTargetPlatform != TargetPlatform.android || kIsWeb) {
    return 'missing';
  }
  try {
    return await _platform.invokeMethod<String>('openStreamingApp', {
          'packages': await plusServicePackages(service),
          'uris': [service.searchUrl(title)],
          'query': title,
        }) ??
        'missing';
  } catch (e) {
    debugPrint('[PlusStreaming] open ${service.name}: $e');
    return 'missing';
  }
}

/// Lenny: opens a service's app at its own home screen.
Future<String> openPlusApp(PlusStreamingService service) async {
  if (defaultTargetPlatform != TargetPlatform.android || kIsWeb) {
    return 'missing';
  }
  try {
    return await _platform.invokeMethod<String>('openStreamingApp', {
          'packages': await plusServicePackages(service),
          'uris': const <String>[],
          'query': '',
        }) ??
        'missing';
  } catch (_) {
    return 'missing';
  }
}

/// Lenny: the streaming services the viewer pays for. Only these get "Watch
/// on" buttons; others are mentioned as "Also on".
const plusMyServiceNames = [
  'Netflix',
  'Prime Video',
  'Apple TV',
  'Disney+',
  'Tubi',
  'BBC iPlayer',
  'ITVX',
  'Channel 4',
  'Channel 5',
  'Pluto TV',
  'Philo',
  'YouTube',
];

/// Which of the viewer's services a TMDB provider is, by its name (TMDB lists
/// "Netflix Standard with Ads", "Amazon Prime Video" and so on).
PlusStreamingService? plusServiceForProvider(String providerName) {
  final n = providerName.toLowerCase();
  if (n.contains('netflix')) return plusStreamingServiceNamed('Netflix');
  if (n.contains('prime video') || n.contains('amazon video')) {
    return plusStreamingServiceNamed('Prime Video');
  }
  if (n.contains('apple tv')) return plusStreamingServiceNamed('Apple TV');
  if (n.contains('disney')) return plusStreamingServiceNamed('Disney+');
  if (n.contains('tubi')) return plusStreamingServiceNamed('Tubi');
  if (n == 'philo') return plusStreamingServiceNamed('Philo');
  if (n.contains('pluto')) return plusStreamingServiceNamed('Pluto TV');
  if (n.contains('itv')) return plusStreamingServiceNamed('ITVX');
  if (n.contains('shudder')) return plusStreamingServiceNamed('Shudder');
  if (n.contains('channel 4') || n == 'all 4' || n.contains('all4')) {
    return plusStreamingServiceNamed('Channel 4');
  }
  if (n.contains('channel 5') || n.contains('my5')) {
    return plusStreamingServiceNamed('Channel 5');
  }
  return null;
}

/// Shown name for a service: Apple's is "Apple TV+" to the viewer.
String plusServiceLabel(PlusStreamingService s) =>
    s.name == 'Apple TV' ? 'Apple TV+' : s.name;
