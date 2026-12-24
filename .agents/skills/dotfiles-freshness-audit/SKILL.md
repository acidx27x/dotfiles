---
name: dotfiles-freshness-audit
description: >-
  Audit upstream changes against the tools, plugins and integrations used in this dotfiles
  repository. Use for read-only freshness reviews, upgrade readiness, deprecations, changed
  defaults and opportunities to simplify or adopt new features.
---

# Dotfiles freshness audit

Answer **what should I fix, try, simplify or deliberately keep given how I use these tools?** Judge
each change against a real workflow. A newer release alone is insufficient reason to upgrade.

## Set scope and dates

Interpret requests in natural language. For example, `$dotfiles-freshness-audit focused nvim zellij`
covers those tools and their directly affected integrations.

- **full** (default) inventories every discovered component and reviews upstream changes for each.
- **quick** prioritizes breakage, deprecations, upcoming removals and changed defaults.
- **modernize** looks for useful features, simpler native alternatives and obsolete workarounds.
  Focus on existing tools and direct replacements unless asked to explore more broadly.
- **focused** limits the inventory to the named tools and their integration paths.

Use the preceding 12 months through today unless given a boundary such as `since 2026-06-01`. Report
exact start and end dates. Include active deprecations and older changes needed to assess current
pins or workarounds. For installed versions or pins predating the window, trace intervening
migrations and name any gaps. Git history can explain a decision but cannot date a previous review.
If asked for changes since a review without a reliable date or revision, explain the uncertainty and
offer the default window. State what any supplied revision actually covers.

## Keep the audit read-only

Apply these limits to all participants. Leave the checkout, documentation, lockfiles, installed
software, package metadata, user configuration and editor state untouched. Avoid commands that
refresh metadata, bootstrap plugins or write through deployed links. Resolve executables and probe
help or versions without starting live profiles. For shell startup, potentially stateful probes and
behavioral checks, use disposable projects outside the checkout with copied inputs and isolated
home, config, data, state and cache paths. Skip unsafe checks and report the gap. Never send private
configuration, local overrides or credentials to external sources.

Keep the inventory and research notes in memory. Leave no audit directories, generated inventories,
baselines, dismissal records or automatic history. Return the report in chat. For a long report,
offer a temporary Markdown copy outside the repository and create it only on request.

## Map the deployed setup

Start with `AGENTS.md`, `README.md`, `setup/AGENTS.md` and applicable repository skills. The lead or
explorer traces the relevant paths from the repository root. Read nearby comments, package docs,
platform guides and applicable instructions before assessing a change.

- Compare `setup/stow.sh` and `stow/profiles/{linux,macos}.txt` for shared and OS-specific
  selections, link targets and folding rules. Follow `setup/dotter.ps1`, `windows/dotter/profiles/`
  and `windows/dotter/global.toml` for Windows selections, destinations and prerequisites. Profiles
  allow selective deployment. Check actual links and, on Windows, the wrapper's
  `active-packages.json` when accessible. Otherwise label deployment unverified.
- Trace installation separately through `setup/homebrew.sh`, `brew/.config/homebrew/Brewfile`,
  `setup/homebrew-shared/Brewfile`, `setup/scoop.ps1`, `windows/scoop/Scoopfile.jsonc`,
  `mise/.config/mise/config.toml` and other installers found in the tree. Distinguish install-only
  entries, optional integrations and runtime requirements.
- Follow shell startup modules, editor imports, plugin locks, executable lookups, formatters,
  language servers, debug adapters and extension declarations. Check machine-local overrides where
  accessible, fallback paths and cross-package consumers. For a shortcut, trace terminal,
  multiplexer, shell and editor on each affected platform.
- For Neovim, read `nvim/README.md` and follow
  [Neovim maintenance](../dotfiles-nvim-maintenance/SKILL.md) within the audit limits above.
  Enumerate the `plugins` map in `nvim/.config/nvim/nvim-pack-lock.json` afresh every time Neovim is
  in scope. Reconcile with registrations and loading paths. Include every locked plugin in a full
  review. Never launch the live profile.

