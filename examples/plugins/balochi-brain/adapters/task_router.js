// Pure offline routing policy. Candidates must be supplied by the host after
// readiness and permission checks. This module never loads or runs a model.
(function () {
  "use strict";
  const tasks = ["dialogue", "vocabulary", "grammar", "translation", "review"];
  function route(task, candidates) {
    if (!tasks.includes(task)) throw new Error("Unknown task");
    if (!Array.isArray(candidates)) throw new Error("Invalid candidates");
    const eligible = candidates.filter(c => c && c.enabled === true &&
      c.ready === true && c.local === true && typeof c.providerId === "string" &&
      c.providerId.length && typeof c.modelId === "string" && c.modelId.length &&
      Array.isArray(c.tasks) && c.tasks.includes(task));
    // Explicit user priority wins; original order breaks ties.
    eligible.sort((a,b) => (Number.isFinite(a.priority) ? a.priority : 1000) -
      (Number.isFinite(b.priority) ? b.priority : 1000));
    if (!eligible.length) return null;
    return {providerId: eligible[0].providerId, modelId: eligible[0].modelId, task};
  }
  globalThis.MichaelBalochiRouter = Object.freeze({route});
}());
