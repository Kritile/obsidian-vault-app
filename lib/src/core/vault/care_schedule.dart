import 'care_check_plan.dart';
import 'care_overview.dart';
import 'life_hub.dart';
import 'vault_models.dart';

enum CareScheduleIssue { duplicate, missingTarget, invalidPlan }

class CareScheduleEntry {
  const CareScheduleEntry({required this.sources,this.plan,this.target,this.due,this.issue});
  final List<ParsedNote> sources;
  final CareCheckPlan? plan;
  final CareOverviewRow? target;
  final CareCheckDue? due;
  final CareScheduleIssue? issue;
  bool get needsCheck=>due?.status==CareCheckStatus.today||due?.status==CareCheckStatus.overdue;
}

/// Only explicit configured check plans are listed. No interval or action is
/// inferred for unconfigured animals/plants. Duplicate plans, inaccessible
/// targets and malformed records never produce a computed due date.
List<CareScheduleEntry> careSchedule({
  required Iterable<ParsedNote> notes,
  required Iterable<LifeEvent> events,
  required DateTime now,
}){
  final local=notes.where((note)=>!note.document.remoteOnly&&!note.document.metadataOnly).toList(growable:false);
  final journal=events.toList(growable:false);
  final groups=<({String section,String path,String action}),List<({ParsedNote source,CareCheckPlan plan})>>{};
  final entries=<CareScheduleEntry>[];
  for(final source in local){
    final path=source.document.path;
    if(!path.startsWith('$carePlanFolder/'))continue;
    final plan=parseCareCheckPlan(source);
    if(plan==null){
      if(source.frontmatter['type']=='care-check-plan'||RegExp(r'^check-.*\.md$').hasMatch(path.split('/').last)){
        entries.add(CareScheduleEntry(sources:[source],issue:CareScheduleIssue.invalidPlan));
      }
      continue;
    }
    groups.putIfAbsent((section:plan.section,path:plan.targetPath,action:plan.action),()=>[])
      .add((source:source,plan:plan));
  }
  final rows=<({String section,String action}),Map<String,CareOverviewRow>>{};
  for(final group in groups.values){
    final plan=group.first.plan;
    final section=lifeSections.firstWhere((s)=>s.key==plan.section);
    final targets=rows.putIfAbsent((section:plan.section,action:plan.action),()=> {
      for(final row in careOverview(notes:local,section:section,events:journal,action:plan.action,now:now))
        row.note.document.path:row,
    });
    final target=targets[plan.targetPath];
    final sources=List<ParsedNote>.unmodifiable(group.map((item)=>item.source));
    if(group.length>1){
      entries.add(CareScheduleEntry(sources:sources,plan:plan,target:target,issue:CareScheduleIssue.duplicate));
    }else if(target==null){
      entries.add(CareScheduleEntry(sources:sources,plan:plan,issue:CareScheduleIssue.missingTarget));
    }else{
      entries.add(CareScheduleEntry(sources:sources,plan:plan,target:target,due:evaluateCareCheck(plan,target,now)));
    }
  }
  int rank(CareScheduleEntry entry)=>switch(entry.due?.status){
    CareCheckStatus.overdue=>0,CareCheckStatus.today=>1,CareCheckStatus.upcoming=>2,
    CareCheckStatus.paused=>3,null=>4,
  };
  entries.sort((a,b){
    final byRank=rank(a).compareTo(rank(b));
    if(byRank!=0)return byRank;
    final byDate=(a.due?.date??'').compareTo(b.due?.date??'');
    if(byDate!=0)return byDate;
    final byPath=(a.plan?.targetPath??a.sources.first.document.path)
      .compareTo(b.plan?.targetPath??b.sources.first.document.path);
    if(byPath!=0)return byPath;
    return (a.plan?.action??'').compareTo(b.plan?.action??'');
  });
  return List.unmodifiable(entries);
}
