import 'package:flutter_test/flutter_test.dart';
import 'package:pavel_vault/src/core/vault/report_layout.dart';

void main() {

  test('actual edits stamp changed blocks and record removals without touching unchanged blocks',(){
    final old=DateTime.utc(2026,12,23),now=DateTime.utc(2026,12,24);
    final first=ReportBlockDefinition(id:'a',title:'A',kind:'custom',updatedAt:old);
    final second=ReportBlockDefinition(id:'b',title:'B',kind:'custom',updatedAt:old);
    final third=ReportBlockDefinition(id:'c',title:'C',kind:'custom',updatedAt:old);
    final before=ReportLayoutConfig(blocks:[first,second,third],orderUpdatedAt:old);
    final desired=ReportLayoutConfig(blocks:[third,first.copyWith(title:'Changed')]);
    final edited=before.withEdits(desired,now:now);
    expect(edited.blocks.first.updatedAt,old);
    expect(edited.blocks.last.updatedAt,now);
    expect(edited.deleted['b'],now);
    expect(edited.orderUpdatedAt,now);
    expect(ReportLayoutConfig.merge(edited,before).encode(),ReportLayoutConfig.merge(before,edited).encode());
    expect(edited.withEdits(edited,now:now.add(const Duration(days:1))).encode(),edited.encode());
  });


  test('serializing unchanged default report layout never invents edit timestamps',()async{
    final source=ReportLayoutConfig.defaults();
    final first=source.encode();
    await Future<void>.delayed(const Duration(milliseconds:2));
    expect(source.encode(),first);
    expect(ReportLayoutConfig.decode(first).blocks.every((block)=>block.updatedAt==null),isTrue);
  });

  test('newer explicit deletion survives concurrent layout merge; later recreation survives tombstone',(){
    final old=DateTime.utc(2026,12,23),deleted=DateTime.utc(2026,12,24),recreated=DateTime.utc(2026,12,25);
    final overview=ReportBlockDefinition(id:'overview',title:'Overview',kind:'overview',updatedAt:old);
    final custom=ReportBlockDefinition(id:'custom',title:'Custom',kind:'custom',updatedAt:old);
    final local=ReportLayoutConfig(blocks:[overview],deleted:{'custom':deleted},orderUpdatedAt:deleted);
    final remote=ReportLayoutConfig(blocks:[overview,custom]);
    final merged=ReportLayoutConfig.merge(local,remote);
    expect(merged.blocks.map((b)=>b.id),['overview']);
    expect(ReportLayoutConfig.decode(merged.encode()).deleted['custom'],deleted);
    final later=ReportLayoutConfig(blocks:[custom.copyWith(updatedAt:recreated),overview],orderUpdatedAt:recreated);
    final restored=ReportLayoutConfig.merge(merged,later);
    expect(restored.blocks.map((b)=>b.id),['custom','overview']);
  });

  test('report layout round-trips standard and custom blocks', () {
    final source = ReportLayoutConfig(
      blocks: [
        ...ReportLayoutConfig.defaults().blocks,
        ReportBlockDefinition(
          id: 'custom-1',
          title: 'Интенсивность',
          kind: 'custom',
          source: ReportDataSource.training,
          visualization: ReportVisualization.bar,
          groupBy: 'sport',
          rowFormula: 'duration * load',
          aggregation: ReportAggregation.average,
          metricFormula: 'value - previous',
          comparison: ReportComparison.previousPeriod,
          targetRange: const ReportTargetRange(
            minimum: 20,
            target: 50,
            maximum: 80,
          ),
          showOnDashboard: true,
          requiredFields: const ['duration', 'load'],
          filters: const [
            ReportFilter(field: 'load', operator: 'greater', value: 10),
          ],
        ),
      ],
    );

    final decoded = ReportLayoutConfig.decode(source.encode());

    expect(decoded.blocks, hasLength(7));
    expect(decoded.blocks.last.source, ReportDataSource.training);
    expect(decoded.blocks.last.rowFormula, 'duration * load');
    expect(decoded.blocks.last.filters.single.operator, 'greater');
    expect(decoded.version, 2);
    expect(decoded.blocks.last.metricFormula, 'value - previous');
    expect(decoded.blocks.last.comparison, ReportComparison.previousPeriod);
    expect(decoded.blocks.last.targetRange.target, 50);
    expect(decoded.blocks.last.showOnDashboard, isTrue);
    expect(decoded.blocks.last.requiredFields, ['duration', 'load']);
  });

  test('version one layout migrates to version two defaults', () {
    final decoded = ReportLayoutConfig.decode('''{
      "version": 1,
      "blocks": [{"id":"legacy","title":"Legacy","kind":"custom"}]
    }''');

    expect(decoded.version, 2);
    expect(decoded.blocks.single.comparison, ReportComparison.none);
    expect(decoded.blocks.single.showOnDashboard, isFalse);
  });

  test('safe row formulas support nested fields and functions', () {
    final result =
        ReportFormula(
          'round(metrics.duration * assessment.load / 10)',
        ).evaluate({
          'metrics': {'duration': 42.5},
          'assessment': {'load': 18},
        });

    expect(result, 77);
    expect(ReportFormula('duration * (load +').validate(), isNotNull);
    expect(ReportFormula('system("rm")').validate(), isNotNull);
  });

  test('division by zero is stable for report previews', () {
    expect(ReportFormula('steps / 0').evaluate({'steps': 12000}), 0);
  });

  test('concurrent report layouts merge by block timestamp', () {
    final old = DateTime.utc(2026, 7, 20);
    final newer = DateTime.utc(2026, 7, 21);
    final local = ReportLayoutConfig(
      blocks: [
        ReportBlockDefinition(
          id: 'overview',
          title: 'Обзор',
          kind: 'overview',
          visible: false,
          updatedAt: newer,
        ),
      ],
    );
    final remote = ReportLayoutConfig(
      blocks: [
        ReportBlockDefinition(
          id: 'overview',
          title: 'Обзор',
          kind: 'overview',
          updatedAt: old,
        ),
        ReportBlockDefinition(
          id: 'custom-remote',
          title: 'Удалённый блок',
          kind: 'custom',
          updatedAt: newer,
        ),
      ],
    );

    final merged = ReportLayoutConfig.merge(local, remote);

    expect(merged.blocks, hasLength(2));
    expect(
      merged.blocks.firstWhere((item) => item.id == 'overview').visible,
      isFalse,
    );
    expect(merged.blocks.any((item) => item.id == 'custom-remote'), isTrue);
  });
}
