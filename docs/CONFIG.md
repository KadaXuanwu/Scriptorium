# The project's config

Each project that Scriptorium works on holds one file at its repo root, `scriptorium.json`, in git. It says what is
true for the project on every PC. What is true for one PC only (the plan accounts, the workers, the limits, the
notification topic) is in `.queue/settings.json` of the main checkout, which git ignores, or in the PC's own
settings ([QUEUE.md](QUEUE.md), Settings).

`setup.ps1` writes a first `scriptorium.json` when the project has none.

```json
{
    "name": "MyGame",
    "plugins": { "claude": {}, "unity": {} },
    "repos": ["MyGameTools"],
    "playbook": "Docs/RUN.md",
    "commands": ["dotnet"],
    "port": 8770,
    "compactAt": 250000,
    "complexities": {
        "medium": { "models": ["<a model id>@xhigh"] },
        "art": { "description": "a look to find", "models": ["<a model id>@high"], "advisor": true, "compactAt": 400000 }
    }
}
```

| Field | Needed | What |
| ----- | ------ | ---- |
| `name` | yes | The project's name: letters, digits and hyphens. It is in the names of the logon tasks and of the notification topic, so two projects on one PC never meet |
| `plugins` | yes | The project's providers, each the plugin of a coding tool, and its environments, each with its settings ([PLUGINS.md](PLUGINS.md)). The example's `claude` is the provider that [plugins.json](../plugins.json) lists. The first provider is the project's default: the models below are its. A worker runs on the coding tool of its account ([QUEUE.md](QUEUE.md), Settings, `accounts.<name>.provider`), which may be another provider of this list or of the install's `plugins` folder. Without a provider no worker runs; with no environment the project is a plain git repo |
| `repos` | no | Other repos of the same owner that a ticket may name with a `repo:<Name>` label |
| `playbook` | no | The path of the project's own rules for a run. A run reads it from `origin/main`, after the base's and the plugins' playbooks |
| `commands` | no | Commands a run may start without asking, each by how it starts (`dotnet`, `npm run`), on top of `git`, `gh` and what the plugins give |
| `allowedTools` | no | The older home of tool rules in the syntax of one provider's own tool. Every worker's provider gets them, and one leaves out a rule it cannot read. A tool's own rules go in its provider's entry under `plugins`, under the key that the provider's README names: there only that tool gets them |
| `port` | no | The port of the page on this PC, 8770 when left out. Two projects on one PC need two ports; setup gives each its own Tailscale address ([APP.md](APP.md), Setup) |
| `compactAt` | no | The compact size of every run, in tokens (The compact size, below). The provider's when left out |
| `runCap` | no | The cap of one run, in the tool's own count: a number of 0 or more, 0 for no cap ([QUEUE.md](QUEUE.md), The cap of a run). The provider's when left out. It holds for the project's default provider only |
| `complexities` | no | Changes to the complexities (below) |

## Complexities

A ticket's `complexity:<name>` label picks the model and effort of its run. Scriptorium has four: `low`, `medium`,
`high` and `design`. Their models are in the provider's `models.json` ([PLUGINS.md](PLUGINS.md), A provider).
What this file says of models, the advisor, subagents, the compact size and the run cap holds for the project's default provider. A worker on
another coding tool takes only the names and descriptions of the project's own complexities from here
([QUEUE.md](QUEUE.md), Complexities). The picks of a worker's own mapping go over this file's, on any tool
([QUEUE.md](QUEUE.md), Models, A worker's mapping).

An entry under `complexities` changes one of the four or adds one of the project's own:

| Key | What |
| --- | ---- |
| `description` | One line for the GitHub label and the page. Needed for a complexity of the project's own |
| `models` | The models its runs use, each as `model@effort`, the first that the account still has. Left out for a complexity of the project's own: the models of `medium` |
| `advisor` | `true`: its runs may ask the advisor model |
| `advisorFallback` | The effort its runs get when the account has no advisor left |
| `subagents` | `true`: its runs may start subagents (Subagents, below) |
| `compactAt` | The compact size of its runs, where it is not the project's |

`setup.ps1` makes the label of each complexity. The page shows every complexity with its model in each worker's
Config. There the owner can pick another model and effort for a complexity on that worker, and the pick goes over
`models` ([QUEUE.md](QUEUE.md), Models, A worker's mapping). The worker's advisor switch and fallback effort go over
`advisor` and `advisorFallback` in the same way, and its Subagents switch over `subagents`. A complexity of the
project's own stands between `high` and `design`.

## Subagents

A subagent is a second session that a run starts for one part of its work. The run reads only its answer. A project
needs one where a part must start cold: a check of a text by a reader that did not see it written. A provider whose
tool has no such switch has none (no `subagents` in its `models.json`), and this part does not apply.

A run may start subagents when its ticket's complexity has `subagents`, from the first of these that has a value:

1. The pick in the worker's mapping: the Subagents switch in the worker's Config ([QUEUE.md](QUEUE.md), Settings,
   `workers.<id>.mapping`).
2. The complexity's `subagents` in `scriptorium.json`.
3. The complexity's `subagents` in the provider's `models.json`.

With none of them, it may not. The tool that starts subagents costs tokens on every turn of a run that has it, and
each subagent's work comes on top: the provider's README has the numbers. So give it to the complexities that need
it, not to all.

A run reads the value at each start. A ticket that waits on the owner gets the new value when it goes on.

## The compact size

Each turn of a run reads its whole context again, so a long run costs more with each turn. When the context reaches
the compact size, the coding tool compacts it: it replaces the older part with a summary. A provider whose tool takes
no such size has none (no `compactAt` in its `models.json`), and this part does not apply.

`compactAt` is that size: whole tokens in plain digits, within the sizes the provider's tool takes (`compactRange` in
its `models.json`). Anything else stops the scripts with an error: a tool once read `250k` as its least without a
word. A run gets the compact size of its ticket's complexity, from the first of these that has one:

1. The size for the complexity in the worker's mapping: the worker's Config on the page sets it, and saves it in
   the PC's settings ([QUEUE.md](QUEUE.md), Settings, `workers.<id>.mapping`).
2. The complexity's `compactAt` in `scriptorium.json`.
3. The project's `compactAt` in `scriptorium.json`.
4. The `compactAt` of the provider's `models.json`.

A size above the model's own context window has no effect: the tool compacts before that window is full.

A larger size keeps more of the work in view and costs more for each turn. A smaller one compacts more often, and
each compaction loses detail. The page shows the compact size of each complexity in a worker's Config, and the worker
script writes the size of each run into its log.

The worker script names the size to the provider for each run ([PLUGINS.md](PLUGINS.md), `Run`), which turns it
into what its tool takes.
