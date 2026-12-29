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

// 实心主色：白字对比度足够，浅色/深色主题下都醒目
export function accessColor(access: number): string {
  if (access === VideoAccess.Charging) {
    return '#FFEF4E86';
  }
  if (access === VideoAccess.Member) {
    return '#FFCC7F1F';
  }
  return '#FF2E7CF6';
}

// 详情页/文字区的徽标（实心彩底白字）
@Component
export struct AccessBadge {
  @Prop access: number = 0;
  @Prop large: boolean = false;

  build() {
    if (accessLabel(this.access).length > 0) {
      Text(accessLabel(this.access))
        .fontSize(this.large ? 12 : 11)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFFFF')
        .backgroundColor(accessColor(this.access))
        .borderRadius(this.large ? 10 : 7)
        .padding(this.large
          ? { left: 11, right: 11, top: 5, bottom: 5 }
          : { left: 8, right: 8, top: 3, bottom: 3 })
        .maxLines(1)
    }
  }
}

// 列表封面左上角贴角彩带：实心彩底白字，左上圆角贴合封面圆角、右下圆角收尾
@Component
export struct AccessCornerBadge {
  @Prop access: number = 0;

  build() {
    if (accessLabel(this.access).length > 0) {
      Text(accessLabel(this.access))
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFFFF')
        .backgroundColor(accessColor(this.access))
        .borderRadius({ topLeft: 14, bottomRight: 10 })
        .padding({ left: 9, right: 9, top: 4, bottom: 4 })
        .maxLines(1)
    }
  }
}

// 列表卡片文字区的紧凑标签，与封面角标同色
@Component
export struct AccessTag {
  @Prop access: number = 0;

  build() {
    if (accessLabel(this.access).length > 0) {
      Text(accessLabel(this.access))
        .fontSize(10)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFFFF')
        .backgroundColor(accessColor(this.access))
        .borderRadius(6)
        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        .maxLines(1)
    }
  }
}
