import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:server_core/server_core.dart';

/// Moonfin Plus: a console the Google Drive games recognise, by folder name.
class PlusConsole {
  const PlusConsole(
    this.id,
    this.name,
    this.names,
    this.extensions,
    this.thumbnailSystem,
  );

  /// The EmulatorJS system core, which the app's native player maps to a
  /// libretro core: `snes` to snes9x, `segaMD` to Genesis Plus GX.
  final String id;
  final String name;

  /// Folder names that mean this console, lower case with spaces and dashes
  /// taken out.
  final List<String> names;
  final List<String> extensions;

  /// The console's folder in the libretro thumbnails collection.
  final String thumbnailSystem;
}

const plusConsoles = [
  PlusConsole(
    'snes',
    'Super Nintendo',
    ['snes', 'supernintendo', 'supernintendoroms', 'snesroms', 'superfamicom'],
    ['smc', 'sfc', 'swc', 'fig', 'zip'],
    'Nintendo - Super Nintendo Entertainment System',
  ),
  PlusConsole(
    'segaMD',
    'Sega Genesis',
    ['genesis', 'segagenesis', 'megadrive', 'segamegadrive', 'genesisroms'],
    ['bin', 'md', 'gen', 'smd', 'zip'],
    'Sega - Mega Drive - Genesis',
  ),
  PlusConsole(
    'nes',
    'NES',
    ['nes', 'nintendo', 'famicom', 'nesroms'],
    ['nes', 'zip'],
    'Nintendo - Nintendo Entertainment System',
  ),
  PlusConsole(
    'gba',
    'Game Boy Advance',
    ['gba', 'gameboyadvance'],
    ['gba', 'zip'],
    'Nintendo - Game Boy Advance',
  ),
  PlusConsole(
    'gb',
    'Game Boy',
    ['gb', 'gameboy', 'gbc', 'gameboycolor'],
    ['gb', 'gbc', 'zip'],
    'Nintendo - Game Boy',
  ),
];

PlusConsole? plusConsoleForFolder(String folderName) {
  final key = folderName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  for (final console in plusConsoles) {
    if (console.names.contains(key)) return console;
  }
  // "Super Nintendo Roms", "My Genesis games" and the like.
  for (final console in plusConsoles) {
    if (console.names.any((n) => n.length > 3 && key.contains(n))) {
      return console;
    }
  }
  return null;
}

/// A file or folder in a shared Google Drive folder.
class PlusDriveEntry {
  const PlusDriveEntry(this.id, this.name, {required this.isFolder});

  final String id;
  final String name;
  final bool isFolder;
}

/// The id in a Google Drive folder link, or the text itself when it already
/// is one.
String? plusDriveFolderId(String linkOrId) {
  final text = linkOrId.trim();
  final match = RegExp(r'folders/([\w-]{10,})').firstMatch(text) ??
      RegExp(r'[?&]id=([\w-]{10,})').firstMatch(text);
  if (match != null) return match.group(1);
  return RegExp(r'^[\w-]{10,}$').hasMatch(text) ? text : null;
}

