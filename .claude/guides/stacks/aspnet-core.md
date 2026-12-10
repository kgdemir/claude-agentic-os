# ASP.NET Core

Applies to ASP.NET Core web apps and APIs (MVC/Razor, minimal APIs, controllers). Base .NET rules:
`~/.claude/guides/stacks/dotnet.md`. Login, tokens and outbound URLs: `~/.claude/guides/features/auth.md`.

- **Antiforgery reaches every client transport.** With a global `AutoValidateAntiforgeryToken` filter on cookie auth, every way the browser posts — your own `fetch` wrapper, jQuery `$.ajax`, a UI library's internal grid or upload transport, plain forms — must send the token. Cover jQuery once with `$.ajaxSetup({ beforeSend })`, and add a global `ajaxError` handler so a refused call is visible.
  *Cost: every data-grid POST failed with 400 because only the app's own fetch helper sent the header; the grid's built-in jQuery transport never did, and the failure was silent.*
- **An error response must still pass through CORS.** An exception that escapes to the server's default 500 goes out without `Access-Control-Allow-Origin`, and the browser reports a CORS / "Failed to fetch" error instead of the real one. Catch at the endpoint and return a normal error result, or use `UseExceptionHandler` + `ProblemDetails` registered first in the pipeline (the documented order, before `UseCors`); either way, log the cause server-side and test that a thrown error still carries `Access-Control-Allow-Origin`.
  *Cost: a missing ffmpeg on the server showed up in the browser as a CORS error, sending the diagnosis to the wrong layer.*
- **A repeated idempotent request is refused, not replayed.** With an `Idempotency-Key`, a repeat of a pending or completed request returns `409` with a clear message; replaying the first success makes every double-click look like a new save.
  *Cost: four clicks on Save created one row and showed four "saved" messages.*
- **Deploys never overwrite the server's own config.** Exclude `appsettings.json` / `appsettings.<Environment>.json` from `rsync --delete` or copy steps that push publish output, and say in the script what it keeps.
  *Cost: every publish silently replaced a hand-corrected production config with the repo's copy, while the script printed "keeping live appsettings".*
- **Authenticated by default.** Set a fallback authorization policy (`RequireAuthenticatedUser`) and mark public endpoints with `[AllowAnonymous]` explicitly.
  *Why: otherwise every new endpoint is public until someone remembers the attribute.*
- **Errors use `ProblemDetails`** (`AddProblemDetails`, RFC 9457 shape); no stack traces outside Development.
  *Why: one error shape lets clients show real messages; a stack trace in production tells an attacker the internals.*
- **Secrets stay out of `appsettings*.json`** in the repo: user secrets in development, environment variables or a vault in production.
  *Why: `appsettings.json` is committed and copied into every publish folder.*
- **Templates the server does not read still need grep.** `csharp-ls` reads `.cs` only, and no
  official plugin covers Razor (`.cshtml`, `.razor`) or HTML, so `findReferences` on a C# model
  property, action or view component misses its uses in views, tag helpers and `asp-*`
  attributes. For a rename or delete in an MVC, Razor Pages or Blazor project, take the
  `LSP` results for `.cs` and add a grep over the view files, and say which part came from which.
  The `check-symbol-search.py` hook stays silent on a search scoped to those files.
  *Why: a reference list from the server reads as complete, and the view that still names the
  old property fails only at runtime.*
