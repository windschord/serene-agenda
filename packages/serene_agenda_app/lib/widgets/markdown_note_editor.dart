import 'package:material_ui/material_ui.dart';

// REQ-0004: Markdownメモ編集とプレビュー切替
/// Markdown note field supporting `**bold**`, `*italic*`,
/// `::highlight::`, and `- bullets` with inline edit/preview toggle.
class MarkdownNoteEditor extends StatefulWidget {
  final String initialText;
  final String hintText;
  final ValueChanged<String> onChanged;
  final int minLines;

  const MarkdownNoteEditor({
    super.key,
    required this.initialText,
    required this.onChanged,
    this.hintText = 'メモ（Markdown対応: **太字** / *斜体* / ::強調::）',
    this.minLines = 2,
  });

  @override
  State<MarkdownNoteEditor> createState() => _MarkdownNoteEditorState();
}

class _MarkdownNoteEditorState extends State<MarkdownNoteEditor> {
  late TextEditingController _controller;
  bool _previewMode = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
    _previewMode = widget.initialText.contains('**') || widget.initialText.contains('::');
  }

  @override
  void didUpdateWidget(covariant MarkdownNoteEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialText != widget.initialText &&
        _controller.text != widget.initialText) {
      _controller.text = widget.initialText;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final subtle = Theme.of(context).textTheme.bodySmall?.color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_previewMode && _controller.text.trim().isNotEmpty)
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => setState(() => _previewMode = false),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: _MarkdownStyledText(text: _controller.text),
            ),
          )
        else
          TextField(
            controller: _controller,
            minLines: widget.minLines,
            maxLines: 8,
            style: const TextStyle(fontSize: 13.5, height: 1.5),
            decoration: InputDecoration(
              hintText: widget.hintText,
              hintStyle: TextStyle(fontSize: 13, color: subtle),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
            ),
            onChanged: widget.onChanged,
          ),
        if (_controller.text.trim().isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              ),
              onPressed: () => setState(() => _previewMode = !_previewMode),
              child: Text(
                _previewMode ? '編集' : 'プレビュー',
                style: TextStyle(fontSize: 11, color: subtle),
              ),
            ),
          ),
      ],
    );
  }
}

class _MarkdownStyledText extends StatelessWidget {
  final String text;

  const _MarkdownStyledText({required this.text});

  @override
  Widget build(BuildContext context) {
    final baseStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontSize: 13.5,
              height: 1.5,
            ) ??
        const TextStyle(fontSize: 13.5, height: 1.5);
    final highlightBg = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF5A4E1A)
        : const Color(0xFFFFF3B0);

    final lines = text.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: lines.map((line) {
        if (line.trimLeft().startsWith('- ')) {
          return Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('• ', style: baseStyle),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: baseStyle,
                      children: _parseInline(line.trimLeft().substring(2), baseStyle, highlightBg),
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: RichText(
            text: TextSpan(
              style: baseStyle,
              children: _parseInline(line, baseStyle, highlightBg),
            ),
          ),
        );
      }).toList(),
    );
  }

  List<InlineSpan> _parseInline(String line, TextStyle base, Color highlightBg) {
    final spans = <InlineSpan>[];
    final tokenRegex = RegExp(r'(\*\*[^*]+\*\*|::[^:]+::|\*[^*]+\*)');
    var cursor = 0;
    for (final match in tokenRegex.allMatches(line)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: line.substring(cursor, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: base.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else if (token.startsWith('::')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: base.copyWith(backgroundColor: highlightBg),
          ),
        );
      } else if (token.startsWith('*')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: base.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      }
      cursor = match.end;
    }
    if (cursor < line.length) {
      spans.add(TextSpan(text: line.substring(cursor)));
    }
    return spans;
  }
}
