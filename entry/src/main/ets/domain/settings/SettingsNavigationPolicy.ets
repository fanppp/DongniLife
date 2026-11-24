export enum SettingsSectionId {
  PersonalPrivacy = 0, DataCollection = 1, ModelAgents = 2, StorageAbout = 4,
  CloudModelAdvanced = 5, CalendarAnalysis = 6, MailAnalysis = 7, OcrCollection = 9, MapCollection = 10
}

export const SETTINGS_SECTION_NONE: number = -1;

export function normalizeSettingsSectionId(id: number): number {
  if (id === SettingsSectionId.PersonalPrivacy || id === SettingsSectionId.DataCollection ||
    id === SettingsSectionId.ModelAgents || id === SettingsSectionId.StorageAbout ||
    id === SettingsSectionId.CloudModelAdvanced || id === SettingsSectionId.CalendarAnalysis ||
    id === SettingsSectionId.MailAnalysis || id === SettingsSectionId.OcrCollection ||
    id === SettingsSectionId.MapCollection) return id;
  return SETTINGS_SECTION_NONE;
}

export function isSettingsSectionSelected(id: number): boolean {
  return normalizeSettingsSectionId(id) !== SETTINGS_SECTION_NONE;
}

export function settingsParentSection(id: number): number {
  if (id === SettingsSectionId.CalendarAnalysis || id === SettingsSectionId.MailAnalysis ||
    id === SettingsSectionId.OcrCollection || id === SettingsSectionId.MapCollection) return SettingsSectionId.DataCollection;
  return id === SettingsSectionId.CloudModelAdvanced ? SettingsSectionId.ModelAgents : SETTINGS_SECTION_NONE;
}
