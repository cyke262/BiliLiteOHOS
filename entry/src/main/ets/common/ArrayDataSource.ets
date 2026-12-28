// 通用数组数据源，供 LazyForEach 使用：列表只渲染视口附近的项
export class ArrayDataSource<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index: number = this.listeners.indexOf(listener);
    if (index >= 0) {
      this.listeners.splice(index, 1);
    }
  }

  // 整体替换（首次加载、刷新、过滤结果变化）
  setItems(items: T[]): void {
    this.items = items;
    this.listeners.forEach((listener: DataChangeListener): void => {
      listener.onDataReloaded();
    });
  }

  // 追加（分页加载更多）：只通知新增项，已构建的列表项保持不动
  appendItems(items: T[]): void {
    if (items.length === 0) {
      return;
    }
    const start: number = this.items.length;
    this.items = this.items.concat(items);
    this.listeners.forEach((listener: DataChangeListener): void => {
      for (let i = 0; i < items.length; i++) {
        listener.onDataAdd(start + i);
      }
    });
  }
}
