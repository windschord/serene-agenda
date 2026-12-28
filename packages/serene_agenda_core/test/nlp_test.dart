import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:test/test.dart';

void main() {
  const ref = LocalDate(2026, 12, 27); // Sunday

  // REQ-0009
  test('Japanese relative dates and times parse accurately', () {
    final pToday = NaturalDateParser.parse('今日', referenceDate: ref)!;
    expect(pToday.date, ref);
    expect(pToday.bucket, ScheduleBucket.today);

    final pTonight = NaturalDateParser.parse('今夜 レポート確認', referenceDate: ref)!;
    expect(pTonight.bucket, ScheduleBucket.thisEvening);
    expect(pTonight.remainingText, 'レポート確認');

    final pTomorrow = NaturalDateParser.parse('明日 9時 歯医者に電話', referenceDate: ref)!;
    expect(pTomorrow.date, const LocalDate(2026, 12, 28));
    expect(pTomorrow.hour, 9);
    expect(pTomorrow.minute, 0);
    expect(pTomorrow.remainingText, '歯医者に電話');

    final pDayAfter = NaturalDateParser.parse('明後日 14:30', referenceDate: ref)!;
    expect(pDayAfter.date, const LocalDate(2026, 12, 29));
    expect(pDayAfter.hour, 14);
    expect(pDayAfter.minute, 30);

    final pPm = NaturalDateParser.parse('午後2時半', referenceDate: ref)!;
    expect(pPm.hour, 14);
    expect(pPm.minute, 30);

    final pNextMon = NaturalDateParser.parse('来週月曜', referenceDate: ref)!;
    expect(pNextMon.date, const LocalDate(2026, 12, 28));

    final p3d = NaturalDateParser.parse('3日後', referenceDate: ref)!;
    expect(p3d.date, const LocalDate(2026, 12, 30));

    final p2w = NaturalDateParser.parse('2週間後', referenceDate: ref)!;
    expect(p2w.date, const LocalDate(2027, 1, 10));

    final pSlash = NaturalDateParser.parse('1/15 18:00', referenceDate: ref)!;
    expect(pSlash.date, const LocalDate(2027, 1, 15));
    expect(pSlash.hour, 18);

    final pEndOfMonth = NaturalDateParser.parse('月末', referenceDate: ref)!;
    expect(pEndOfMonth.date, const LocalDate(2026, 12, 31));
  });

  // REQ-0009
  test('English relative dates and times parse accurately', () {
    final p1 = NaturalDateParser.parse('tomorrow 9am', referenceDate: ref)!;
    expect(p1.date, const LocalDate(2026, 12, 28));
    expect(p1.hour, 9);

    final p2 = NaturalDateParser.parse('next fri', referenceDate: ref)!;
    expect(p2.date, const LocalDate(2027, 1, 1));

    final p3 = NaturalDateParser.parse('in 5 days 2:30pm', referenceDate: ref)!;
    expect(p3.date, const LocalDate(2027, 1, 1));
    expect(p3.hour, 14);
    expect(p3.minute, 30);

    expect(NaturalDateParser.parse('牛乳を買う', referenceDate: ref), isNull);
  });
}
