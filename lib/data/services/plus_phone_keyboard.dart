import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'plus_companion.dart';
import 'plus_device_copy.dart';
import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../preference/user_preferences.dart';

/// Lenny: type into the TV from a phone on the same Wi-Fi. The TV serves a
/// small web page; whatever is typed there goes straight into the text box
/// whose on-screen keyboard is open.
class PlusPhoneKeyboard {
  PlusPhoneKeyboard._();

  static final instance = PlusPhoneKeyboard._();

  /// A fixed port, so a bookmarked page keeps working after a restart.
  static const port = 8770;

  /// A random path, so only someone who scanned the code can type. Kept on
  /// the TV, so a page saved to a phone's Home Screen still works after
  /// Lenny restarts.
  String _token = _randomToken();
  static const _tokenKey = 'lenny_phone_token';
  HttpServer? _server;

  /// The page's address, once the server is up and the TV has a LAN address.
  final ValueNotifier<String?> url = ValueNotifier<String?>(null);

  /// Lenny: the phone page for adding a playlist or a website, sent here as
  /// `{kind, name, url, guide}`. Settings listens while its QR code shows.
  final StreamController<Map<String, String>> added =
      StreamController<Map<String, String>>.broadcast();

  /// The add page's address for [kind] (`playlist` or `website`).
  String? addUrl(String kind) =>
      url.value == null ? null : '${url.value}/add?kind=$kind';

  /// Lenny: the phone companion's address.
  String? get companionUrl => url.value == null ? null : '${url.value}/c/';

  /// Lenny: the phone page for the NAS details (address, login, folders).
  String? get nasUrl => url.value == null ? null : '${url.value}/nas';

