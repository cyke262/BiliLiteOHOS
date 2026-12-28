import { preferences } from '@kit.ArkData';

const STORE_NAME: string = 'bililite_play';

class PlaySettingsStore {
  private pref: preferences.Preferences | null = null;
  private backgroundPlay: boolean = false;
  private initPromise: Promise<void> | null = null;

  init(context: Context): Promise<void> {
    if (this.initPromise === null) {
      this.initPromise = this.load(context);
    }
    return this.initPromise;
  }

  private async load(context: Context): Promise<void> {
    this.pref = await preferences.getPreferences(context, STORE_NAME);
    this.backgroundPlay = this.pref.getSync('backgroundPlay', false) as boolean;
    AppStorage.setOrCreate('bgPlayEnabled', this.backgroundPlay);
  }

  isBackgroundPlayEnabled(): boolean {
    return this.backgroundPlay;
  }

  async setBackgroundPlay(enabled: boolean): Promise<void> {
    this.backgroundPlay = enabled;
    AppStorage.setOrCreate('bgPlayEnabled', enabled);
    if (this.pref !== null) {
      await this.pref.put('backgroundPlay', enabled);
      await this.pref.flush();
    }
  }
}

export const PlaySettings: PlaySettingsStore = new PlaySettingsStore();
