export async function register() {
  if (process.env.NEXT_RUNTIME === "nodejs") {
    const { startSweeper } = await import("./server/sweeper");
    startSweeper();
  }
}
