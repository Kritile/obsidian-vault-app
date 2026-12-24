import 'life_hub.dart';
import 'vault_index.dart';

/// Reuse parsed history across filter changes within a workspace. A rebuild
/// of the index, changed exclusion rules or a different index invalidates it.
class LifeHistoryCache {
  VaultIndex? _index;
  int? _revision;
  List<String> _rules=const [];
  List<LifeEvent> _events=const [];

  List<LifeEvent> read(VaultIndex index,Iterable<String> excluded){
    final rules=List<String>.of(excluded);
    if(identical(index,_index)&&_revision==index.revision&&_same(rules,_rules))return _events;
    final events=List<LifeEvent>.unmodifiable(lifeHistory(index.notes,excluded:rules));
    _index=index;_revision=index.revision;_rules=rules;_events=events;
    return events;
  }

  bool _same(List<String> a,List<String> b){
    if(a.length!=b.length)return false;
    for(var i=0;i<a.length;i++){if(a[i]!=b[i])return false;}
    return true;
  }

  void clear(){_index=null;_revision=null;_rules=const [];_events=const [];}
}
