import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/aggregated_item.dart';
import 'plus_recorder.dart';
import 'plus_tmdb.dart';

/// Lenny: the recordings on the NAS as cards for the Favourites page, with
/// posters looked up on TMDB by the show's name.
class PlusRecordingItems {
  PlusRecordingItems._();

  // A cache only: 'plus_outside_' settings are never backed up or shared.
  static const _posterKey = 'plus_outside_rec_posters';
  static const _videos = ['.ts', '.mp4', '.mkv', '.m2ts', '.mov', '.avi', '.webm'];

  static Future<List<AggregatedItem>> load() async {
    final files = await PlusRecorder.instance.recordings();
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> posters;
    try {
      posters = (jsonDecode(p.getString(_posterKey) ?? '{}') as Map).cast<String, dynamic>();
    } catch (_) {
      posters = {};
    }
    var looked = 0;
    final out = <AggregatedItem>[];
    for (final f in files) {
      final path = '${f['path'] ?? ''}';
      final lower = path.toLowerCase();
      if (!path.contains('/Recordings/') || !_videos.any(lower.endsWith)) continue;
      final rest = path.split('/Recordings/').last.split('/');
      final show = rest.length > 1 ? rest.first : _bare('${f['name'] ?? path}');
      if (!posters.containsKey(show) && looked < 8) {
        looked++;
        posters[show] = await _poster(show) ?? '';
      }
      final modified = (f['modified'] as num?)?.toInt();
      final when = modified == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(modified);
      out.add(
        AggregatedItem(
          id: 'lennyrec:$path',
          serverId: 'seerr',
          rawData: {
            'Name': rest.length > 1 ? '$show: ${_bare('${f['name']}')}' : show,
            'Type': 'Video',
            'PosterPath': posters[show] ?? '',
            'ProductionYear': ?when?.year,
            'LennyRecordingPath': path,
            'LennyRecordingName': '${f['name'] ?? show}',
          },
        ),
      );
    }
    await p.setString(_posterKey, jsonEncode(posters));
    return out;
  }

  static String _bare(String name) {
    final dot = name.lastIndexOf('.');
    return (dot > 0 ? name.substring(0, dot) : name).replaceAll('_', ' ').trim();
  }

  static Future<String?> _poster(String show) async {
    try {
      final r = await PlusTmdb.instance.searchMulti(show);
      for (final hit in (r?['results'] as List? ?? const [])) {
        if (hit is Map && hit['poster_path'] is String) return hit['poster_path'] as String;
      }
    } catch (_) {}
    return null;
  }
}
