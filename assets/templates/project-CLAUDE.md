# [Project Name]

> Copy to `CLAUDE.md` at the project root. The my-claude-setup plugin handles protocols, tools, and workflow. This file is project-specific context only.

## Project

[1-2 sentence description. What does this project do? Who uses it?]

## Architecture

[High-level architecture. Roles and data flows, not a file listing — a file listing goes stale and then misleads.]

## Key Files

- `src/` — [description]
- `lib/` — [description]
- `config/` — [description]

## Tech Stack

- Runtime: [e.g., Node 20 / Python 3.12 / Go 1.22]
- Framework: [e.g., Next.js / FastAPI / Gin]
- Database: [e.g., PostgreSQL / MongoDB / SQLite]
- Testing: [e.g., Jest / pytest / go test]

## Commands

```bash
# Install
npm install

# Dev
npm run dev

# Test
npm test

# Build
npm run build

# Lint
npm run lint
```

## CI

- Provider: [GitHub Actions / GitLab CI / none, confirmed YYYY-MM-DD]
- Triggers on: [push to main / every PR / tags]
- Check a run (optional): [`gh run list -c $(git rev-parse HEAD)` — by SHA, not branch]

## Environment

- Copy `.env.example` to `.env`
- Required: [REQUIRED_ENV_VARS]
- Local services: `docker compose up -d`

## Gotchas

- [e.g., "ORM doesn't support X — use raw queries for Y"]
- [e.g., "Tests must run sequentially — no parallel runner"]
- [e.g., "Auth middleware reads from X header, not Authorization"]

## Docs Layout

This project follows the global `Docs/` convention (see the `project-docs` skill).

```
Docs/
├── Decisions/YYYY-MM-DD.md            why, and what was rejected
├── Audit/{agent}/YYYY-MM-DD/audit-{N}.md
├── Plan/                              in-flight work only
└── Handoff/YYYY-MM-DD/<slug>.md       where the work stood; deleted when it lands
CHANGELOG.md                           repo root, committed
```

Only what git cannot reconstruct. That tree is the whole convention — a project-specific
deviation belongs in **this file**, not in a folder of its own.

`Docs/` is gitignored (`/Docs/`, whole tree): working evidence, some of it private. To version it
instead, delete the ignore line and replace this paragraph with:

```md
## Docs policy

`Docs/` is versioned in this repo on purpose. Do not add `/Docs/` to `.gitignore`.
```
