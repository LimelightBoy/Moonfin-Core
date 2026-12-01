import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/aggregated_item.dart';

/// Lenny: favourite titles from the streaming services, kept on the TV, so
/// they sit in the Favourites section with your Plex favourites and your
/// favourite channels.
class PlusFavourites {
  PlusFavourites._();

  static const _key = 'plus_streaming_favourites';

  /// Bumped whenever the list changes.
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);

  static Future<List<AggregatedItem>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return [];
      return [
        for (final e in jsonDecode(raw) as List)
          if (e is Map)
            AggregatedItem(
              id: '${e['id']}',
              serverId: 'seerr',
              rawData: (e['raw'] as Map).cast<String, dynamic>(),
            ),
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<bool> contains(String name, String service) async =>
      (await load()).any((i) => i.id == _id(name, service));

  static String _id(String name, String service) =>
      'fav:$service:${name.toLowerCase()}';

  /// Adds or removes a title. Returns true when it's now a favourite.
  static Future<bool> toggle({
    required String name,
    required String service,
    String type = 'Movie',
    String? poster,
    int? year,
  }) async {
    final list = await load();
    final id = _id(name, service);
    final had = list.any((i) => i.id == id);
    if (had) {
      list.removeWhere((i) => i.id == id);
    } else {
      list.insert(
        0,
        AggregatedItem(
          id: id,
          serverId: 'seerr',
          rawData: {
            'Name': name,
            'Type': type,
            'PosterPath': poster ?? '',
            'ProductionYear': ?year,
            'Subtitle': 'On $service',
            'PlusStreamingService': service,
            'UserData': {'IsFavorite': true},
          },
        ),
      );
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([
        for (final i in list) {'id': i.id, 'raw': i.rawData},
      ]),
    );
    changed.value++;
    return !had;
  }
}
