# The CLI's API

What the [Masthead CLI](https://github.com/dijkstrasoftware/masthead-cli) talks to, so
that a person or an AI agent can build a whole site without the admin.

## Logging in

1. `masthead login` listens on a free port of 127.0.0.1 and opens
   `/cli/authorize?port&state&code_challenge&device`.
2. The person, logged in and verified, sees who the CLI will work as, and allows it.
   Only that POST grants anything.
3. The browser goes back to `http://127.0.0.1:<port>/callback` with a code. The host is
   fixed: a request can choose the port and nothing else.
4. The CLI trades the code at `POST /api/cli/v1/login` for a token. The code lasts five
   minutes, works once, and needs the verifier behind `code_challenge` (PKCE, S256).

Tokens (`mhc_…`) are stored hashed in `users_tokens` with context `cli`. One ends after 90
days without use, on logout, from the account page, with a password reset, or when the
account is disabled.

## The endpoints

All under `/api/cli/v1`, with `Authorization: Bearer <token>`. A refusal is
`{"error": "…"}`: 401 no login, 403 suspended, 404 not a site of yours, 422 anything else.

| | |
| --- | --- |
| `GET /me`, `DELETE /session` | The account; log out |
| `GET /sites`, `POST /sites` | The account's sites; make one |
| `GET /tools` | Every tool with its JSON schema |
| `GET /sites/:slug/instructions` | Markdown for an agent, with the site as it is |
| `POST /sites/:slug/call` | `{"tool", "input"}` → `{"result", "site"}` |
| `GET /sites/:slug/theme` | The zip of the site's theme, or of `?theme=`; only for its author |
| `POST /sites/:slug/theme` | Multipart `theme` (zip), and `activate` |
| `POST /sites/:slug/uploads` | Multipart `file` |

A token reaches the sites its account is a member of, also for platform admins.

## Changing it

- Tools for modules are in `Masthead.CLI.ModuleTools`, listed only with `FEATURES=modules`
  (and those of a shop only with `ecommerce` too, of bookings with `bookings`).
- Tools are in `Masthead.CLI.Tools`. The CLI fetches the list, so a new tool needs no new
  CLI.
- `Masthead.CLI.Instructions` is what agents know about Masthead. Keep it true when theme
  variables or field types change.
- Left out on purpose: deleting a site, members, publishing a theme to the marketplace, and
  buying a license.
