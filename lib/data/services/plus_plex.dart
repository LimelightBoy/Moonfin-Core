import 'package:get_it/get_it.dart';
import 'package:server_core/server_core.dart';
import 'package:server_plex/server_plex.dart';

import '../offline/connectivity_aware_media_server_client.dart';

/// Lenny: the Plex server behind [client] (or the signed-in one). The app
/// wraps its server in an offline-aware layer, so a plain "is it Plex?"
/// check on the wrapper always says no.
PlexMediaServerClient? plusPlex([MediaServerClient? client]) {
  final c =
      client ??
      (GetIt.instance.isRegistered<MediaServerClient>()
          ? GetIt.instance<MediaServerClient>()
          : null);
  if (c is PlexMediaServerClient) return c;
  if (c is ConnectivityAwareMediaServerClient) {
    final online = c.onlineClient;
    if (online is PlexMediaServerClient) return online;
  }
  return null;
}
