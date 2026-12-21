// Balochi Brain plugin entrypoint template.
// Implement only synchronous JSON callbacks documented by Michael Plugin API.
// The host validates all returned JSON and retains ownership of permissions,
// model execution, storage and device APIs.
globalThis.MichaelPlugin = Object.freeze({
  onCommand(input) {
    // TODO: implement the teacher-led lesson start workflow.
    // The user is the teacher; Michael is the student.
    return null;
  },
  onContext(input) {
    // TODO: return only relevant, teacher-approved Balochi context.
    return null;
  },
  onConversationMessage(input) {
    // TODO: implement bounded lesson state transitions and answer evaluation.
    return null;
  },
  onTick(input) {
    return null;
  }
});
