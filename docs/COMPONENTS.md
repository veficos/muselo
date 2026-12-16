# 组件与应用外壳 API（screens 同事使用）

所有尺寸参数如无特别说明均为**已缩放的逻辑像素**（调用方用 `scaleSizeW/H` 计算）；`size`/`fontSize` 类参数为**设计尺寸**（组件内部用 `setSpText`/`scaleSizeW` 缩放，与原 RN props 一致）。
颜色一律来自 `context.theme.color('c-xxx')`。

命令式方法统一用 `GlobalKey<XxxState>` 调用：
```dart
final popupKey = GlobalKey<MuseloPopupState>();
MuseloPopup(key: popupKey, title: '...', child: ...);   // 放在 build 树中任意位置（自身不占空间）
popupKey.currentState?.setVisible(true);
```

## 1. 弹层基础说明（Modal / Dialog / Popup / Menu）

- `MuseloModal` 在 `setVisible(true)` 时向**根 Navigator** 推入一个透明 `PopupRoute`（fade 300ms），所以：
  - 模态内容能用 `context.theme` / `context.t`，但拿不到页面私有的 InheritedWidget；
  - 宿主 Widget rebuild 时，模态内容会在下一帧自动刷新（可以直接依赖宿主 State 的字段）；
  - 按返回键 → `keyHide`；点背景 → `bgHide`。**内容区域请用 `MuseloStopTap` 包裹**，防止点击冒泡到背景（对应 RN `onStartShouldSetResponder={() => true}`）。MuseloDialog/MuseloPopup/MuseloMenu 已经自带。
- 宿主被 dispose 时模态会自动关闭。

## 2. components/common

