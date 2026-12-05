import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The box for a Player's room code (ABCD-2345), the same on the phone and on the web page.
class RoomCodeField extends StatelessWidget {
  const RoomCodeField({super.key, required this.controller, this.errorText, this.enabled = true, this.autofocus = false, this.onChanged, this.onSubmitted});

  final TextEditingController controller;
  final String? errorText;
  final bool enabled;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        enabled: enabled,
        autofocus: autofocus,
        textCapitalization: TextCapitalization.characters,
        autocorrect: false,
        enableSuggestions: false,
        maxLength: 12,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]'))],
        decoration: InputDecoration(
          labelText: 'Room code',
          hintText: 'ABCD-2345',
          errorText: errorText,
          errorMaxLines: 3,
          counterText: '',
        ),
        onChanged: onChanged,
        onSubmitted: onSubmitted,
      );
}
