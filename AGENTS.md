# Project Instructions for AI Agents

## General
- Prefer the codebase memory MCP graph tools for code discovery before grep/file search: use `codebase-memory` skill.
- To examine animations from a screen recording, extract frames with `Scripts/video_frames.swift <video.mp4> [every-n-frames] [out-dir]` and view the PNGs.
- Be as succinct and concise as possible in decisions logs, commit messages and documentation you produce, including source code comments. Don't overexplain.
- Never check out, copy or link WalletKit inside the ReefrWallet working directory. Work on it only in its own configured directory, and point `TUIST_WALLETKIT_PATH` there.
- Use the [Reefr Penpot design skill](.agents/skills/reefr-penpot-design/SKILL.md) for screen designs, components, and prototypes.
- Don't add "co-authored by"/"created with" notice to commit messages and PR descriptions.
## Memory & System Constraints
- You are working in a codebase that uses Architectural Decision Records (ADRs).
- Your shared memory resides in the `Docs/Decisions/` folder.

## Decision Log Workflow
1. **Context Check:** On every run or multi-hour milestone initialization, parse all entries under `Docs/Decisions/` to ensure your proposed code changes do not contradict previous architectural agreements.
2. **Logging Protocol:** When introducing major logic shifts, database schema changes, or external service integrations, you must document your reasoning.
3. **Execution Delivery:**
   - Utilize `/plan` mode before executing long-horizon tasks.
   - Build an `Implement.md` runbook if requested, but always output the finalized technical trade-offs to `Docs/Decisions/ADR-[ID].md` using the project's formatting template. When assigning ADR ID, check other branches for their added ADRs and choose serial number so that there is no collision.
   - Update `Docs/Decisions/` continuously as items are shipped.
## Swift Code Style
- Sort methods, types, enum cases and other unordered entities alphabetically where possible.
- Use `.style()` modifier for fonts, sizes and colors in SwiftUI.
- Use `.asJSONString()`/`.encoded()`/`.decoded()` from Codable+Extensions.swift for JSON (de-)serialization.
- All strings that face the user, either in UI or logs, should go to Localizable.xcstrings.
- Check swiftlint warnings after building and address warnings.
- Run swiftformat on changed files before commit.
## Commit messages

Before writing a message, inspect the staged diff and relevant context. Describe only changes included in the commit. Follow explicit repository conventions when they differ from the defaults below.

- Separate the subject and body with one blank line.
- Aim for a subject of 50 characters or fewer; stay within 72.
- Start the subject with a capital letter.
- Omit the trailing period.
- Use an imperative verb: “Add”, “Fix”, “Remove”, or “Simplify”.
- Wrap body prose at 72 characters.
- Explain the problem, resulting behavior, and reason for the change. Include meaningful trade-offs or consequences; avoid narrating code.

Omit the body when the subject provides sufficient context. Avoid vague subjects such as “Update code” or “Fix issues”.

Never invent motivation, issue references, or test results. Include validation claims only when verified. Put relevant issue references at the bottom.

If the subject is difficult to summarize, check whether the commit combines unrelated changes.

Example:

```
Prevent duplicate transfer submissions

Repeated taps could submit a transfer more than once while the
initial request was pending. Disable submission until it completes
so each pending transfer produces a single request.
```
