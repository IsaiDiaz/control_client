# control_client

Flutter client for Controlv2, a system that manages exam logistics: seats,
shifts, blocks, printing and roles. It runs on Windows PCs and Android tablets
and replaces two older apps, one for desktop and one for Android.

It talks to [`control_server`](https://github.com/IsaiDiaz/control_server)
(private), a Go + PocketBase server on port 8090. In production both run on the
venue's local network, without Internet.

## Tech stack

- Flutter 3.47.9 and Dart 3.13 (the version CI uses)
- Riverpod for state, PocketBase SDK for data and sign-in
- `API_BASE_URL` in a local `.env`, which is bundled into the build

## Layout

- `lib/features/<feature>/`: `data`, `application` and `presentation` layers
- `lib/shared/`, `lib/core/`: shared widgets, theme, platform and access rules
- `.github/workflows/develop.yml`: PR checks; builds for pushes to `develop`

## Working here

- Setup and run commands are in [README.md](README.md).
- Branch from `develop` and merge through a PR. `main` is behind.
- Keep changes to collections, fields or routes in step with the server.
- Web is not supported. On desktop, ADMINISTRADOR can only sign in when a
  server answers on that PC's `localhost:8090`.
- This repository is public: never commit secrets, `.env` or real data.

## Remote work on Sergio Loza's computer

Sergio Loza often works on his own computer remotely, through SSH or a VS Code
tunnel. For any work done on that computer:

- Treat every session as Sergio's, whatever device or username it comes from
  (for example, `android`).
- When Sergio asks, you may use the `gh` CLI to create issues, pull requests
  and comments.
- Commits, issues and pull requests must be under Sergio's name and his GitHub
  account, `sergiolozav2`. Never credit the connecting device or another
  developer.
- If Git or `gh` is set to a different account, stop and ask Sergio before
  committing or posting.
