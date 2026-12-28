import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';

// REQ-0012: 早期完了・例外移動・ルール更新の制御
/// Choice dialog when rescheduling a regularly repeating task copy.
class RescheduleRepeatingDialog extends StatelessWidget {
  final LocalDate newDate;

  const RescheduleRepeatingDialog({super.key, required this.newDate});

  static Future<RescheduleChoice?> show(BuildContext context, LocalDate newDate) {
    return showDialog<RescheduleChoice>(
      context: context,
      builder: (_) => RescheduleRepeatingDialog(newDate: newDate),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('定期タスクの日付変更'),
      content: Text(
        'このタスクは定期スケジュールから生成されました。\n${newDate.toJapaneseLabel()} への変更をどのように適用しますか？',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(RescheduleChoice.makeException),
          child: const Text('今回のみ変更（例外）'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(RescheduleChoice.updateRule),
          child: const Text('定期ルールを更新'),
        ),
      ],
    );
  }
}
