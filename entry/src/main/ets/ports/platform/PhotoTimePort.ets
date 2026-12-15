/** 读取照片的拍摄时间；读不到（截图、无拍摄信息、无权限）时返回 null。 */
export interface PhotoTimePort {
  takenAt: (uri: string) => Promise<string | null>;
}
