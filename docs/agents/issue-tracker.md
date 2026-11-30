# Issue tracker: GitHub

Issues for h2macmods live in `The-Black-Lodge/h2macmods`. Use the `gh` CLI, which gets the repo from `git remote -v`.

**Write every issue, comment and commit as if it will be public.** The repo is private for now, but its issues, edit history and commits will be public after release. Don't include personal details, local usernames or home folder paths, text from anyone's logs, or opinions about other modders. Until release, don't mention this repo or h2macos in public places.

Changes needed in h2macos get their own issues in that repo, linked from here.

## Conventions

- **Create:** `gh issue create --title "..." --body-file <file>`
- **Read:** `gh issue view <number> --comments`
- **List:** `gh issue list --state open --json number,title,labels,assignees`
- **Close:** `gh issue close <number> --reason completed --comment "..."`

Pull requests aren't used for requests. When a skill says "publish to the issue tracker", create a GitHub issue. When it says "fetch the relevant ticket", use `gh issue view <number> --comments`.

## Wayfinding operations

Used by `/wayfinder`.

- **Map:** the issue labeled `wayfinder:map`. It holds the goal, notes, decisions so far, what's still unclear and what's out of scope.
- **Ticket:** a sub-issue of the map, labeled `wayfinder:research`, `wayfinder:task`, `wayfinder:grilling` or `wayfinder:prototype`. Each one asks a question; it isn't a feature to build. Attach it with `gh api -X POST repos/{owner}/{repo}/issues/<map>/sub_issues -F sub_issue_id=<id>`. Use the `id` from `gh api repos/{owner}/{repo}/issues/<number>`, not the issue number.
- **Blocking:** use GitHub's own dependencies: `gh api -X POST repos/{owner}/{repo}/issues/<number>/dependencies/blocked_by -F issue_id=<blocker id>`. List them with a GET request to the same address.
- **Ready tickets:** open sub-issues with no assignee and no open blockers. Take the lowest number first.
- **Claim:** run `gh issue edit <number> --add-assignee @me` before starting work.
- **Resolve:** post an `## Answer` comment with a summary and links, then close the issue. Add one line to the map's "Decisions so far": `- [<title>](<link>) — <short answer>`.
- **Research:** each research ticket's findings go in `docs/research/<name>.md` on a `research/<name>` branch, linked from the ticket. Review them before closing it.

## Build tickets

Don't build any features until the map is finished, every feature has a build ticket, and the maintainer approves them. Small throwaway tests that answer a ticket's question are fine. Build tickets are separate issues labeled `ready-for-agent`, not sub-issues of the map, and link to the decisions behind them. They say what the app does, not how it looks.
