// Node buttons and downstream runs share an in-flight preparation request.
const pending = new WeakMap();
export function prepareOnce(rf, id, key, work) {
  let jobs = pending.get(rf.getNodes);
  if (!jobs) { jobs = new Map(); pending.set(rf.getNodes, jobs); }
  const previous = jobs.get(id);
  if (previous?.key === key) return previous.promise;
  const job = {key};
  job.promise = (previous ? previous.promise.catch(() => {}).then(work) : Promise.resolve().then(work))
    .finally(() => { if (jobs.get(id) === job) jobs.delete(id); });
  jobs.set(id, job);
  return job.promise;
}