String _unescape(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&#39;', "'")
    .replaceAll('&quot;', '"')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>');

/// The entries Google Drive's embedded folder page lists for a folder shared
/// with anyone who has the link. No sign-in or API key is needed for that.
List<PlusDriveEntry> parseDriveFolderPage(String html) {
  final entries = <PlusDriveEntry>[];
  final entry = RegExp(
    r'<div class="flip-entry" id="entry-([\w-]+)".*?<a href="([^"]*)".*?<div class="flip-entry-title">(.*?)</div>',
    dotAll: true,
  );
  for (final m in entry.allMatches(html)) {
    entries.add(
      PlusDriveEntry(
        m.group(1)!,
        _unescape(m.group(3)!.trim()),
        isFolder: m.group(2)!.contains('/folders/'),
      ),
    );
  }
  return entries;
}

/// Moonfin Plus: retro games from the user's own Google Drive folders, played
/// with the app's built-in emulators, without the Moonbase server.
///
/// Each folder is either a console's folder ("Genesis", "Super Nintendo
/// Roms") or a folder of console folders. The folders need sharing as
/// "anyone with the link"; the app only ever reads them. Saves stay on the
/// device.
class PlusDriveGamesApi extends GamesApi {
  PlusDriveGamesApi(this._folders, {Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 60),
            ),
          );

  static const libraryId = 'plus-games';
  static const libraryName = 'Games';

  /// The folder links or ids the user added.
  final List<String> Function() _folders;
  final Dio _dio;

  ({DateTime at, Future<Map<PlusConsole, List<PlusDriveEntry>>> games})?
  _cache;

  Future<List<PlusDriveEntry>> _list(String folderId) async {
    final response = await _dio.get<String>(
      'https://drive.google.com/embeddedfolderview',
      queryParameters: {'id': folderId},
      options: Options(responseType: ResponseType.plain),
    );
    return parseDriveFolderPage(response.data ?? '');
  }

  /// Every game by console, read again after ten minutes.
  Future<Map<PlusConsole, List<PlusDriveEntry>>> _games() {
    final cached = _cache;
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 10)) {
      return cached.games;
    }
    final games = _scan();
    _cache = (at: DateTime.now(), games: games);
    games.catchError((Object _) {
      _cache = null;
      return <PlusConsole, List<PlusDriveEntry>>{};
    });
    return games;
  }

  Future<Map<PlusConsole, List<PlusDriveEntry>>> _scan() async {
    final byConsole = <PlusConsole, List<PlusDriveEntry>>{};
    void addFiles(PlusConsole console, List<PlusDriveEntry> entries) {
      for (final file in entries) {
        if (file.isFolder) continue;
        final dot = file.name.lastIndexOf('.');
        final ext = dot < 0 ? '' : file.name.substring(dot + 1).toLowerCase();
        if (!console.extensions.contains(ext)) continue;
        (byConsole[console] ??= []).add(file);
      }
    }

    for (final link in _folders()) {
      final id = plusDriveFolderId(link);
      if (id == null) continue;
      try {
        final entries = await _list(id);
        // A console's own folder: its name comes from the page title, so
        // look at what's inside instead, then at subfolders.
        final consoleFolders = [
          for (final e in entries)
            if (e.isFolder)
              if (plusConsoleForFolder(e.name) case final console?)
                (e, console),
        ];
        for (final (folder, console) in consoleFolders) {
          addFiles(console, await _list(folder.id));
        }
        if (consoleFolders.isEmpty) {
          final console = _guessConsole(link, entries);
          if (console != null) addFiles(console, entries);
        }
      } catch (e) {
        debugPrint('[PlusGames] $link: $e');
      }
    }
    for (final list in byConsole.values) {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    _remember(byConsole);
    return byConsole;
  }

  /// A console folder's console, from a "#genesis" style hint on its link,
  /// else from the files' extensions.
  PlusConsole? _guessConsole(String link, List<PlusDriveEntry> entries) {
    final hint = link.contains('#') ? link.split('#').last : '';
    if (hint.isNotEmpty) {
      final console = plusConsoleForFolder(hint);
      if (console != null) return console;
    }
    final counts = <PlusConsole, int>{};
    for (final e in entries) {
      final dot = e.name.lastIndexOf('.');
      if (dot < 0) continue;
      final ext = e.name.substring(dot + 1).toLowerCase();
      if (ext == 'zip') continue;
      for (final console in plusConsoles) {
        if (console.extensions.contains(ext)) {
          counts[console] = (counts[console] ?? 0) + 1;
        }
      }
    }
    if (counts.isEmpty) return null;
    return (counts.entries.toList()..sort((a, b) => b.value - a.value))
        .first
        .key;
  }

  static String _stem(String fileName) {
    final dot = fileName.lastIndexOf('.');
    return dot > 0 ? fileName.substring(0, dot) : fileName;
  }

  GameSummary _summary(PlusConsole console, PlusDriveEntry file) =>
      GameSummary(
        id: file.id,
        title: _stem(file.name),
        system: console.id,
        core: console.id,
        fileName: file.name,
      );

  Future<(PlusConsole, PlusDriveEntry)?> _find(String gameId) async {
    for (final MapEntry(key: console, value: files) in (await _games()).entries) {
      for (final file in files) {
        if (file.id == gameId) return (console, file);
      }
    }
    return null;
  }

  @override
  Future<List<GameLibrary>> getLibraries() async => const [
    GameLibrary(id: libraryId, name: libraryName),
  ];

  @override
  Future<List<GameSystem>> getSystems(String libraryId) async => [
    for (final MapEntry(key: console, value: files) in (await _games()).entries)
      GameSystem(
        id: console.id,
        name: console.name,
        core: console.id,
        gameCount: files.length,
      ),
  ];

  @override
  Future<List<GameSummary>> getGames(String libraryId, {String? system}) async =>
      [
        for (final MapEntry(key: console, value: files)
            in (await _games()).entries)
          if (system == null || system == console.id)
            for (final file in files) _summary(console, file),
      ];

  @override
  Future<List<RecentGame>> getRecentGames(
    String libraryId, {
    bool released = false,
    int limit = 16,
  }) async => const [];

  @override
  Future<GameDetail?> getGame(String libraryId, String gameId) async {
    final found = await _find(gameId);
    if (found == null) return null;
    final (console, file) = found;
    return GameDetail(
      id: file.id,
      title: _stem(file.name),
      system: console.id,
      core: console.id,
      fileName: file.name,
      sizeBytes: 0,
      bios: const [],
    );
  }

  @override
  Future<GameDetail?> setGameCoreOverride(
    String libraryId,
    String gameId, {
    String? core,
  }) => getGame(libraryId, gameId);

  @override
  Future<GameDetail?> setGameBackendOverride(
    String libraryId,
    String gameId, {
    String? backend,
  }) => getGame(libraryId, gameId);

  /// Box art from the libretro thumbnails collection, matched on the file's
  /// name. Names that don't match it simply show no art.
  @override
  String thumbUrl({
    required String libraryId,
    required String gameId,
    String kind = 'boxart',
  }) {
    final found = _thumbs[gameId];
    if (found == null) return '';
    final folder = switch (kind) {
      'snap' => 'Named_Snaps',
      'title' => 'Named_Titles',
      _ => 'Named_Boxarts',
    };
    final name = _stem(
      found.$2,
    ).replaceAll(RegExp(r'[&*/:`<>?\\|]'), '_');
    return 'https://thumbnails.libretro.com/'
        '${Uri.encodeComponent(found.$1.thumbnailSystem)}/$folder/'
        '${Uri.encodeComponent(name)}.png';
  }

  /// Console and file name by game id, filled as games are listed, since
  /// [thumbUrl] can't wait for a lookup.
  final Map<String, (PlusConsole, String)> _thumbs = {};

  void _remember(Map<PlusConsole, List<PlusDriveEntry>> games) {
    for (final MapEntry(key: console, value: files) in games.entries) {
      for (final file in files) {
        _thumbs[file.id] = (console, file.name);
      }
    }
  }

  /// The EmulatorJS web player needs the Moonbase server, so these games
  /// always play in the app's native emulator.
  @override
  String playerUrl({
    required String libraryId,
    required String gameId,
    required String core,
    String? romFileName,
    String? biosId,
    String? gameName,
    bool includeSaveUrl = false,
    String? saveId,
    bool includeSramUrl = false,
  }) => 'about:blank';

  @override
  Future<void> downloadRom(
    String libraryId,
    String gameId,
    String destPath, {
    void Function(int received, int total)? onProgress,
  }) async {
    await _dio.download(
      'https://drive.usercontent.google.com/download',
      destPath,
      queryParameters: {'id': gameId, 'export': 'download', 'confirm': 't'},
      onReceiveProgress: onProgress,
    );
    // A file Drive won't hand over comes back as a web page instead.
    final file = File(destPath);
    final head = await file.openRead(0, 64).expand((b) => b).toList();
    final start = String.fromCharCodes(head).toLowerCase();
    if (start.contains('<!doctype html') || start.contains('<html')) {
      await file.delete();
      throw StateError(
        "Google Drive didn't send the game. Check the folder is shared with "
        'anyone who has the link.',
      );
    }
  }

  @override
  Future<void> downloadBios(
    String libraryId,
    String biosId,
    String destPath,
  ) async {}

  Future<File> _saveFile(String gameId, String kind) async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/plus_game_saves',
    );
    await dir.create(recursive: true);
    final safe = gameId.replaceAll(RegExp(r'[^\w.-]'), '_');
    return File('${dir.path}/${kind}_$safe');
  }

  @override
  Future<List<int>?> getSave(String gameId, {String kind = 'state'}) async {
    final file = await _saveFile(gameId, kind);
    return await file.exists() ? await file.readAsBytes() : null;
  }

  @override
  Future<void> putSave(
    String gameId,
    List<int> data, {
    String kind = 'state',
  }) async {
    final file = await _saveFile(gameId, kind);
    await file.writeAsBytes(data, flush: true);
  }

  /// Lists the folders now, so the first screen and box art are ready.
  Future<void> warmUp() async => _remember(await _games());
}
