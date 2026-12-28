// B 站图床缩略图：按组件实际显示尺寸请求，避免下载并解码整张原图
// 图床处理参数格式：<原图地址>@<宽>w_<高>h_1c.webp（1c 表示居中裁剪）
function isBiliImageHost(url: string): boolean {
  return url.indexOf('hdslb.com/') >= 0 || url.indexOf('biliimg.com/') >= 0;
}

export function imageThumb(url: string, width: number, height: number): string {
  if (url.length === 0 || !isBiliImageHost(url)) {
    return url;
  }
  let base: string = url;
  let query: string = '';
  const q: number = base.indexOf('?');
  if (q >= 0) {
    query = base.substring(q);
    base = base.substring(0, q);
  }
  // 动图保留原图，避免转换后丢失动画
  if (base.endsWith('.gif')) {
    return url;
  }
  // 去掉已有的处理参数，重新按当前显示尺寸请求
  const at: number = base.lastIndexOf('@');
  const slash: number = base.lastIndexOf('/');
  if (at > slash) {
    base = base.substring(0, at);
  }
  return `${base}@${width}w_${height}h_1c.webp${query}`;
}
