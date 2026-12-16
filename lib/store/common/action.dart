import '../../event/state_event.dart';
import 'state.dart';

void setFontSize(double size) {
  commonState.fontSize = size;
  stateEvent.fontSizeUpdated(size);
}

void setStatusbarHeight(double size) {
  if (commonState.statusbarHeight == size) return;
  commonState.statusbarHeight = size;
  stateEvent.statusbarHeightUpdated(size);
}

void setComponentId(String name, String id) {
  commonState.componentIds[name] = id;
  stateEvent.componentIdsUpdated({...commonState.componentIds});
}

void removeComponentId(String id) {
  String? name;
  for (final e in commonState.componentIds.entries) {
    if (e.value == id) {
      name = e.key;
      break;
    }
  }
  if (name == null) return;
  commonState.componentIds.remove(name);
  stateEvent.componentIdsUpdated({...commonState.componentIds});
}

void setNavActiveId(String id) {
  commonState.navActiveId = id;
  if (id != 'nav_setting') commonState.lastNavActiveId = id;
  stateEvent.navActiveIdUpdated(id);
}

void setLastNavActiveId(String id) {
  commonState.lastNavActiveId = id;
}

void setBgPic(String? pic) {
  commonState.bgPic = pic;
  stateEvent.bgPicUpdated(pic);
}
