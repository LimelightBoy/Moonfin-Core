import 'package:custom_tv_text_field/custom_tv_text_field.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import '../../../preference/user_preferences.dart';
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
    const accent = Color(0xFFF4A259);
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
          Focus(
            focusNode: _focus,
            autofocus: widget.autofocus,
            child: ListenableBuilder(
              listenable: _focus,
              builder: (context, _) {
                final focused = _focus.hasFocus;
                return CustomTVTextField(
                  controller: widget.controller,
                  isFocused: focused,
                  hint: widget.label,
                  filled: true,
                  fillColor: focused
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.08),
                  borderRadius: 10,
                  borderColor: Colors.white24,
                  focusedBorderColor: accent,
                  hintStyle: TextStyle(
                    color: focused ? Colors.black45 : Colors.white54,
                  ),
                  textStyle: TextStyle(
                    color: focused ? Colors.black : Colors.white,
                  ),
                  textFieldType: widget.password
                      ? TextFieldType.password
                      : widget.url
                      ? TextFieldType.url
                      : widget.number
                      ? TextFieldType.number
                      : TextFieldType.other,
                  inputPurpose: widget.password
                      ? InputPurpose.password
                      : widget.url
                      ? InputPurpose.url
                      : widget.number
                      ? InputPurpose.numeric
                      : InputPurpose.text,
                  keyboardStyle: GetIt.instance<UserPreferences>().get(
                    UserPreferences.keyboardStyle,
                  ),
                  popParentOnKeyboardClose: false,
                  onFieldSubmitted: widget.onSubmitted,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Lenny: the strong orange highlight on settings lists, so it's clear which
/// row the remote is on.
ThemeData plusFocusTheme(BuildContext context) {
  final theme = Theme.of(context);
  return theme.copyWith(
    focusColor: const Color(0xFFF4A259).withValues(alpha: 0.38),
    hoverColor: const Color(0xFFF4A259).withValues(alpha: 0.18),
    listTileTheme: theme.listTileTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    chipTheme: theme.chipTheme.copyWith(
      selectedColor: const Color(0xFFF4A259),
      secondarySelectedColor: const Color(0xFFF4A259),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        focusColor: const Color(0xFFF4A259).withValues(alpha: 0.5),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        overlayColor: const Color(0xFFF4A259),
      ),
    ),
  );
}