| 文件 | 类 | 主要参数 | 命令式（State 方法） |
|---|---|---|---|
| button.dart | `MuseloButton` | `child`, `onPress`, `onLongPress`, `disabled`(opacity .3), `rippleColor`(默认 c-primary-light-200-alpha-700), `padding`, `margin`, `width`, `height`, `color`(背景), `borderRadius`, `border`, `alignment`, `constraints` | – |
| button.dart | `MuseloTouchableOpacity` | `child`, `onPress`, `onLongPress`, `activeOpacity`=0.2, `disabled`, `padding` | `measure()` |
| button.dart | `MuseloTouchableHighlight` | `child`, `onPress`, `underlayColor`, `borderRadius` | – |
| button_primary.dart | `MuseloButtonPrimary` | `text` 或 `child`, `size`=14, `disabled`, `onPress` | – |
| badge.dart | `MuseloBadge(text, type:)` | type: `'normal'|'secondary'|'tertiary'` | – |
| check_box/index.dart | `MuseloCheckBox` | `check`, `onChange(bool)`, `label` 或 `child`, `disabled`, `need`, `size`=1, `marginRight`, `marginBottom`(设计尺寸), `helpTitle`, `helpDesc` | – |
| check_box/checkbox.dart | `MuseloCheckboxIcon` | `status`('checked'/'unchecked'/'indeterminate'), `onPress`, `disabled`, `size`, `tintColorTrue`, `tintColorFalse` | – |
| modal.dart | `MuseloModal` | `child`, `onHide`, `keyHide`=true, `bgHide`=true, `bgColor`=透明, `duration` | `setVisible(bool)` |
| modal.dart | `MuseloStopTap(child:)` | 阻止点击冒泡到模态背景 | |
| dialog.dart | `MuseloDialog` | `child`, `title`, `onHide`, `keyHide`, `bgHide`, `closeBtn`=true, `height`/`heightFactor`(屏幕比例，替代 `'80%'`), `width`(内容不支持 intrinsic 尺寸时**必须**传，例如含 ListView/Wrap) | `setVisible(bool)` |
| confirm_alert.dart | `MuseloConfirmAlert` | `text` 或 `child`, `title`, `onCancel`, `onConfirm`, `onHide`, `cancelText`, `confirmText`(空则用 cancel/confirm 词条), `showConfirm`, `disabledConfirm`, `reverseBtn`, `keyHide`, `bgHide`, `closeBtn`, `width` | `setVisible(bool)`。点击取消会自动关闭；点击确认**不会**自动关闭（与原版一致） |
| popup.dart | `MuseloPopup` | `child`, `title`, `position`('top'/'left'/'right'/'bottom'), `onHide`, `keyHide`, `bgHide`, `closeBtn` | `setVisible(bool)` |
| menu.dart | `MuseloMenu` | `menus: List<MuseloMenuItem>`, `onPress(MuseloMenuItem)`, `onHide`, `width`/`height`(菜单项尺寸，默认 scaleSizeW(100)/scaleSizeH(40)), `fontSize`=15, `center`, `activeId` | `show(MenuPosition)` |
| menu.dart | `MuseloMenuItem(action, label, {disabled})`, `MenuPosition(x,y,w,h)` | | |
| file_select.dart | `MuseloFileSelect()` | – | `show(ReadOptions, void Function(String path) onSelect)` |
| choose_path/index.dart | `MuseloChoosePath` | `onConfirm(String path)` | `show(ReadOptions(title:, dirOnly:, filter:))` |
| choose_path/index.dart | `selectFile({extTypes, toPath}) → Future<String?>` | 系统文件选择并复制到 toPath | |
| image.dart | `MuseloImage` | `url`(http(s)/file:///绝对路径/assets/…/null), `width`, `height`, `fit`=cover, `borderRadius`, `border`, `cache`=true, `onError(url)`, `heroTag`(共享元素，对应 nativeID) | – ；空/失败显示 "Muselo" 占位 |
| image.dart | `MuseloEmptyPic`, `imageProviderOf(url)`, `getSize(uri) → Future<Size>`, `defaultHeaders` | | |
| image_background.dart | `MuseloImageBackground` | `source`(url), `fit`, `width`, `height`, `backgroundColor`, `blurRadius`, `child` | 顶层 `prefetch(url)` |
| input.dart | `MuseloInput` | `value`(受控，可选), `onChangeText`, `onClearText`, `onSubmitEditing`, `onBlur`, `onFocus`, `clearBtn`, `size`=14, `placeholder`, `multiline`, `numberOfLines`, `autoFocus`, `editable`, `secureTextEntry`, `keyboardType`, `returnKeyType`, `textAlign`, `maxLength`, `backgroundColor`, `borderRadius`, `height`(默认 scaleSizeH(32)), `padding`, `minWidth`, `color` | `focus()`, `blur()`, `isFocused()` |
| loading.dart | `MuseloLoading` | `size`=15, `label`, `color` | – |
| loading_mask.dart | `MuseloLoadingMask` | `visible`(可选受控)；**必须放在 Stack 中**（自身为 Positioned.fill） | `setVisible(bool)` |
| slider.dart | `MuseloSlider` | `value`, `minimumValue`, `maximumValue`, `step`, `onSlidingStart`, `onSlidingComplete`, `onValueChange` | – |
| status_bar.dart | `MuseloStatusBar({child})` | 透明沉浸状态栏，图标颜色随主题明暗 | 静态：`MuseloStatusBar.setBarStyle('light-content'|'dark-content')` |
| icon.dart / text.dart | `MuseloIcon(name, size:, rawSize:, color:)` / `MuseloText(text, size:, color:, numberOfLines:, textAlign:, fontWeight:, lineHeight:, selectable:)` | 已有 | |

## 3. 其它 components

| 文件 | 类 | 参数 | 命令式 |
|---|---|---|---|
| page_content.dart | `PageContent(child:)` | 页面根容器：主题 bg-image / 动态模糊背景(bgPic) / 状态栏沉浸 / SizeView（维护 statusbarHeight 与 windowSizeTools）。内容需自行加状态栏高度（`StatusbarHeightBuilder`） | – |
| size_view.dart | `SizeView()` | PageContent 已包含 | – |
| source_selector.dart | `SourceSelector` | `onSourceChange(String)`, `fontSize`=15, `center`, `height` | `setSourceList(List<String>, String active)`；顶层 `sourceListI18n(context, list, sourceNameType)` |
| search_tip_list/index.dart | `SearchTipList<T>` | `renderItem(ctx, item, index)`, `itemExtent`, `onPressBg`；放在 Stack 中 | `setHeight(double)`（先调用）, `setList(List<T>)` |
| timeout_exit_edit_modal.dart | `TimeoutExitEditModal(timeInfo:)` + `TimeInfoBuilder(builder: (ctx, TimeInfo))`（= useTimeInfo） | | `show()`；顶层 `formatTime(int)` |
| desktop_lyric_enable.dart | `DesktopLyricEnable()` | | `setEnabled(bool)` |
| metadata_edit_modal/index.dart | `MetadataEditModal(onUpdate: (Metadata) {})` | | `show(filePath)` |
| music_add_modal/index.dart | `MusicAddModal(onAdded:)` | | `show(MusicAddSelectInfo(musicInfo:, listId:, isMove:))` |
| music_multi_add_modal/index.dart | `MusicMultiAddModal(onAdded:)` | | `show(MusicMultiAddSelectInfo(selectedList:, listId:, isMove:))` |
| online_list/index.dart | `OnlineList` | `onLoadMore`, `onRefresh: Future<void> Function()?`（Future 完成即收起刷新指示器）, `onPlayList(index)`, `progressViewOffset`, `listHeader`(= ListHeaderComponent), `checkHomePagerIdle`, `rowType`('full'/'medium') | `setList(list, {isAppend, showSource})`, `setStatus('loading'|'refreshing'|'end'|'error'|'idle')` |
| online_list/list_action.dart | `handlePlay`, `handlePlayLater`, `handleShare`, `clearMusicUrl`, `handleDislikeMusic` | 与原同名 | |
| player/progress.dart | `MuseloProgress(progress:0..1, duration:秒, buffered:0..1, paddingTop:)` | 拖动结束 `appEvent.setProgress(p*duration)` | – |
| player/progress_bar.dart | `MuseloProgressBar(progress:, duration:, buffered:)` | 播放详情页带圆点进度条 | – |
| player/player_bar/index.dart | `PlayerBar()` | 底部播放栏；封面 Hero tag = `'playDetail_pic'`（`playDetailPicHeroTag`） | – |

## 4. Hooks 等价物

- `lib/store/common/hook.dart`：`FontSizeBuilder`、`StatusbarHeightBuilder`、`NavActiveIdBuilder`、`BgPicBuilder`、`AssertApiSupportBuilder(source:)`；`onPageVisible(names, cb) → cancel`；`PageVisibleListener` mixin（`listenPageVisible(names, cb)`）。
- `lib/store/version/hook.dart`：`VersionInfoBuilder`、`VersionDownloadProgressBuilder`、`VersionIgnoreBuilder`。
- `lib/utils/hooks/index.dart`：`KeyboardBuilder`、`WindowSizeBuilder`、`HorizontalModeBuilder`、`BackHandler(onBack: () => bool, child:)` / `addBackHandler(fn) → cancel`、`AnimatedColorBuilder(color:)`、`AnimatedNumberBuilder(value:)`、`AnimateOnceNumberBuilder`、`DragHelper`（useDrag）、`LayoutSizeBuilder`。useUnmounted → `State.mounted`。
- `lib/utils/scroll.dart`：`scrollTo(ScrollController, to, {duration, fn, delay}) → cancel`。

## 5. 导航（lib/navigation/navigation.dart）

屏幕 Widget 构造参数约定（`register_screens.dart`）：
- `Home({required String componentId})`、`PlayDetail({required String componentId})`
- `SonglistDetail({required String componentId, required Map<String, dynamic> info})`
- `Comment({required String componentId, Map<String, dynamic>? musicInfo})`

屏幕在 `initState` 中调用 `setComponentId(ComponentIds.xxx, widget.componentId)`（与原版一致），出栈时自动 `removeComponentId`。

| 函数 | 说明 |
|---|---|
| `pushHomeScreen()` | 设为根页面 |
| `pushPlayDetailScreen([componentId, skipAnimation=false])` | push 时淡入 + Hero（tag `playDetail_pic`），pop 时右滑出 |
| `pushSonglistDetailScreen(componentId?, Map info)` | Hero tag 建议 `'songlistDetail_pic_${info['id']}'` |
| `pushCommentScreen([componentId, musicInfo])` | |
| `pop([componentId])` / `dismissOverlay(componentId)` | componentId 为空时 pop 当前页 |
| `showVersionModal()` / `dismissVersionModal()` / `showSyncModeModal()` | 覆盖层（透明路由） |
| `onModalDismissed(id, fn) → cancel` | |
| `onNavigationComponentDidAppear(id, fn)` | 返回 cancel |
| `listenLaunchEvent()`, `onAppLaunched(fn)`, `init(callback)` | 启动流程用 |
| `museloNavigatorObserver` | 已挂到 MaterialApp |

toast / tipDialog / confirmDialog 见 `lib/utils/tools.dart`。

## 6. core/common.dart

`initSetting`、`updateSetting`、`setLanguage`、`exitApp(reason)`、`setFontSize`、`setStatusbarHeight`、`setComponentId(name, id)`、`removeComponentId(id)`、`setNavActiveId`、`checkStoragePermissions`、`requestStoragePermission → bool?`（null=永久拒绝）、`setBgPic`、`bindAppEventNav`。
状态：`lib/store/common/state.dart` `commonState`（fontSize/statusbarHeight/componentIds/navActiveId/lastNavActiveId/bgPic）。