Keep four independent fields per component, split by platform or channel where they differ.

- **Usage** records deployed entrypoint, consumers, constraints, rationale and fallbacks.
- **Installed** records the executable path or plugin location and observed version or revision.
  Mark unavailable platforms unknown. A manifest or lock cannot prove what runs.
- **Configured** records the requirement, range, pin or channel and its repository source.
- **Upstream** records the latest stable release and date. Track relevant HEAD, nightly or preview
  builds separately by revision and date. Keep unreleased features distinct from stable ones.

Compare installed with configured first. Separate local drift from the effects of an upgrade.

## Research and reconcile

The lead owns coverage and recommendations. Assign each component to one owner and share integration
dependencies. When available, dispatch read-only specialist scouts in parallel by inventory area,
batching as needed. Without delegation, perform the same work sequentially and disclose limitations.

Give each scout its components, platforms, versions, dates, audit limits and this brief.

> Read the configuration, comments and docs first. For each relevant upstream change, return
> repository paths and lines, a primary link, version and release status, observed or predicted
> impact, local rationale, tradeoffs and a safe check. Account for every assignment, including
> unchanged tools and gaps. Make no changes.

Use official release notes, changelogs, migration guides and versioned docs first. Fill gaps with
tagged diffs, merged pull requests, commits or maintainer discussions. Confirm community leads
against primary evidence. For plugins without release notes, compare the pin with a named upstream
revision on the intended branch. Verify the change landed and which builds contain it. If that
cannot be established, mark the review incomplete.

Reconcile findings across consumers and platforms. Preserve the architecture unless a change has a
verifiable benefit. Compare replacements on actual actions, mappings, supported platforms, fallbacks
and missing features. Apply these rules even when the rationale lives in another package.

- While a documented limitation holds, retain the choice and skip the repeated suggestion. If
  upstream resolves it, reopen with a direct source and feature comparison.
- Always report breakage, deprecation or removal risk even for deliberate choices. Flag conflicts
  between docs and deployed behavior and specify what to verify. Without a recorded reason, describe
  the tradeoff without guessing past intent.
- Only on a separate explicit edit request, record a decision in an inline comment for a local
  choice or a package README for a workflow, compatibility boundary or architecture. Explain why and
  when to revisit in ordinary prose. Avoid suppression tags and audit IDs.

Give an independent reviewer the consequential draft findings, affected consumers, version
boundaries and primary links. Ask them to challenge the evidence and check proposed removals for
lost capabilities or overlooked decisions. If the reviewer role requires a diff, use another
independent read-only agent. If independent review is unavailable, disclose that and perform the
checks yourself. Resolve disagreements or flag uncertainty. Merge duplicate recommendations by
underlying change, keeping all affected paths. Reconcile every assignment against the inventory.

## Report in chat

Lead with the state of the setup, highest consequences, scope and exact research window. Say when no
action is warranted. Group findings by **fix now**, **prepare for an upgrade**, **consider
adopting** and **needs verification**, most consequential first.

For each actionable finding give the tool, platform, running or pinned version, current behavior at
`path:line`, and the upstream version and release status with a direct link to the relevant section
or revision. Explain workflow impact and local rationale. Distinguish reproduced failure, documented
risk, modernization opportunity and unverified hypothesis. Give evidence, confidence, a safe
reproduction or evaluation, next step, effort, tradeoffs and an acceptance check. If primary
evidence is missing, name the unavailable source and the check needed under **needs verification**.
Do not present an unverified change as a recommendation.

Finish with a compact table covering every in-scope component, including those without findings.
Show platform, installed, configured and upstream evidence and outcome. Use **reviewed with no
relevant change**, **finding reported**, **retained by design**, **partially reviewed** or
**unavailable**. Keep gaps visible even alongside findings. Name missing executables, inaccessible
sources, unavailable OS checks and other incomplete checks. Count each component with any such gap
once against the total number of distinct components. Include missing optional executables as local
coverage gaps without assuming they need installation.
