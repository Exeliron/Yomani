---
description: Workspace workflow rules for Yomani
---

# Yomani Workspace Rules

## Git Workflow
- Whenever the user asks to implement, fix, or modify code in this repository, **immediately stage, commit, and push** the changes to the current branch once edits are complete—do not pause to ask for permission before committing or pushing.
- Use clear, concise commit messages describing the change.
- If a GitHub Actions build is triggered by the push, share the commit SHA and workflow run link in the final response.
- If a GitHub Actions build **times out in the queue** or fails to acquire a hosted runner (e.g., cancelled with zero steps executed due to runner capacity), **explicitly notify the user** that the release was not published and **suggest rerunning the workflow** (or switching the runner label if capacity remains congested).
- Do **not** commit or push when the user is only asking a question, brainstorming, or reviewing a proposal without asking for code changes.
