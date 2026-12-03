# Agent instructions — sycore_guard

Release and fix tracking is mandatory and defined in
[`docs/08-بروتوكول-الإصدارات.md`](docs/08-بروتوكول-الإصدارات.md).
Read it before changing behaviour, bumping a version, or creating a tag.

Non-negotiable rules:

- Follow `docs/08` exactly. Run `./tool/release_check.sh X.Y.Z` before tagging.
- Never create a tag if `flutter analyze` or `flutter test` fails.
- Keep `pubspec.yaml`, `CHANGELOG.md`, and the git tag on the same version.
- Do not tune thresholds or rewrite A36 gold labels without measurement.
- Keep the SDK UI-free and its public API stable.
- A roadmap item in `docs/07` becomes ✅ only after a pushed tag contains it.

## Current consumable release

`v0.5.0` (git tag only, not pub.dev). Two packages:

- `sycore_guard` — rules, arbiter, ingress/egress; no model required.
- `packages/sycore_guard_decima` — opt-in Decima model; host supplies the
  ~181 MB weights and the Android R8 keep rules.

Install snippets, model layout, measured limits and the provisional A40
caveat: [`docs/09-حالة-الاستهلاك.md`](docs/09-حالة-الاستهلاك.md).
