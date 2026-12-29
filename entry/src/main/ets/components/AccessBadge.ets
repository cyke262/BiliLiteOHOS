import { VideoAccess } from '../common/BiliApi';

export function accessLabel(access: number): string {
  if (access === VideoAccess.Charging) {
    return '充电专属';
  }
  if (access === VideoAccess.Member) {
    return '大会员专享';
  }
  if (access === VideoAccess.Paid) {
    return '付费视频';
  }
  return '';
}

function accessTextColor(access: number): string {
  if (access === VideoAccess.Charging) {
    return '#FFFF7FA8';
  }
  if (access === VideoAccess.Member) {
    return '#FFFFD27D';
  }
  return '#FF8FD0FF';
}

function accessFillColor(access: number): string {
  if (access === VideoAccess.Charging) {
    return '#FFFB7299';
  }
  if (access === VideoAccess.Member) {
    return '#FFD98B2B';
  }
  return '#FF3D8BFD';
}

// access 小角标：large=false 用在封面左上角（黑底彩字），large=true 用在详情页（实心彩底白字）
@Component
export struct AccessBadge {
  @Prop access: number = 0;
  @Prop large: boolean = false;

  build() {
    if (accessLabel(this.access).length > 0) {
      Text(accessLabel(this.access))
        .fontSize(this.large ? 11 : 9)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.large ? '#FFFFFFFF' : accessTextColor(this.access))
        .backgroundColor(this.large ? accessFillColor(this.access) : '#B3000000')
        .borderRadius(this.large ? 8 : 5)
        .padding(this.large
          ? { left: 9, right: 9, top: 4, bottom: 4 }
          : { left: 5, right: 5, top: 2, bottom: 2 })
        .maxLines(1)
    }
  }
}
