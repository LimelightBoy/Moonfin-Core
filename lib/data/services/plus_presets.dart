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
  });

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

  String get url =>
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
  ),
  PlusPreset(
    'Pluto TV',
    'UK channels, with TV guide',
    'uk_pluto',
    guideService: 'PlutoTV',
    region: 'gb',
  ),
  PlusPreset(
    'Samsung TV Plus',
    'UK channels, with TV guide',
    'uk_samsung',
    guideService: 'SamsungTVPlus',
    region: 'gb',
  ),
  PlusPreset('Rakuten TV', 'UK channels', 'uk_rakuten'),
];

const plusUsPresets = [
  PlusPreset('Tubi', 'US channels, may not play outside the US', 'us_tubi'),
  PlusPreset(
    'Xumo Play',
    'US channels, the same ones behind Google TV Freeplay',
    'us_xumo',
  ),
  PlusPreset(
    'The Roku Channel',
    'US channels with TV guide, may not play outside the US',
    'us_roku',
    guideService: 'Roku',
  ),
  PlusPreset(
    'Pluto TV (US)',
    'US channels with TV guide, may not play outside the US',
    'us_pluto',
    guideService: 'PlutoTV',
    region: 'us',
  ),
  PlusPreset(
    'Samsung TV Plus (US)',
    'US channels with TV guide, may not play outside the US',
    'us_samsung',
    guideService: 'SamsungTVPlus',
    region: 'us',
  ),
  PlusPreset('TCL Channel', 'US channels, may not play outside the US', 'us_tcl'),
];

const plusPresets = [...plusUkPresets, ...plusUsPresets];

/// A saved playlist that is one of the presets, given the preset's current
/// guide and channel list, so lists switched on before guides existed get
/// them too.
PlexIptvPlaylist withPlusPresetGuide(PlexIptvPlaylist playlist) {
  for (final preset in plusPresets) {
    if (preset.url == playlist.url) return preset.playlist;
  }
  return playlist;
}
