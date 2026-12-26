import { describe, expect, it, vi } from "vitest";

const pool = vi.hoisted(() => ({
  reads: [] as Array<() => void>,
  workers: 0,
  run: vi.fn(),
}));

vi.mock("openclaw/plugin-sdk/process-runtime", async (importOriginal) => ({
  ...(await importOriginal<typeof import("openclaw/plugin-sdk/process-runtime")>()),
  WorkerTaskPool: class {
    getSnapshot = () => ({ workers: pool.workers, workersCreated: pool.workers, activeTasks: 0 });
    run = pool.run;
  },
}));

describe("memory retrieval while a stopped reader loads", () => {
  it("holds only the reads that arrive during the load", async () => {
    pool.run.mockImplementation(() => {
      pool.workers = 1;
      return new Promise((resolve) => {
        pool.reads.push(() => resolve({ kind: "prewarm" }));
      });
    });
    const { prewarmMemorySearchWorker } = await import("./manager-cpu-worker-runtime.js");
    const settle = () =>
      new Promise<void>((resolve) => {
        setImmediate(resolve);
      });

    const cold = prewarmMemorySearchWorker();
    const duringLoad = prewarmMemorySearchWorker();
    expect(pool.run).toHaveBeenCalledTimes(1);

    pool.reads[0]?.();
    await settle();
    expect(pool.run).toHaveBeenCalledTimes(2);

    // The queued read is still running: a new one does not wait for it.
    const afterLoad = prewarmMemorySearchWorker();
    expect(pool.run).toHaveBeenCalledTimes(3);

    pool.reads[1]?.();
    pool.reads[2]?.();
    await Promise.all([cold, duringLoad, afterLoad]);
  });
});
