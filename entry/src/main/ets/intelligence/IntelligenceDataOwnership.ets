export class IntelligenceDataOwnership {
  private readonly read: () => string;
  private readonly write: (scope: string) => void;
  constructor(read: () => string, write: (scope: string) => void) { this.read = read; this.write = write; }
  claim(scope: string): void {
    if (!scope.trim()) throw new Error('Missing data owner');
    const previous = this.read();
    if (previous.length === 0) this.write(scope);
    if (this.read() !== scope) throw new Error('本机采集记录归属于另一个账号，未导入当前账号。');
  }
}
