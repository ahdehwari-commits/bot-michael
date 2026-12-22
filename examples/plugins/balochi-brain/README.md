# Balochi Brain plugin template

This is a source template for a future signed Michael plugin, not an installable
signed package and not a working AI engine.

- The user is the teacher; Michael is the Balochi student.
- The manifest contributes a `training` model provider and editable settings.
- The adapter follows Model Provider Adapter Protocol 1.0.
- The declared `balochi.runtime` is intentionally not implemented by the app.
  The provider therefore remains installed but unavailable until a compatible
  trusted host driver and validated model are added.
- Replace sample publisher/key IDs, validate the package, then sign it with the
  publisher's private key outside the plugin package.

See `docs/MICHAEL_BALOCHI_BRAIN_PLUGIN_AUTHORING_1.0.md` for the complete
workflow, privacy constraints, model checks and release checklist.
