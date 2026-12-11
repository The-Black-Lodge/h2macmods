# Issue tracker: GitHub

The h2macmods issues are in `The-Black-Lodge/h2macmods`. Use the `gh` command. This command gets the repository name from `git remote -v`.

**Write each issue, comment, and commit as public text.** Use the [writing style](../writing-style.md). The repository is private now, but its issues, edit history, and commits can become public. Do not include these items:

- Personal data
- Mac user names or home folder paths
- Text from the log of a person
- Opinions about other mod authors

Before the release, do not write about this repository or Hell2Pomegranate in public locations.

Put changes for Hell2Pomegranate in an issue in the Hell2Pomegranate repository. Add a link to that issue here.

## Commands

- **Create an issue:** `gh issue create --title "..." --body-file <file> --label "priority:<p>" --label "size:<s>"`. See "Priority and size" below.
- **Read an issue:** `gh issue view <number> --comments`
- **List issues:** `gh issue list --state open --json number,title,labels,assignees`
- **Close an issue:** `gh issue close <number> --reason completed --comment "..."`

Do not use pull requests as feature requests. If a skill tells you to "publish to the issue tracker", create a GitHub issue. If it tells you to "fetch the relevant ticket", use `gh issue view <number> --comments`.

## Wayfinding operations

The `/wayfinder` skill uses these rules.

- **Map:** The map is the issue that has the `wayfinder:map` label. It contains the goal, notes, decisions, open topics, and work that is out of scope.
- **Ticket:** A ticket is a sub-issue of the map. Each ticket asks a question. It does not build a feature. Use one of these labels: `wayfinder:research`, `wayfinder:task`, `wayfinder:grilling`, or `wayfinder:prototype`.
- **Add a ticket to the map:** Use `gh api -X POST repos/{owner}/{repo}/issues/<map>/sub_issues -F sub_issue_id=<id>`. Get the `id` from `gh api repos/{owner}/{repo}/issues/<number>`. Do not use the issue number as the `id`.
- **Add a blocker:** Use `gh api -X POST repos/{owner}/{repo}/issues/<number>/dependencies/blocked_by -F issue_id=<blocker id>`. To list the blockers, send a GET request to the same address.
- **Select a ticket:** Find the open sub-issues that have no assignee and no open blockers. Select the lowest number.
- **Claim a ticket:** Before you start work, use `gh issue edit <number> --add-assignee @me`.
- **Complete a ticket:** Add an `## Answer` comment with a summary and links. Then close the issue. Add this line to "Decisions so far" on the map: `- [<title>](<link>): <short answer>`.
- **Keep research:** Put the results in `docs/research/<name>.md` on a local `research/<name>` branch. Do not push the branch unless the maintainer tells you to push it. Examine the results before you close the ticket. If the branch is local, do not add a link to it.

## Build tickets

Do not build features until these conditions are true:

1. The map is complete.
2. Each feature has a build ticket.
3. The maintainer approved the build tickets.

You can make a small temporary test to answer the question in a ticket.

Build tickets are separate issues that have the `ready-for-agent` label. They are not sub-issues of the map. Add links to the related decisions. Tell the reader what the app must do, but do not specify its appearance. Make sure that all app text uses the [writing style](../writing-style.md).

## Priority and size

Give each new issue one priority label and one size label when you create it. Add them with `--label` in `gh issue create`. If you do not know the size, use the larger size and write the reason in the issue.

| Label | Meaning |
|---|---|
| `priority:high` | Do first: a crash, corruption, or undefined behavior |
| `priority:medium` | A bug that users can see, or a useful feature |
| `priority:low` | Few users, or blocked until someone can make it occur |
| `size:S` | Less than one day |
| `size:M` | One to three days |
| `size:L` | More than three days |

Research in the game binary and tests in the game are part of the size. If one part of an issue is much smaller than the rest, write this in a comment, for example "The first PR is S."
