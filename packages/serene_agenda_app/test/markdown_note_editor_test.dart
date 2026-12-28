import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serene_agenda_app/widgets/markdown_note_editor.dart';

Widget _wrap(Widget child, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: ThemeData(brightness: brightness),
    home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: child)),
  );
}

List<TextSpan> _collectLeafSpans(WidgetTester tester) {
  final spans = <TextSpan>[];
  void visit(InlineSpan span) {
    if (span is TextSpan) {
      if (span.children != null && span.children!.isNotEmpty) {
        for (final child in span.children!) {
          visit(child);
        }
      } else if (span.text != null) {
        spans.add(span);
      }
    }
  }

  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    visit(rich.text);
  }
  return spans;
}

void main() {
  // REQ-0004
  testWidgets('MarkdownNoteEditor renders bold, italic, highlight, and bullets in preview', (tester) async {
    const sample = '**太字**と*斜体*と::強調::\n- 箇条書き項目';
    await tester.pumpWidget(_wrap(MarkdownNoteEditor(initialText: sample, onChanged: (_) {})));

    final spans = _collectLeafSpans(tester);
    final boldSpan = spans.firstWhere((s) => s.text == '太字');
    final italicSpan = spans.firstWhere((s) => s.text == '斜体');
    final highlightSpan = spans.firstWhere((s) => s.text == '強調');

    expect(boldSpan.style?.fontWeight, FontWeight.w700);
    expect(italicSpan.style?.fontStyle, FontStyle.italic);
    expect(highlightSpan.style?.backgroundColor, const Color(0xFFFFF3B0));
    expect(find.text('• '), findsOneWidget);
    expect(find.text('編集'), findsOneWidget);

    await tester.pumpWidget(
      _wrap(MarkdownNoteEditor(key: const ValueKey('dark'), initialText: sample, onChanged: (_) {}), brightness: Brightness.dark),
    );
    await tester.pumpAndSettle();
    final darkHighlight = _collectLeafSpans(tester).firstWhere((s) => s.text == '強調');
    expect(darkHighlight.style?.backgroundColor, const Color(0xFF5A4E1A));
  });

  // REQ-0004
  testWidgets('MarkdownNoteEditor toggles between preview and edit mode and notifies onChanged', (tester) async {
    String? latest;
    await tester.pumpWidget(
      _wrap(MarkdownNoteEditor(initialText: '**初期メモ**', onChanged: (v) => latest = v)),
    );

    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('編集'));
    await tester.pump();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('プレビュー'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '**更新メモ**');
    await tester.pump();
    expect(latest, '**更新メモ**');

    await tester.tap(find.text('プレビュー'));
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(_collectLeafSpans(tester).any((s) => s.text == '更新メモ' && s.style?.fontWeight == FontWeight.w700), isTrue);

    // Tapping the preview surface itself returns to inline editing.
    await tester.tap(find.byType(InkWell).first);
    await tester.pump();
    expect(find.byType(TextField), findsOneWidget);
  });

  // REQ-0004
  testWidgets('MarkdownNoteEditor handles empty text and unclosed markers gracefully', (tester) async {
    await tester.pumpWidget(_wrap(MarkdownNoteEditor(initialText: '', onChanged: (_) {})));
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('プレビュー'), findsNothing);
    expect(find.text('編集'), findsNothing);

    await tester.pumpWidget(
      _wrap(MarkdownNoteEditor(key: const ValueKey('unclosed'), initialText: '**未閉じ ::強調未閉じ', onChanged: (_) {})),
    );
    expect(tester.takeException(), isNull);
    final spans = _collectLeafSpans(tester);
    expect(spans.any((s) => (s.text ?? '').contains('**未閉じ ::強調未閉じ')), isTrue);
  });
}
