# Delivery

- [Issue-to-merge and release procedure](../.agents/skills/app-launchpad/references/github-release.md)
- [Authorization and safety](../.agents/skills/app-launchpad/references/safety.md)
- [Evidence states](../.agents/skills/app-launchpad/references/evidence.md)
- [PR documentation and Pages workflow](../.agents/skills/app-launchpad/references/product-launch.md#documentation-on-every-pr)
- [Baseline repository ruleset](repository-ruleset.md)
- [Template versions and consumer upgrades](versioning.md)

## This project's delivery record

Record the chosen release path, verification and approval roles, and the actual branch and environment names here after discovery. Link the project's own board and views if it uses GitHub Projects.

Use the [release walkthrough](promotion-walkthrough.md) for a staged application or package.

## Project-local Dynatrace skills

The repository includes `dt-obs-frontends` and `dt-setup-ios` from the official Dynatrace skill library at commit `7b281cfd442f43f9225cc8a58bdfacc561873d0a`. The iOS installer’s argument hint and compatibility declaration are nested under metadata for Codex validation. Both distributions and their upstream Apache 2.0 licenses are in [.agents/skills/dt-obs-frontends](../.agents/skills/dt-obs-frontends/) and [.agents/skills/dt-setup-ios](../.agents/skills/dt-setup-ios/). The existing App Launchpad and dt-obs distributions come from the template revision in [project.json](../project.json). [Dynatrace source revision](https://github.com/Dynatrace/dynatrace-for-ai/tree/7b281cfd442f43f9225cc8a58bdfacc561873d0a/skills)
