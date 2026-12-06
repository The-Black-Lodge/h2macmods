# h2macmods

## Writing

Use [docs/writing-style.md](docs/writing-style.md) for all documentation, app text, issues, and commit messages. Use the rules of ASD-STE100. Do not use em dashes or decorative language.

## Work

Read [docs/agents/issue-tracker.md](docs/agents/issue-tracker.md) before you work on a ticket. Use the terms in [CONTEXT.md](CONTEXT.md). Run `./run-tests` before each commit that changes the app. All tests must pass. Add tests with each function.

Update the [reference](docs/reference.md), the [draft guide](docs/draft-guide.md), and the README if needed, in the same commit as a change that affects them. Keep the README short: install and start steps only.

## Code

The `h2macmods` file has the start of the app, the paths, the version, and the release keys. The other code is in the files in `lib/`. Together they are one Perl program in `package main`. Each part can use the variables of the parts before it in `@APP_PARTS`. A copy from the repository reads the parts in that order. `make-release` puts them into one release file. Do not change the order unless a part needs a variable from a later part. To add a file to `lib/`, add its name to `@APP_PARTS`. Tests that read the app code use `app_source()` in `tests/lib/SafeTest.pm`.
