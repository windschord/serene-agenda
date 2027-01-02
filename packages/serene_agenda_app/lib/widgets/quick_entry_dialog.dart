import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';

/// Quick Entry dialog (`Cmd/Ctrl + N`) with natural language date extraction
/// and a Brain-Dump tab powered by AI-Native GTD.
class QuickEntryDialog extends StatefulWidget {
  final SereneAgendaController controller;
  final ScheduleBucket defaultBucket;
  final String? defaultProjectId;
  final String? defaultAreaId;

  const QuickEntryDialog({
    super.key,
    required this.controller,
    this.defaultBucket = ScheduleBucket.inbox,
    this.defaultProjectId,
    this.defaultAreaId,
  });

  static Future<void> show(
    BuildContext context,
    SereneAgendaController controller, {
    ScheduleBucket defaultBucket = ScheduleBucket.inbox,
    String? defaultProjectId,
    String? defaultAreaId,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => QuickEntryDialog(
        controller: controller,
        defaultBucket: defaultBucket,
        defaultProjectId: defaultProjectId,
        defaultAreaId: defaultAreaId,
      ),
    );
  }

  @override
  State<QuickEntryDialog> createState() => _QuickEntryDialogState();
}

class _QuickEntryDialogState extends State<QuickEntryDialog> {
  final _titleCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _dumpCtrl = TextEditingController();
  ParsedSchedule? _parsed;
  bool _stripDateToken = true;
  int _tab = 0;
  String? _dumpValidationMessage;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _notesCtrl.dispose();
    _dumpCtrl.dispose();
    super.dispose();
  }

  void _saveSingle() {
    final raw = _titleCtrl.text.trim();
    if (raw.isEmpty) return;
    final parsed = _parsed;
    final title = (_stripDateToken && parsed != null && parsed.remainingText.isNotEmpty)
        ? parsed.remainingText
        : raw;
    final bucket = parsed?.bucket ??
        (widget.defaultProjectId != null ? ScheduleBucket.anytime : widget.defaultBucket);
    final startDate = parsed?.date ??
        ((bucket == ScheduleBucket.today || bucket == ScheduleBucket.thisEvening)
            ? widget.controller.today
            : null);

    widget.controller.createTask(
      title: title,
      notes: _notesCtrl.text,
      projectId: widget.defaultProjectId,
      areaId: widget.defaultAreaId,
      bucket: bucket,
      startDate: startDate,
      reminderAt: parsed?.toReminderDateTime(widget.controller.today),
    );
    Navigator.of(context).pop();
  }

  // REQ-0033: 未入力・短文のブレインダンプ時に利用プロバイダーに応じて案内を表示する
  Future<void> _sendDumpToAi() async {
    final raw = _dumpCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _dumpValidationMessage = '分解したいメモを入力してください。';
      });
      return;
    }
    bool isOffline;
    try {
      final provider = await widget.controller.buildActiveLlmProvider();
      isOffline = provider.type == AiProviderType.offlineHeuristic;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _dumpValidationMessage = 'AIプロバイダーの読み込みに失敗しました: $e';
      });
      return;
    }
    if (raw.length < 2 || (isOffline && AiGtdService.extractBrainDumpSegments(raw).isEmpty)) {
      setState(() {
        _dumpValidationMessage = '2文字以上のタスク候補を1行以上入力してください。';
      });
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.controller.openAiDrawer(tabIndex: 0);
    await widget.controller.runAiBrainDump(raw);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, icon: Icon(Icons.add_task, size: 16), label: Text('新規タスク')),
                  ButtonSegment(value: 1, icon: Icon(Icons.auto_awesome, size: 16), label: Text('ブレインダンプ → AI分解')),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() {
                  _tab = s.first;
                  _dumpValidationMessage = null;
                }),
              ),
              const SizedBox(height: 14),
              if (_tab == 0) ...[
                TextField(
                  controller: _titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'タスク（例: 明日 10時 歯医者に電話）',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) {
                    setState(() {
                      _parsed = NaturalDateParser.parse(v, referenceDate: widget.controller.today);
                    });
                  },
                  onSubmitted: (_) => _saveSingle(),
                ),
                if (_parsed != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.schedule, size: 14, color: SereneAgendaColors.inboxBlue),
                      const SizedBox(width: 6),
                      Text(
                        '自動認識: ${_parsed!.describeJa()}',
                        style: const TextStyle(fontSize: 12, color: SereneAgendaColors.inboxBlue, fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          Checkbox(
                            value: _stripDateToken,
                            visualDensity: VisualDensity.compact,
                            onChanged: (v) => setState(() => _stripDateToken = v ?? true),
                          ),
                          const Text('日付語をタイトルから除く', style: TextStyle(fontSize: 11)),
                        ],
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _notesCtrl,
                  minLines: 2,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'メモ（Markdown対応）',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('キャンセル')),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: _saveSingle, child: const Text('追加')),
                  ],
                ),
              ] else ...[
                TextField(
                  controller: _dumpCtrl,
                  autofocus: true,
                  minLines: 5,
                  maxLines: 9,
                  onChanged: (_) {
                    if (_dumpValidationMessage != null) {
                      setState(() => _dumpValidationMessage = null);
                    }
                  },
                  decoration: const InputDecoration(
                    hintText: '思いついたことを改行区切りで自由に貼り付けてください。\n例:\n- 明日 9時 見積書を送る\n- 来週月曜 経費精算\n- プレゼン資料の構成を考える',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_dumpValidationMessage != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: SereneAgendaColors.upcomingRed.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _dumpValidationMessage!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: SereneAgendaColors.upcomingRed,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('キャンセル')),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _sendDumpToAi,
                      icon: const Icon(Icons.auto_awesome, size: 16),
                      label: const Text('AIで分解提案'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
