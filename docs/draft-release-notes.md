# Draft release notes

Do not publish these notes until Jowday approves the matching build. Replace every placeholder before publication.

## Placeholders

| Item | Placeholder |
|---|---|
| App version | `APP_VERSION` |
| Hell2Pomegranate version | `HELL2POMEGRANATE_VERSION` |
| Install command | `curl -fsSL https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/install-h2macmods | /usr/bin/perl` |
| Release page | `https://github.com/The-Black-Lodge/h2macmods/releases/tag/vAPP_VERSION` |
| Untested conditions | list after VAL-06 |

## Short text (GitHub release body)

```text
h2macmods APP_VERSION (Created by Jowday)

Native Mac helper for Hades II mods with Hell2Pomegranate HELL2POMEGRANATE_VERSION.

Supported: Apple silicon, macOS 13.3 or later, Steam Hades II.

Install: open Terminal, and run this command:
curl -fsSL https://github.com/The-Black-Lodge/h2macmods/releases/latest/download/install-h2macmods | /usr/bin/perl

Privacy: the app does not send your installed mod list. See the draft guide for backups and logs.

License: MIT. Hell2Pomegranate notices and LGPL source location ship with the Hell2Pomegranate package.
```

## Untested (fill before publish)

- [ ] Other terminal apps besides Terminal.app
- [ ] External Steam library
- [ ] macOS version newer than the maintainer test Mac
- [ ] Special-character paths with the real game (VAL-06)

## Related drafts

- [draft-guide.md](draft-guide.md)
- [volunteer-instructions.md](volunteer-instructions.md) (private use only; no channel addresses)
