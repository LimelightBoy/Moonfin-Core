import 'package:server_plex/server_plex.dart';

/// A free channel list Moonfin Plus offers with one switch.
class PlusPreset {
  const PlusPreset(
    this.name,
    this.note,
    this.file, {
    this.guideService,
    this.region,
    this.onlyHosts = const [],
    this.country,
    this.customUrl,
  });

  /// A list kept somewhere other than iptv-org's streams folder.
  final String? customUrl;

  final String name;
  final String note;

  /// The list's file in iptv-org's community playlists.
  final String file;

  /// The folder in Matt Huisman's published guides (PlutoTV, SamsungTVPlus,
  /// Roku) with this service's TV guide and channel genres.
  final String? guideService;

  /// The guide's region file, `gb` or `us`. Null for a guide with only one.
  final String? region;

  /// Keeps only streams from these hosts, like the broadcaster's own.
  final List<String> onlyHosts;

  /// Where the channels come from, when a channel doesn't say.
  final String? country;

  String get url =>
      customUrl ??
      'https://raw.githubusercontent.com/iptv-org/iptv/master/streams/$file.m3u';

  static const _guides =
      'https://raw.githubusercontent.com/matthuisman/i.mjh.nz/master';

  String? get epg => guideService == null
      ? null
      : '$_guides/$guideService/${region ?? 'all'}.xml.gz';

  String? get meta =>
      guideService == null ? null : '$_guides/$guideService/.channels.json.gz';

  PlexIptvPlaylist get playlist => PlexIptvPlaylist(
    name: name,
    url: url,
    epg: epg,
    meta: meta,
    region: region,
    onlyHosts: onlyHosts,
    country: country ?? region,
  );
}

const plusUkPresets = [
  // Only the BBC's own servers, not copies hosted elsewhere. Watching live
  // BBC channels needs a TV licence.
  PlusPreset(
    'BBC channels',
    'BBC One, Two, Three, Four, News and more, from the BBC. Needs a TV licence',
    'uk_bbc',
    onlyHosts: ['akamaized.net', 'bbci.co.uk'],
    country: 'gb',
  ),
  PlusPreset(
    'Samsung TV Plus',
    'UK channels, with TV guide',
    'uk_samsung',
    guideService: 'SamsungTVPlus',
    region: 'gb',
  ),
  PlusPreset('Rakuten TV', 'UK channels', 'uk_rakuten', country: 'gb'),
];

const plusUsPresets = [
  PlusPreset(
    'Tubi',
    'US channels, may not play outside the US',
    'us_tubi',
    country: 'us',
  ),
  PlusPreset(
    'Xumo Play',
    'US channels, the same ones behind Google TV Freeplay',
    'us_xumo',
    country: 'us',
  ),
  PlusPreset(
    'The Roku Channel',
    'US channels with TV guide, may not play outside the US',
    'us_roku',
    guideService: 'Roku',
    country: 'us',
  ),
  PlusPreset(
    'Samsung TV Plus (US)',
    'US channels with TV guide, may not play outside the US',
    'us_samsung',
    guideService: 'SamsungTVPlus',
    region: 'us',
  ),
  PlusPreset(
    'TCL Channel',
    'US channels, may not play outside the US',
    'us_tcl',
    country: 'us',
  ),
];

/// Lenny: channel lists by type, from iptv-org's category playlists, plus
/// Free-TV's list of free-to-air channels from official sources.
const plusTypePresets = [
  PlusPreset('Movies', 'Film channels', 'cat_movies',
      customUrl: 'https://iptv-org.github.io/iptv/categories/movies.m3u'),
  PlusPreset('Documentary', 'Documentary channels', 'cat_documentary',
      customUrl: 'https://iptv-org.github.io/iptv/categories/documentary.m3u'),
  PlusPreset('Comedy', 'Comedy channels', 'cat_comedy',
      customUrl: 'https://iptv-org.github.io/iptv/categories/comedy.m3u'),
  PlusPreset('News', 'News channels', 'cat_news',
      customUrl: 'https://iptv-org.github.io/iptv/categories/news.m3u'),
  PlusPreset('Sports', 'Sports channels', 'cat_sports',
      customUrl: 'https://iptv-org.github.io/iptv/categories/sports.m3u'),
  PlusPreset('Kids', 'Children\'s channels', 'cat_kids',
      customUrl: 'https://iptv-org.github.io/iptv/categories/kids.m3u'),
  PlusPreset(
    'Free-TV',
    'Free-to-air channels from official sources, checked by the Free-TV project',
    'free_tv',
    customUrl:
        'https://raw.githubusercontent.com/Free-TV/IPTV/master/playlist.m3u8',
  ),
];

/// Pluto TV, rebuilt: Lenny asks Pluto for its own session from the TV, so
/// the channels are the ones Pluto shows in the UK, and the listings come
/// from Matt Huisman's Pluto guide, which uses Pluto's own channel ids.
const plusPlutoPresets = [
  PlusPreset('Pluto TV', 'Free channels from Pluto, with TV guide', 'pluto',
      guideService: 'PlutoTV', region: 'gb', customUrl: 'lenny-pluto:gb'),
];

/// What the check on the last update found, from the file the build writes:
/// lists that no longer load, and whether Pluto TV works again.
class PlusPresetStatus {
  static Set<String> dead = const {};
  static bool plutoWorks = false;
  static String? checkedAt;

  static void load(Map<String, dynamic> json) {
    dead = {for (final u in json['dead'] as List? ?? const []) '$u'};
    plutoWorks = json['plutoWorks'] == true;
    checkedAt = json['checkedAt'] as String?;
  }

  static List<PlusPreset> live(List<PlusPreset> presets) => [
    for (final preset in presets)
      if (!dead.contains(preset.url)) preset,
  ];
}

List<PlusPreset> get plusPresets => [
  ...plusUkPresets,
  ...plusUsPresets,
  ...plusTypePresets,
  ...plusPlutoPresets,
];

/// Lists that stopped working and are dropped from saved playlists: Pluto TV
/// while it needs a signed-in account, and any list the update check found
/// gone.
bool isRetiredPlusPreset(PlexIptvPlaylist playlist) =>
    PlusPresetStatus.dead.contains(playlist.url) ||
    // The old Pluto lists, replaced by Lenny's own.
    playlist.url.endsWith('/uk_pluto.m3u') ||
    playlist.url.endsWith('/us_pluto.m3u');

/// A saved playlist that is one of the presets, given the preset's current
/// guide and channel list, so lists switched on before guides existed get
/// them too.
PlexIptvPlaylist withPlusPresetGuide(PlexIptvPlaylist playlist) {
  for (final preset in plusPresets) {
    if (preset.url == playlist.url) return preset.playlist;
  }
  return playlist;
}
