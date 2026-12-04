import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../util/platform_detection.dart';

/// Lenny: a text box that works with a TV remote. On a TV it's the app's TV
/// text box: the arrows move between boxes, OK opens the keyboard, and the
/// "type from your phone" code shows. Elsewhere it's a normal text box.
class PlusTvField extends StatefulWidget {
  const PlusTvField({
    super.key,
    required this.controller,
    required this.label,
    this.password = false,
    this.autofocus = false,
    this.url = false,
    this.number = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final bool password;
  final bool autofocus;
  final bool url;
  final bool number;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PlusTvField> createState() => _PlusTvFieldState();
}

class _PlusTvFieldState extends State<PlusTvField> {
  final _focus = FocusNode(debugLabel: 'PlusTvField');

  /// A box to type in, with the TV's keyboard. OK on the keyboard (or
  /// Done) keeps the text; Back leaves it as it was.
  Future<void> _typeOnTv() async {
    final edit = TextEditingController(text: widget.controller.text);
    final result = await showDialog<String>(
      context: context,
      useRootNavigator: true,
      builder: (context) => AlertDialog(
        title: Text(widget.label),
        content: SizedBox(
          width: 560,
          child: TextField(
            controller: edit,
            autofocus: true,
            obscureText: widget.password,
            keyboardType: widget.url
                ? TextInputType.url
                : widget.number
                ? TextInputType.number
                : TextInputType.text,
            textInputAction: TextInputAction.done,
            onSubmitted: (v) => Navigator.of(context).pop(v),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(edit.text),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    edit.dispose();
    if (result != null) {
      widget.controller.text = result;
      widget.onSubmitted?.call(result);
    }
    if (mounted) _focus.requestFocus();
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!PlatformDetection.isTV) {
      return TextField(
        controller: widget.controller,
        autofocus: widget.autofocus,
        obscureText: widget.password,
        keyboardType: widget.url
            ? TextInputType.url
            : widget.number
            ? TextInputType.number
            : TextInputType.text,
        decoration: InputDecoration(labelText: widget.label),
        onSubmitted: widget.onSubmitted,
      );
    }
    const accent = Color(0xFFA06CF0);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text(
              widget.label,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          // Lenny: OK opens a typing box with the TV's own keyboard (and
          // the phone code). The old in-place box didn't always take OK.
          Focus(
            focusNode: _focus,
            autofocus: widget.autofocus,
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.select ||
                      event.logicalKey == LogicalKeyboardKey.enter ||
                      event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                      event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
                unawaited(_typeOnTv());
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: GestureDetector(
              onTap: () {
                _focus.requestFocus();
                unawaited(_typeOnTv());
              },
              child: ListenableBuilder(
                listenable: Listenable.merge([_focus, widget.controller]),
                builder: (context, _) {
                  final focused = _focus.hasFocus;
                  final text = widget.controller.text;
                  final shown = text.isEmpty
                      ? widget.label
                      : widget.password
                      ? '•' * text.length
                      : text;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: focused
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: focused ? accent : Colors.white24,
                        width: focused ? 3 : 1,
                      ),
                    ),
                    child: Text(
                      shown,
                      style: TextStyle(
                        fontSize: 17,
                        color: text.isEmpty
                            ? (focused ? Colors.black45 : Colors.white54)
                            : (focused ? Colors.black : Colors.white),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lenny: the strong purple highlight on settings lists, so it's clear which
/// row the remote is on.
ThemeData plusFocusTheme(BuildContext context) {
  final theme = Theme.of(context);
  return theme.copyWith(
    focusColor: const Color(0xFFA06CF0).withValues(alpha: 0.38),
    hoverColor: const Color(0xFFA06CF0).withValues(alpha: 0.18),
    listTileTheme: theme.listTileTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    chipTheme: theme.chipTheme.copyWith(
      selectedColor: const Color(0xFFA06CF0),
      secondarySelectedColor: const Color(0xFFA06CF0),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        focusColor: const Color(0xFFA06CF0).withValues(alpha: 0.5),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        overlayColor: const Color(0xFFA06CF0),
      ),
    ),
  );
}
