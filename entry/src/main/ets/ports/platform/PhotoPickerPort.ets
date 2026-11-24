export interface PhotoPickerPort {
  selectImageUris(maxSelectNumber: number): Promise<string[]>;
}