  Future<void> start() async {
    // Lenny: on an iPhone you already have a keyboard, so no "type from your
    // phone" code or server.
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    if (_server != null || kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_tokenKey);
      if (saved != null && RegExp(r'^[a-z2-9]{8}$').hasMatch(saved)) {
        _token = saved;
      } else {
        await prefs.setString(_tokenKey, _token);
      }
    } catch (_) {}
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    } catch (_) {
      // Taken by something else: a random port still works for the QR code.
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      } catch (e) {
        debugPrint('[PhoneKeyboard] could not start: $e');
        return;
      }
    }
    _server!.listen((request) => unawaited(_handle(request)));
    FocusManager.instance.addListener(_focusChanged);
    CustomTVTextField.keyboardCompanion = (_) => const PlusPhoneKeyboardCard();
    await refreshAddress();
  }

  /// Lenny: a text box on a website in Lenny's browser, while it has focus.
  /// Set by the browser; the phone page types into it.
  final ValueNotifier<PlusWebField?> webField = ValueNotifier<PlusWebField?>(null);

  /// A text box that isn't one of Lenny's TV text boxes (search, and the
  /// like) is being typed in, so the QR code shows over the app.
  final ValueNotifier<bool> plainFieldOpen = ValueNotifier<bool>(false);

  static EditableTextState? _plainField() {
    if (CustomTVTextField.activeField.value != null) return null;
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null || !context.mounted) return null;
    return context.findAncestorStateOfType<EditableTextState>();
  }

  void _focusChanged() {
    final open = _plainField() != null;
    if (plainFieldOpen.value != open) plainFieldOpen.value = open;
  }

  /// Looks up the TV's address on the home network again, since it can
  /// change after the Wi-Fi drops.
  Future<void> refreshAddress() async {
    final server = _server;
    if (server == null) return;
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (_isPrivate(address.rawAddress)) {
            url.value = 'http://${address.address}:${server.port}/$_token';
            return;
          }
        }
      }
    } catch (_) {}
    url.value = null;
  }

  static bool _isPrivate(List<int> ip) =>
      ip[0] == 10 ||
      (ip[0] == 172 && ip[1] >= 16 && ip[1] <= 31) ||
      (ip[0] == 192 && ip[1] == 168);

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final path = request.uri.path;
      // Lenny: another device on the Wi-Fi asking to copy the settings.
      if (await PlusDeviceCopy.serve(request)) {
        // answered
      } else if (path == '/$_token' && request.method == 'GET') {
        response
          ..headers.contentType = ContentType.html
          ..write(_page);
      } else if (path == '/$_token/nas' && request.method == 'GET') {
        response
          ..headers.contentType = ContentType.html
          ..write(_nasPage);
      } else if (path == '/$_token/nas' && request.method == 'POST') {
        final body = await utf8.decodeStream(request).timeout(
          const Duration(seconds: 5),
        );
        final json = body.length > 4000 ? null : jsonDecode(body);
        if (json is! Map || '${json['host'] ?? ''}'.trim().isEmpty) {
          response.statusCode = HttpStatus.badRequest;
        } else {
          added.add({
            'kind': 'nas',
            for (final k in const ['host', 'user', 'pass', 'share', 'folder'])
              k: '${json[k] ?? ''}',
          });
        }
      } else if (path == '/$_token/add' && request.method == 'GET') {
        final kind = switch (request.uri.queryParameters['kind']) {
          'website' => 'website',
          'tmdb' => 'tmdb',
          _ => 'playlist',
        };
        response
          ..headers.contentType = ContentType.html
          ..write(_addPage.replaceAll('__KIND__', kind));
      } else if (path == '/$_token/add' && request.method == 'POST') {
        final body = await utf8.decodeStream(request).timeout(
          const Duration(seconds: 5),
        );
        if (body.length > 8000) {
          response.statusCode = HttpStatus.requestEntityTooLarge;
        } else {
          final json = jsonDecode(body) as Map;
          final link = '${json['url'] ?? ''}'.trim();
          if (json['kind'] == 'tmdb') {
            // Lenny: the TMDB key, saved straight away.
            final key = link.replaceAll(RegExp(r'\s'), '');
            if (!RegExp(r'^[A-Za-z0-9._-]{16,400}$').hasMatch(key)) {
              response.statusCode = HttpStatus.badRequest;
            } else {
              final prefs = GetIt.instance<UserPreferences>();
              await prefs.set(UserPreferences.tmdbApiKey, key);
              added.add({'kind': 'tmdb', 'name': 'TMDB', 'url': key, 'guide': ''});
            }
          }
          final uri = Uri.tryParse(link);
          if (json['kind'] == 'tmdb') {
            // Handled above.
          } else if (uri == null ||
              !(uri.scheme == 'http' || uri.scheme == 'https')) {
            response.statusCode = HttpStatus.badRequest;
          } else {
            added.add({
              'kind': '${json['kind'] ?? 'playlist'}',
              'name': '${json['name'] ?? ''}'.trim(),
              'url': link,
              'guide': '${json['guide'] ?? ''}'.trim(),
            });
          }
        }
      } else if (path == '/$_token/c' || path.startsWith('/$_token/c/')) {
        // Lenny: the phone companion.
        await PlusCompanion.handle(request, path.substring('/$_token/c'.length), url.value ?? '/$_token');
      } else if (path == '/$_token/state' && request.method == 'GET') {
        final field = CustomTVTextField.activeField.value;
        final plain = field == null ? _plainField() : null;
        final plainSecret = plain?.widget.obscureText ?? false;
        final web = field == null && plain == null ? webField.value : null;
        response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode(web != null ? {
              'open': true,
              'password': web.password,
              'text': web.password ? '' : web.text,
            } : {
              'open': field != null || plain != null,
              'password': field?.isPassword ?? plainSecret,
              'text': field != null
                  ? (field.isPassword ? '' : field.currentText)
                  : (plain == null || plainSecret
                        ? ''
                        : plain.textEditingValue.text),
            }),
          );
      } else if (path == '/$_token/type' && request.method == 'POST') {
        final body = await utf8.decodeStream(request).timeout(
          const Duration(seconds: 5),
        );
        if (body.length > 4000) {
          response.statusCode = HttpStatus.requestEntityTooLarge;
        } else {
          final json = jsonDecode(body) as Map;
          final field = CustomTVTextField.activeField.value;
          final plain = field == null ? _plainField() : null;
          final text = json['text'];
          if (field != null) {
            if (text is String) field.remoteSetText(text);
            if (json['submit'] == true) field.remoteSubmit();
          } else if (plain != null) {
            if (text is String) {
              plain.userUpdateTextEditingValue(
                TextEditingValue(
                  text: text,
                  selection: TextSelection.collapsed(offset: text.length),
                ),
                SelectionChangedCause.keyboard,
              );
            }
            if (json['submit'] == true) {
              plain.performAction(
                plain.widget.textInputAction ?? TextInputAction.done,
              );
            }
          } else if (webField.value != null) {
            final web = webField.value!;
            if (text is String) {
              web.text = text;
              web.setText(text);
            }
            if (json['submit'] == true) web.submit();
          } else {
            response.statusCode = HttpStatus.conflict;
          }
        }
      } else {
        response.statusCode = HttpStatus.notFound;
        // Lenny: an old saved link (from before the link stayed the same)
        // says so, instead of a blank white page.
        if (request.method == 'GET' && !path.contains('/api/')) {
          response
            ..headers.contentType = ContentType.html
            ..write(_oldLinkPage);
        }
      }
    } catch (_) {
      response.statusCode = HttpStatus.badRequest;
    }
    await response.close();
  }

  static const _oldLinkPage = '<!doctype html><html><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width,initial-scale=1"><title>Lenny</title></head>'
      '<body style="margin:0;font-family:-apple-system,system-ui,sans-serif;background:#16121F;color:#fff;padding:32px 24px">'
      '<h2 style="margin:40px 0 12px">This Lenny link is out of date</h2>'
      '<p style="color:#B8AFCB;line-height:1.5">On the TV, open Quick settings, choose Phone companion and scan the new code. '
      'Then add that page to your Home Screen again. The new link keeps working after Lenny restarts.</p></body></html>';

  static String _randomToken() {
    final r = Random.secure();
    const chars = 'abcdefghijkmnpqrstuvwxyz23456789';
    return List.generate(8, (_) => chars[r.nextInt(chars.length)]).join();
  }

  static const _nasPage = '''<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Your NAS</title>
<style>
body{margin:0;font-family:-apple-system,system-ui,sans-serif;background:#14110f;color:#fff;padding:24px}
h1{font-size:22px;margin:0 0 6px}p{color:#bfb8b2;margin:0 0 18px}
label{display:block;font-size:14px;margin:14px 0 6px;color:#ece7e2}
input{width:100%;box-sizing:border-box;font-size:17px;padding:12px;border-radius:10px;border:1px solid #4a403b;background:#28221f;color:#fff}
button{margin-top:22px;width:100%;font-size:17px;font-weight:600;padding:14px;border:0;border-radius:999px;background:#A06CF0;color:#14110f}
#done{margin-top:16px;color:#7ed98f}
</style></head><body>
<h1>Your NAS</h1><p>Fill these in and press Save and test. Your TV saves them and checks it can reach the NAS.</p>
<label for="host">NAS address, like 192.168.1.45</label><input id="host" inputmode="url" autocapitalize="off" autocomplete="off">
<label for="user">NAS username</label><input id="user" autocapitalize="off" autocomplete="off">
<label for="pass">NAS password</label><input id="pass" type="password" autocomplete="off">
<label for="share">Shared folder name, like video</label><input id="share" autocapitalize="off" autocomplete="off">
<label for="folder">Folder inside it for Lenny</label><input id="folder" autocapitalize="off" autocomplete="off" placeholder="Lenny">
<button id="send">Save and test</button><div id="done"></div>
<script>
document.getElementById('send').onclick=async()=>{
 const v=k=>document.getElementById(k).value;
 const r=await fetch(location.pathname,{method:'POST',body:JSON.stringify({host:v('host'),user:v('user'),pass:v('pass'),share:v('share'),folder:v('folder')})});
 document.getElementById('done').textContent=r.ok?'Sent. Your TV is saving and testing it now.':'Fill in the NAS address first.';
};
</script></body></html>''';

  static const _addPage = '''<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Add to Lenny</title>
<style>
body{margin:0;font-family:-apple-system,system-ui,sans-serif;background:#14110f;color:#fff;padding:24px}
h1{font-size:22px;margin:0 0 6px}p{color:#bfb8b2;margin:0 0 18px}
label{display:block;font-size:14px;margin:14px 0 6px;color:#ece7e2}
input{width:100%;box-sizing:border-box;font-size:17px;padding:12px;border-radius:10px;border:1px solid #4a403b;background:#28221f;color:#fff}
button{margin-top:22px;width:100%;font-size:17px;font-weight:600;padding:14px;border:0;border-radius:999px;background:#A06CF0;color:#14110f}
#done{margin-top:16px;color:#7ed98f}
</style></head><body>
<h1 id="h"></h1><p id="p"></p>
<label for="name">Name</label><input id="name" autocomplete="off">
<label for="url">Link</label><input id="url" inputmode="url" autocapitalize="off" autocomplete="off" placeholder="https://">
<div id="g"><label for="guide">TV guide link (optional)</label><input id="guide" inputmode="url" autocapitalize="off" autocomplete="off" placeholder="https://"></div>
<button id="send">Add to Lenny</button><div id="done"></div>
<script>
const kind='__KIND__';
document.getElementById('h').textContent=kind==='website'?'Add a website':kind==='tmdb'?'Your TMDB key':'Add a playlist';
document.getElementById('p').textContent=kind==='website'?'It shows as a tile on your Lenny Home screen.':kind==='tmdb'?'Paste the API Key from themoviedb.org (Settings, API). It is saved on your TV straight away.':'Paste the playlist link, and its guide link if it has one.';
if(kind!=='playlist')document.getElementById('g').style.display='none';
if(kind==='tmdb'){document.getElementById('name').style.display='none';document.querySelector('label[for=name]').style.display='none';document.querySelector('label[for=url]').textContent='API key';document.getElementById('url').placeholder='';document.getElementById('send').textContent='Save key';}
document.getElementById('send').onclick=async()=>{
 const body={kind,name:document.getElementById('name').value,url:document.getElementById('url').value,guide:document.getElementById('guide').value};
 const r=await fetch(location.pathname,{method:'POST',body:JSON.stringify(body)});
 document.getElementById('done').textContent=r.ok?(kind==='tmdb'?'Saved on your TV.':'Added. Check your TV.'):(kind==='tmdb'?'That key does not look right. Copy the API Key again.':'That link does not look right. It needs to start with http:// or https://');
 if(r.ok){document.getElementById('url').value='';document.getElementById('guide').value='';document.getElementById('name').value='';}
};
</script></body></html>''';

  static const _page = '''<!doctype html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Lenny keyboard</title>
<style>
body{font-family:system-ui,sans-serif;background:#14213d;color:#fff;margin:0;padding:24px}
h1{font-size:22px;margin:0 0 6px}p{color:#c9d3ea;margin:0 0 18px}
input{width:100%;box-sizing:border-box;font-size:22px;padding:14px;border-radius:12px;border:0}
button{margin-top:14px;width:100%;font-size:20px;padding:14px;border:0;border-radius:12px;background:#A06CF0;color:#14213d;font-weight:600}
#s{margin-top:14px;font-size:15px;color:#c9d3ea}
</style></head><body>
<h1>Lenny keyboard</h1>
<p>Open a text box on the TV, then type here.</p>
<input id="t" autocomplete="off" autocapitalize="none" placeholder="Type here">
<button id="go">Send and search</button>
<div id="s">Connecting…</div>
<script>
const base=location.pathname;const t=document.getElementById('t');const s=document.getElementById('s');
let timer=null;let typing=0;
function send(submit){fetch(base+'/type',{method:'POST',body:JSON.stringify({text:t.value,submit:submit})}).then(r=>{s.textContent=r.status==409?'Open a text box on the TV first.':(submit?'Sent.':'Typing on the TV…');if(submit){t.value='';}}).catch(()=>{s.textContent='Can\\'t reach the TV. Is your phone on the same Wi-Fi?';});}
t.addEventListener('input',()=>{typing=Date.now();clearTimeout(timer);timer=setTimeout(()=>send(false),150);});
t.addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();send(true);}});
document.getElementById('go').onclick=()=>send(true);
function poll(){fetch(base+'/state').then(r=>r.json()).then(j=>{if(!j.open){s.textContent='Open a text box on the TV first.';}else{if(Date.now()-typing>2000&&document.activeElement!==t){t.value=j.text;}t.type=j.password?'password':'text';if(s.textContent.startsWith('Open')||s.textContent.startsWith('Conn'))s.textContent='Ready. Type away.';}}).catch(()=>{s.textContent='Can\\'t reach the TV. Is your phone on the same Wi-Fi?';});}
poll();setInterval(poll,2000);
</script></body></html>''';
}

