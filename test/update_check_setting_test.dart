import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/config/default_setting.dart';
import 'package:muselo/core/version.dart';
import 'package:muselo/store/setting/state.dart';
import 'package:muselo/store/version/state.dart';

void main() {
  test('update checks are off by default', () {
    expect(defaultSetting['common.checkUpdate'], isFalse);
    expect(versionState.versionInfo.status, 'unchecked');
  });

  test('the automatic check does nothing while the setting is off', () async {
    settingState.setting['common.checkUpdate'] = false;
    expect(autoCheckUpdateEnabled, isFalse);
    await checkUpdate();
    expect(versionState.versionInfo.status, 'unchecked');
    expect(versionState.showModal, isFalse);
  });
}
