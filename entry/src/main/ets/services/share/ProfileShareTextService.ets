export class ProfileShareTextService {
  compact(text: string, maxLength: number): string {
    return this.limit(text.trim().replace(/\s+/g, ' '), maxLength);
  }

  limit(text: string, maxLength: number): string {
    let value = text.trim();
    if (value.length <= maxLength) return value;
    return value.substring(0, Math.max(0, maxLength - 3)) + '...';
  }
}
