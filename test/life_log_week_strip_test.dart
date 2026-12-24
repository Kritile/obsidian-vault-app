import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/cache/storage_models.dart';
import 'package:pavel_vault/src/core/vault/life_hub.dart';
import 'package:pavel_vault/src/features/life_hub/life_log_week_strip.dart';

LifeEvent event(DateTime date) => LifeEvent(
  type: 'event', title: 'Fixture', path: 'Fixture.md', date: date);

void main() {
  test('week uses local calendar dates, excludes outside and future records', () {
    final now = DateTime(2026, 12, 24, 16);
    final counts = lifeWeekCounts([
      event(DateTime(2026,12,17)), event(DateTime(2026,12,18,0,1)),
      event(DateTime(2026,12,24,1)), event(DateTime(2026,12,24,12)),
      event(DateTime(2026,12,24,18)), event(DateTime(2026,12,25)),
    ], now);
    expect(counts.length,7);
    expect(counts.values.toList(),[1,0,0,0,0,0,2]);
  });

  testWidgets('week strip fits Fold cover and selects calendar day', (tester) async {
    await tester.binding.setSurfaceSize(const Size(240,720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime(2026,12,24,16);
    DateTime? selected;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:LifeLogWeekStrip(
      now: now, events:[event(now)], selectedDay:null,
      motion:MotionPreference.minimal, onSelect:(day)=>selected=day,
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('2026-12-24 · 1 записей'));
    expect(selected,DateTime(2026,12,24));
    expect(tester.takeException(),isNull);
  });
}
