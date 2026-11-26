interface IntelligenceKeyLookupError { code?: number; }
export async function intelligenceKeyExists(query: () => Promise<boolean>): Promise<boolean> {
  try { return await query(); }
  catch (error) {
    if ((error as IntelligenceKeyLookupError).code === 12000011) return false;
    throw error as Error;
  }
}
