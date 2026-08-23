# Niteshift instructions

Shared engineering rules live in `AGENTS.md` and `CONTRIBUTING.md`. These are the extra
expectations for autonomous tasks run on Niteshift.

## Verify before reporting a task complete

- Exercise every user flow you changed in the running sandbox, not just in tests. The whole product
  is served from one origin by the `proxy` service: the web app at `/`, god-mode at `/god-mode/`,
  public pages at `/spaces/`, the API at `/api/` and `/auth/`.
- Run the checks that cover what you touched rather than the whole monorepo — for example
  `pnpm turbo run check:types check:lint --filter=web`. Say which ones you ran.
- Changes under `apps/api` need the Django suite from `docker-compose-test.yml`; see
  `apps/api/tests/RUNNING_TESTS.md`. Its containers are separate from the `backend` service, so
  tear them down when you are done.
- Anything touching `packages/i18n/src/locales` follows the translation workflow in
  `.claude/skills/translate`; never hand-edit a non-English locale without it.

## Evidence in the pull request

- Fill in the **Test Scenarios** section of the pull request template with what you actually ran.
- Attach screenshots for any visible change, as the template's **Screenshots and Media** section
  asks. Check the flow at a desktop and a mobile width when the change affects layout.

## Working in the sandbox

- Never commit an `.env` file, a `docker-compose` override, or anything else `.niteshift/setup`
  generates. If a task needs a durable change to how the sandbox is built, change `.niteshift/`
  and say so in the pull request.
- Plane needs its own database and message broker to do anything useful. Repair or restart the
  `backend`, `frontend` and `proxy` services rather than starting a second copy of any of them.
- `.niteshift/setup` seeds one development user — `dev@plane.test` / `Plane-Dev-Sandbox-2026`, the
  instance admin, owner of the `plane-dev` workspace. Sign in as that user when a flow needs a
  login; create the data a task needs rather than assuming a populated workspace.
