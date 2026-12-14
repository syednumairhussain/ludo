import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import '../widgets/section_card.dart';
import 'room_lobby_screen.dart';

class JoinRoomScreen extends StatefulWidget {
  const JoinRoomScreen({super.key});

  @override
  State<JoinRoomScreen> createState() => _JoinRoomScreenState();
}

class _JoinRoomScreenState extends State<JoinRoomScreen> {
  final _code = TextEditingController();
  bool _valid = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _join() {
    final code = _code.text.trim().toUpperCase();
    if (code.length != 6) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => RoomLobbyScreen.join(code: code)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Join a room')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Enter the room code',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'The host shares a six-character code, for example K4T9RM.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.62),
                  ),
                ),
                const SizedBox(height: 18),
                AppTextField(
                  label: 'Room code',
                  controller: _code,
                  hint: 'ABC123',
                  prefixIcon: Icons.key_outlined,
                  textInputAction: TextInputAction.done,
                  maxLength: 6,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
                    LengthLimitingTextInputFormatter(6),
                    _UpperCaseFormatter(),
                  ],
                  onChanged: (value) => setState(() => _valid = value.trim().length == 6),
                  onSubmitted: (_) => _join(),
                ),
                const SizedBox(height: 18),
                AppButton(
                  label: 'Join room',
                  icon: Icons.login_rounded,
                  onPressed: _valid ? _join : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'If the room is full or already playing, ask the host for a new code.',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.5),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}
