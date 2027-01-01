import 'package:flutter/material.dart';

import '../models.dart';
import '../services.dart';
import '../theme.dart';
import 'pager.dart';
import 'talk.dart';

/// Ask anything: answers come from the saved entries and from the web. One
/// question and its answer per page, with Previous and Next.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.store, this.api});

  final Store store;
  final SheetApi? api;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  late List<ChatTurn> _turns = widget.store.chat;
  late PageController _pages = PageController(initialPage: _lastPage);
  String? _asking;
  String? _error;

  int get _lastPage => _turns.isEmpty ? 0 : _turns.length - 1;

  @override
  void dispose() {
    _input.dispose();
    _pages.dispose();
    super.dispose();
  }

  Future<void> _send([String? suggestion]) async {
    final question = (suggestion ?? _input.text).trim();
    if (question.isEmpty || _asking != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _asking = question;
      _error = null;
    });
    try {
      final api = widget.api ?? SheetApi(widget.store);
      final answer = await api.ask(question, _turns);
      await widget.store.addChat(ChatTurn(question, answer));
      if (!mounted) return;
      _input.clear();
      final old = _pages;
      setState(() {
        _turns = widget.store.chat;
        _pages = PageController(initialPage: _lastPage);
        _asking = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    } on SheetException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _asking = null;
      });
    }
  }

  Widget _turn(ChatTurn turn) {
    final colors = Theme.of(context).colorScheme;
    Widget bubble(String text, Color color, Alignment side) => Align(
      alignment: side,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(18),
        ),
        child: SelectableText(text),
      ),
    );
    // Answers are short; this only scrolls on a very small phone.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bubble(turn.question, colors.primaryContainer, Alignment.centerRight),
          bubble(
            turn.answer,
            colors.surfaceContainerHighest,
            Alignment.centerLeft,
          ),
        ],
      ),
    );
  }

  Future<void> _talk() async {
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => TalkScreen(store: widget.store)),
    );
    if (!mounted) return;
    final old = _pages;
    setState(() {
      _turns = widget.store.chat;
      _pages = PageController(initialPage: _lastPage);
      _error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  Widget _body() {
    if (_asking != null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Thinking…'),
          ],
        ),
      );
    }
    if (_turns.isNotEmpty) {
      return Pager(
        key: ValueKey(_turns.length),
        controller: _pages,
        initialPage: _lastPage,
        itemCount: _turns.length,
        perPage: 1,
        pageBuilder: (context, start, end) => _turn(_turns[start]),
      );
    }
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          children: [
            Text(
              'Hi ${widget.store.firstName}!',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const Text(
              'Ask about your work, or anything else',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            for (final q in const [
              'What did I save today?',
              'Which documents are often incomplete?',
              'What is a partograph?',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ActionChip(label: Text(q), onPressed: () => _send(q)),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: _body()),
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
            IconButton.filledTonal(
              tooltip: 'Live talk',
              onPressed: _asking == null ? _talk : null,
              icon: const Icon(Icons.mic_rounded),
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
                decoration: const InputDecoration(
                  hintText: 'Ask anything',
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
