# Scaler Agent Instructions

## Commit Messages: Lore Format

For every non-trivial commit, use the Lore format before pushing so the Git
history preserves the decision context that is not visible in the diff.

Format:

1. Write an imperative summary line focused on why the change exists.
2. Add an optional body when the implementation or trade-off needs context.
3. After a blank line, append one or more signal-bearing Git trailers:

| Trailer | Purpose |
| --- | --- |
| `Constraint:` | External limit that shaped the decision |
| `Rejected:` | Alternative and reason, formatted as `alternative \| reason` |
| `Confidence:` | `high`, `medium`, or `low` |
| `Scope-risk:` | `narrow`, `moderate`, or `broad` |
| `Reversibility:` | `clean`, `moderate`, or `difficult` |
| `Directive:` | Warning or instruction for future modifiers |
| `Tested:` | What was verified and how |
| `Not-tested:` | Known verification gap |
| `Related:` | Commit or description linked to the decision chain |

Trailers are repeatable. Include only trailers that carry real information for
the commit. Do not add Lore trailers to trivial typo-only or formatting-only
commits. Never invent constraints, rejected alternatives, tests, or confidence.

Before pushing a non-trivial commit:

- inspect the staged diff and exclude unrelated user files;
- make test claims no broader than the evidence actually observed;
- confirm trailers are placed after the body and separated by a blank line;
- confirm every `Rejected:` value contains both the alternative and its reason;
- preserve existing history instead of rewriting old commits solely to add Lore.

Query decision context with standard Git history searches, for example:

```sh
git log --all --grep="^Constraint:"
git log --all --grep="^Rejected:"
git log --all --grep="^Directive:"
git log --all --grep="^Not-tested:"
```

Protocol source: [tmdgusya/lora](https://github.com/tmdgusya/lora), reviewed at
commit `eed689c27adbf9dab3f13c07ad3d95b217ed1454`.
