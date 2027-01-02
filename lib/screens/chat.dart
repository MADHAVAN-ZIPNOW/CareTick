import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../services.dart';
import '../theme.dart';
import '../voice.dart';
import 'sand_orb.dart';
import 'talk.dart';

/// Ask anything: answers come from the saved entries and from the web. The
/// whole chat scrolls as one, newest at the bottom.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.store, this.api, this.voice});

  final Store store;
  final SheetApi? api;
  final Voice? voice;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  late List<ChatTurn> _turns = widget.store.chat;
  late final Voice _voice = widget.voice ?? DeviceVoice();
  String? _asking;
  String? _error;
  bool _listening = false;

  /// The answer being read aloud.
  ChatTurn? _speaking;

  @override
  void dispose() {
    if (_listening || _speaking != null) _voice.stop();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send([String? suggestion]) async {
    final question = (suggestion ?? _input.text).trim();
    if (question.isEmpty || _asking != null) return;
    if (_listening) {
      _listening = false;
      await _voice.stop();
      if (!mounted) return;
    }
    FocusScope.of(context).unfocus();
    _input.clear();
    setState(() {
      _asking = question;
      _error = null;
    });
    try {
      final api = widget.api ?? SheetApi(widget.store);
      final answer = await api.ask(question, _turns);
      await widget.store.addChat(ChatTurn(question, answer));
      if (!mounted) return;
      setState(() {
        _turns = widget.store.chat;
        _asking = null;
      });
    } on SheetException catch (e) {
      if (!mounted) return;
      // The question goes back in the box, to send again.
      if (_input.text.isEmpty) _input.text = question;
      setState(() {
        _error = e.message;
        _asking = null;
      });
    }
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Copied.')));
  }

  /// Puts an earlier question back in the box, to change and send again.
  void _edit(String question) {
    _input.value = TextEditingValue(
      text: question,
      selection: TextSelection.collapsed(offset: question.length),
    );
  }

  /// Reads an answer aloud; a second tap stops it.
  Future<void> _read(ChatTurn turn) async {
    final stop = identical(_speaking, turn);
    if (_speaking != null) await _voice.stop();
    if (!mounted) return;
    setState(() => _speaking = stop ? null : turn);
    if (stop) return;
    try {
      await _voice.speak(turn.answer);
      if (mounted) setState(() => _error = _voice.problem);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not read it aloud.');
    }
    if (mounted && identical(_speaking, turn)) {
      setState(() => _speaking = null);
    }
  }

  /// The small buttons under a message.
  Widget _tools(Alignment side, List<(IconData, String, VoidCallback)> tools) =>
      Align(
        alignment: side,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (icon, tip, tap) in tools)
              IconButton(
                tooltip: tip,
                onPressed: tap,
                visualDensity: VisualDensity.compact,
                color: AppColors.muted,
                iconSize: 18,
                icon: Icon(icon),
              ),
          ],
        ),
      );

  /// Voice typing: what is said appears in the box, to check and send.
  Future<void> _dictate() async {
    if (_listening) return _voice.finish();
    final typed = _input.text.trim();
    void show(String words) {
      if (mounted && _listening && words.isNotEmpty) {
        _input.text = typed.isEmpty ? words : '$typed $words';
      }
    }

    setState(() {
      _listening = true;
      _error = null;
    });
    try {
      show(await _voice.listen(tamil: widget.store.typeTamil, onWords: show));
      if (mounted) setState(() => _error = _voice.problem);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Listening did not work. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  Widget _turn(ChatTurn turn) {
    final colors = Theme.of(context).colorScheme;
    Widget bubble(String text, Color color, Alignment side) => Align(
      alignment: side,
      child: Container(
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(18),
        ),
        child: SelectableText(text),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (turn.at != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              uploadedAt(turn.at!),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ),
        bubble(turn.question, colors.primaryContainer, Alignment.centerRight),
        _tools(Alignment.centerRight, [
          (Icons.copy_rounded, 'Copy question', () => _copy(turn.question)),
          (Icons.edit_outlined, 'Edit question', () => _edit(turn.question)),
        ]),
        bubble(
          turn.answer,
          colors.surfaceContainerHighest,
          Alignment.centerLeft,
        ),
        _tools(Alignment.centerLeft, [
          (Icons.copy_rounded, 'Copy answer', () => _copy(turn.answer)),
          identical(_speaking, turn)
              ? (Icons.stop_circle_outlined, 'Stop reading', () => _read(turn))
              : (Icons.volume_up_outlined, 'Read aloud', () => _read(turn)),
        ]),
      ],
    );
  }

  Future<void> _talk() async {
    FocusScope.of(context).unfocus();
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => TalkScreen(store: widget.store)));
    if (!mounted) return;
    setState(() {
      _turns = widget.store.chat;
      _error = null;
    });
  }

  /// The question where the answer will appear, with the cloud under it.
  Widget _waiting(String question) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerRight,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(question),
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          SizedBox.square(
            dimension: 56,
            child: SandOrb(phase: OrbPhase.thinking, level: () => 0),
          ),
          const SizedBox(width: 8),
          const Text('Thinking…', style: TextStyle(color: AppColors.muted)),
        ],
      ),
    ],
  );

  Widget _body() {
    final asking = _asking;
    if (asking != null || _turns.isNotEmpty) {
      final items = [
        for (final turn in _turns) _turn(turn),
        if (asking != null) _waiting(asking),
      ];
      // Reversed, so it opens at the newest message and stays there.
      return ListView(
        reverse: true,
        // Room at the bottom for the live talk button.
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 76),
        children: items.reversed.toList(),
      );
    }
    // Same width, one under another, so the suggestions line up.
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 320,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                greeting(widget.store.firstName),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Text(
                'Ask about your work, or anything else',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 18),
              for (final (icon, q) in const [
                (Icons.today_outlined, 'What did I save today?'),
                (Icons.rule_outlined, 'Which documents are often incomplete?'),
                (Icons.help_outline, 'What is a partograph?'),
              ])
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                    onPressed: () => _send(q),
                    icon: Icon(icon, size: 20),
                    label: Text(q),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: Stack(
          children: [
            Positioned.fill(child: _body()),
            // The sand cloud is the button for live talk.
            Positioned(
              right: 14,
              bottom: 6,
              child: Tooltip(
                message: 'Live talk',
                child: Material(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  elevation: 3,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _asking == null && !_listening ? _talk : null,
                    child: SizedBox.square(
                      dimension: 60,
                      child: SandOrb(phase: OrbPhase.idle, level: () => 0),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.red),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        child: Row(
          children: [
            Tooltip(
              message: 'Microphone language',
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(36, 40),
                  padding: EdgeInsets.zero,
                ),
                onPressed: _listening
                    ? null
                    : () async {
                        await widget.store.setTypeTamil(
                          !widget.store.typeTamil,
                        );
                        if (mounted) setState(() {});
                      },
                child: Text(widget.store.typeTamil ? 'த' : 'EN'),
              ),
            ),
            IconButton.filledTonal(
              tooltip: _listening ? 'Stop listening' : 'Speak',
              onPressed: _asking == null ? _dictate : null,
              color: _listening ? AppColors.red : null,
              icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _input,
                maxLength: 500,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                onSubmitted: _send,
                decoration: InputDecoration(
                  hintText: _listening ? 'Listening…' : 'Ask anything',
                  counterText: '',
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Send',
              onPressed: _asking == null ? _send : null,
              icon: const Icon(Icons.send_rounded),
            ),
          ],
        ),
      ),
    ],
  );
}
