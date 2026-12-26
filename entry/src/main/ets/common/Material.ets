import { CommonModifier, uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';

/**
 * 玻璃胶囊底板：系统支持沉浸光感时用原生 ImmersiveMaterial，
 * 否则回退到组件模糊 + 半透明底色，保证观感一致。
 */
class GlassSurfaceModifier extends CommonModifier {
  private readonly fallbackColor: ResourceColor;
  private readonly blurStyle: BlurStyle;
  private readonly style: uiMaterial.ImmersiveStyle;

  constructor(fallbackColor: ResourceColor, blur: BlurStyle, style: uiMaterial.ImmersiveStyle) {
    super();
    this.fallbackColor = fallbackColor;
    this.blurStyle = blur;
    this.style = style;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    instance.backgroundColor(this.fallbackColor);
    if (deviceInfo.sdkApiVersion >= 26) {
      try {
        if (uiMaterial.isImmersiveMaterialSupported()) {
          const material: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
            style: this.style,
            applyShadow: true,
            interactive: false
          });
          instance.systemMaterial(material);
          return;
        }
      } catch (e) {
        console.info('BiliLite', `immersive material failed: ${JSON.stringify(e)}`);
      }
    }
    try {
      instance.backgroundBlurStyle(this.blurStyle);
    } catch (e) {
      console.info('BiliLite', `blur style failed: ${JSON.stringify(e)}`);
    }
  }
}

export function glassSurface(fallbackColor: ResourceColor = '#66151D19',
  blur: BlurStyle = BlurStyle.COMPONENT_ULTRA_THICK,
  style: uiMaterial.ImmersiveStyle = uiMaterial.ImmersiveStyle.THIN): GlassSurfaceModifier {
  return new GlassSurfaceModifier(fallbackColor, blur, style);
}

export function glassStyle(thin: boolean = true): uiMaterial.ImmersiveStyle {
  return thin ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.REGULAR;
}
