import '../../event/state_event.dart';
import 'state.dart';

// 修改 commonState 的入口：每个函数更新字段后通过 stateEvent 广播对应事件，界面由 hook.dart 中的 Builder 监听。

/// 设置全局字号缩放比例。
void setFontSize(double size) {
  commonState.fontSize = size;
  stateEvent.fontSizeUpdated(size);
}

/// 设置状态栏高度；值未变化时不广播。
void setStatusbarHeight(double size) {
  if (commonState.statusbarHeight == size) return;
  commonState.statusbarHeight = size;
  stateEvent.statusbarHeightUpdated(size);
}

/// 登记页面 [name]（ComponentIds 中的名称）对应的组件 id，并广播新的映射副本。
void setComponentId(String name, String id) {
  commonState.componentIds[name] = id;
  stateEvent.componentIdsUpdated({...commonState.componentIds});
}

/// 页面关闭时按组件 id 移除登记；未登记时不广播。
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

/// 切换当前导航项；切到设置页以外的导航项时同时记为「上一个导航项」，用于从设置返回。
void setNavActiveId(String id) {
  commonState.navActiveId = id;
  if (id != 'nav_setting') commonState.lastNavActiveId = id;
  stateEvent.navActiveIdUpdated(id);
}

void setLastNavActiveId(String id) {
  commonState.lastNavActiveId = id;
}

/// 设置背景图（null 表示无背景图）。
void setBgPic(String? pic) {
  commonState.bgPic = pic;
  stateEvent.bgPicUpdated(pic);
}
