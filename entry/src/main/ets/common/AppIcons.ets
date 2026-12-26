@Component
export struct SearchIcon {
  @Prop tint: string = '#FF1DB954';
  @Prop iconSize: number = 26;

  build() {
    SymbolGlyph($r('sys.symbol.magnifyingglass'))
      .fontSize(this.iconSize)
      .fontColor([this.tint])
  }
}

@Component
export struct SettingsIcon {
  @Prop tint: string = '#FF1DB954';
  @Prop iconSize: number = 26;

  build() {
    SymbolGlyph($r('sys.symbol.gearshape'))
      .fontSize(this.iconSize)
      .fontColor([this.tint])
  }
}

@Component
export struct PersonIcon {
  @Prop tint: string = '#FF1DB954';
  @Prop iconSize: number = 26;
  @Prop filled: boolean = false;

  build() {
    SymbolGlyph(this.filled ? $r('sys.symbol.person_fill') : $r('sys.symbol.person'))
      .fontSize(this.iconSize)
      .fontColor([this.tint])
  }
}

@Component
export struct ChevronLeftIcon {
  @Prop tint: string = '#FFE9F3ED';
  @Prop iconSize: number = 26;

  build() {
    SymbolGlyph($r('sys.symbol.chevron_left'))
      .fontSize(this.iconSize)
      .fontColor([this.tint])
  }
}

@Component
export struct ChevronRightIcon {
  @Prop tint: string = '#FF85988D';
  @Prop iconSize: number = 18;

  build() {
    SymbolGlyph($r('sys.symbol.chevron_right'))
      .fontSize(this.iconSize)
      .fontColor([this.tint])
  }
}

@Component
export struct ClockIcon {
  @Prop tint: string = '#FF1DB954';
  @Prop iconSize: number = 26;

  build() {
    SymbolGlyph($r('sys.symbol.clock'))
      .fontSize(this.iconSize)
      .fontColor([this.tint])
  }
}

@Component
export struct StarIcon {
  @Prop tint: string = '#FF1DB954';
  @Prop iconSize: number = 26;

  build() {
    SymbolGlyph($r('sys.symbol.star'))
      .fontSize(this.iconSize)
      .fontColor([this.tint])
  }
}
