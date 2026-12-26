export function formatCount(count: number): string {
  if (count >= 100000000) {
    return `${(count / 100000000).toFixed(1)}亿`;
  }
  if (count >= 10000) {
    return `${(count / 10000).toFixed(1)}万`;
  }
  return String(count);
}

export function formatDurationSec(sec: number): string {
  const total: number = Math.max(0, Math.floor(sec));
  const h: number = Math.floor(total / 3600);
  const m: number = Math.floor((total % 3600) / 60);
  const s: number = total % 60;
  if (h > 0) {
    return `${h}:${m.toString().padStart(2, '0')}:${s.toString().padStart(2, '0')}`;
  }
  return `${m.toString().padStart(2, '0')}:${s.toString().padStart(2, '0')}`;
}

function twoDigits(n: number): string {
  return n.toString().padStart(2, '0');
}

export function formatHistoryTime(viewAtSec: number): string {
  if (viewAtSec <= 0) {
    return '';
  }
  const date: Date = new Date(viewAtSec * 1000);
  const now: Date = new Date();
  const startToday: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const startYesterday: number = startToday - 24 * 3600 * 1000;
  const t: number = date.getTime();
  const hm: string = `${twoDigits(date.getHours())}:${twoDigits(date.getMinutes())}`;
  if (t >= startToday) {
    return `今天 ${hm}`;
  }
  if (t >= startYesterday) {
    return `昨天 ${hm}`;
  }
  if (date.getFullYear() === now.getFullYear()) {
    return `${twoDigits(date.getMonth() + 1)}-${twoDigits(date.getDate())} ${hm}`;
  }
  return `${date.getFullYear()}-${twoDigits(date.getMonth() + 1)}-${twoDigits(date.getDate())}`;
}

// 投稿时间（卡片预览用）：近期显示相对时间，较早显示日期
export function formatPublishDate(sec: number): string {
  if (sec <= 0) {
    return '';
  }
  const date: Date = new Date(sec * 1000);
  const now: Date = new Date();
  const diffMs: number = now.getTime() - date.getTime();
  if (diffMs < 60000) {
    return '刚刚';
  }
  const mins: number = Math.floor(diffMs / 60000);
  if (mins < 60) {
    return `${mins}分钟前`;
  }
  const hours: number = Math.floor(mins / 60);
  if (hours < 24) {
    return `${hours}小时前`;
  }
  const today: number = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const dateDay: number = new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
  const dayDiff: number = Math.round((today - dateDay) / 86400000);
  if (dayDiff === 1) {
    return `昨天 ${twoDigits(date.getHours())}:${twoDigits(date.getMinutes())}`;
  }
  if (dayDiff > 1 && dayDiff < 4) {
    return `${dayDiff}天前`;
  }
  if (date.getFullYear() === now.getFullYear()) {
    return `${twoDigits(date.getMonth() + 1)}-${twoDigits(date.getDate())}`;
  }
  return `${date.getFullYear()}-${twoDigits(date.getMonth() + 1)}-${twoDigits(date.getDate())}`;
}

// 投稿时间（详情页用）：完整年月日与时分
export function formatPublishDateTime(sec: number): string {
  if (sec <= 0) {
    return '';
  }
  const d: Date = new Date(sec * 1000);
  return `${d.getFullYear()}-${twoDigits(d.getMonth() + 1)}-${twoDigits(d.getDate())} ` +
    `${twoDigits(d.getHours())}:${twoDigits(d.getMinutes())}`;
}