/// The QR code shown above the TV's on-screen keyboard.
class PlusPhoneKeyboardCard extends StatelessWidget {
  const PlusPhoneKeyboardCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: PlusPhoneKeyboard.instance.url,
      builder: (context, url, _) {
        if (url == null) return const SizedBox.shrink();
        return Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          elevation: 6,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 120,
                  child: QrImageView(
                    data: url,
                    size: 120,
                    padding: EdgeInsets.zero,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Scan to type\nfrom your phone',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF14213D),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The QR code in the top corner whenever any other text box is being
/// typed in, so the phone can be used anywhere.
class PlusPhoneKeyboardOverlay extends StatelessWidget {
  const PlusPhoneKeyboardOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: PlusPhoneKeyboard.instance.plainFieldOpen,
      builder: (context, open, _) {
        if (!open) return const SizedBox.shrink();
        return const Positioned(
          top: 24,
          right: 24,
          child: IgnorePointer(child: PlusPhoneKeyboardCard()),
        );
      },
    );
  }
}


/// Lenny: a website's text box being typed into from the phone.
class PlusWebField {
  PlusWebField({
    required this.password,
    required this.text,
    required this.setText,
    required this.submit,
  });

  final bool password;
  String text;
  final void Function(String text) setText;
  final void Function() submit;
}
