import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Session } from '../common/Session';
import { Theme } from '../common/Theme';
import { PlaySettings } from '../common/PlaySettings';
import { CdnPicker } from '../common/CdnPicker';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    void Session.init(this.context);
    void Theme.init(this.context);
    void PlaySettings.init(this.context);
    void CdnPicker.init(this.context);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/HomePage', (err) => {
      if (err.code) {
        console.error('BiliLite', `loadContent failed: ${err.code} ${err.message}`);
      } else {
        void Theme.applySystemBar();
      }
    });
  }

  onForeground(): void {
    void Session.init(this.context);
  }

  onBackground(): void {
    this.context.eventHub.emit('biliAppBackground');
  }
}
