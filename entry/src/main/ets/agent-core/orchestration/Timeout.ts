export async function withTimeout<T>(operation: () => Promise<T>, timeoutMs: number,
  message: string = 'Operation timed out.', onTimeout?: () => void): Promise<T> {
  if (timeoutMs <= 0) {
    return operation();
  }
  let timer: number | undefined = undefined;
  let timeout = new Promise<T>((_resolve, reject): void => {
    timer = setTimeout((): void => {
      if (onTimeout !== undefined) {
        onTimeout();
      }
      reject(new Error(message));
    }, timeoutMs) as unknown as number;
  });
  try {
    return await Promise.race([operation(), timeout]);
  } finally {
    if (timer !== undefined) {
      clearTimeout(timer);
    }
  }
}
