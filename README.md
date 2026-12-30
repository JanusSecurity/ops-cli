# ops-cli

A small framework for repo-local operational CLIs. Drop the gem into a
project, write task classes under `ops/tasks/`, and `bin/ops` becomes the
single entry-point for build/deploy/console/whatever-else operational work
lives in that repo. Plain Ruby with no runtime dependencies: option parsing is
the standard library's `OptionParser`.

## What's in the box

- **`Ops::Task`** — base class with a small dispatch protocol (`desc`,
  `task_options`, `call`, optional `already_done?`).
- **`Ops::Runner` + `Ops::Registry`** — discovery + dispatch. Runner reads
  argv via `Ops::Arguments`, looks up a class from the Registry, calls
  `task.perform`, and renders the resulting `Ops::TaskResult`. Registry walks
  `Ops::Tasks::` and registers any class that descends from `Ops::Task`; the
  constant path becomes the colon-namespaced, kebab-cased command name
  (`Ops::Tasks::Secrets::RotateMaster` → `secrets:rotate-master`).
- **`Ops::TaskResult`** — boundary value object with three terminal states
  (`successful`, `skipped`, `failed`).
- **`Ops::PodExec`** — `kubectl`-based helpers (`find_pod`, `exec_in_pod`,
  `open_in_pod`) for tasks that need to land in a running pod.
- **`Ops::Shell`** — `Shell.run(*cmd, display: false, stdin: nil, out:,
  chdir: nil)` for side-effect commands: silent, or with their output live with
  `display: true`; `out:` streams stdout to an IO or a file's path instead
  (with `display: true` as well, stderr still shows live).
  `Shell.capture(*cmd, stdin: nil, chdir: nil)` is for data-flow commands.
  `stdin:` is a String or an IO, which is streamed, so a large file is fine;
  `chdir:` is the directory to run in. `cmd` is argv (program, then arguments), optionally after a Hash
  of environment variables; the program is always run directly, never
  through a shell, so a lone string is a program name, not a command line.
  Both raise `Ops::Shell::Error` on non-zero exit, carrying `command`,
  `stdout`, `stderr` and `status`; its message names the program and exit
  status with the tool's stderr, never the arguments or environment, which
  may hold secrets.
- **`Ops::SecretSealer`** — produces sealed-secret encrypted-data blobs with
  `kubeseal`. One sealer per namespace; `#seal(secret_name:, values:, type:
  :generic)` per target. It builds the Secret manifest itself and hands it to
  kubeseal on stdin, so plaintext never appears on a command line. Types:
  `:generic` (Opaque) and `:basic_auth`; TLS / docker-registry would be
  separate sealer classes.
- **`exe/ops`** — the bin-stubbable executable.

## Installation

```ruby
# Gemfile
gem "ops-cli", "~> 1.0.0.pre"
```

Until 1.0.0 is out, releases are prereleases (`1.0.0.pre.N`), which Bundler
only picks up when the requirement names one, as above; it also takes 1.0.0
and later 1.0.x when they come.

Then:

```
bundle install
bundle binstubs ops-cli   # creates ./bin/ops
```

## Writing tasks

Tasks live under `ops/tasks/` in the consuming repo. Each file defines a class
under `Ops::Tasks::` that inherits from `Ops::Task`. The constant path is the
command name: each segment kebab-cased, joined with colons
(`Ops::Tasks::Secrets::RotateMaster` → `secrets:rotate-master`).

```ruby
# ops/tasks/build.rb
module Ops
  module Tasks
    class Build < Ops::Task
      desc "Build and push the application image"

      def task_options
        opts.argument :tag, default: "latest", desc: "Image tag (default latest)"
        opts.option :force_rebuild, type: :boolean, default: false
      end

      def call
        # ...use opts.tag and opts.force_rebuild
      end
    end
  end
end
```

Invoke it: `bin/ops build v1.2.3 --force-rebuild`.

`desc` records the task's summary, shown in the task list and its help. The
usage line is built from the command name and what the task declares; to write
it by hand (for either/or options, say), pass it first:
`desc "deploy TENANT --from-branch BRANCH | --to-release", "Deploy a tenant"`.
`task_options` is the instance method where you declare arguments and options
on `opts`; a task with neither doesn't need it. `call` is the work method (no args — read parsed
argv via `opts`); its return value is wrapped into a successful
`Ops::TaskResult`. If `call` raises, the runner reports it and exits 1.
Override `already_done?` (default `false`, no args) to short-circuit into a
skipped result when the work has already been applied.

Declared arguments and options are methods on `opts`: `opts.tag` returns the
value for `argument :tag`, `opts.force_rebuild` the one for
`option :force_rebuild`. Typos raise `NoMethodError` rather than silently returning
`nil`. Reserved names (the methods that already exist on `Ops::TaskOptions` —
`parsed`, `positional`, `usage`, `description`, etc.) raise at declaration time.

The command line is checked before the task runs: an unrecognized flag, a
missing or extra argument, or a value of the wrong type fails the task (exit 1)
with its usage line, before `already_done?` or `call`, even if the task never
reads its options. Raise `Ops::UsageError` for a check of your own that should
show the usage line too.

### Arguments

`opts.argument NAME, **settings` declares one positional argument, in the order
they're typed. It's required unless it's optional or has a default.

| Setting | Effect |
|---|---|
| `desc:` | the argument's line in `bin/ops <cmd> --help` |
| `optional: true` | may be left out; its value is then `nil` |
| `default:` | may be left out; its value is then this |
| `many: true` | takes one or more, as an array (`[]` if optional and left out) |
| `type: :numeric` | converted with `Integer()` |

A required argument can't follow an optional one, and nothing can follow a
`many:`; both raise when declared.

```ruby
desc "Seal new keys into a tenant's secret group"

def task_options
  opts.argument :tenant, desc: "Tenant name"
  opts.argument :key, many: true, desc: "Key names"
end
```

```
$ bin/ops secrets:add demo
ERROR: KEY is required
Usage: bin/ops secrets:add TENANT KEY [KEY...]
```

A task that declares no arguments accepts any and reads them from
`opts.positional`, an array of everything typed that isn't a flag.

### Options

`opts.option NAME, **settings` (or its alias `opts.declare`) declares one
option. The flag is the name with underscores turned into dashes:

| Setting | Effect |
|---|---|
| `type: :boolean` | `--[no-]name`; the value is `true` or `false` |
| `type: :numeric` | `--name=VALUE`, converted with `Integer()` |
| no `type`, or `type: :string` | `--name=VALUE`, a string |
| `default:` | the value when the flag isn't given (otherwise `nil`) |
| `desc:` | the flag's line in `bin/ops <cmd> --help` |
| `aliases:` | extra flag spellings, e.g. `["-n"]` |

Any other setting or type raises when the option is declared.

Nested namespaces become colon names automatically:

```
ops/tasks/console/rails.rb  →  Ops::Tasks::Console::Rails  →  bin/ops console:rails
```

## Repo-specific base classes

Layer your own base class on top of `Ops::Task` in `ops/lib/` to share
arguments, options or helpers across tasks. Subclasses inherit their parent's by calling
`super` inside `task_options`; skip `super` to start fresh. Plain Ruby method
override.

```ruby
# ops/lib/tenant_task.rb
class TenantTask < Ops::Task
  def task_options
    opts.argument :tenant, desc: "Tenant name"
    opts.option :namespace, aliases: ["-n"]
  end
end

# ops/tasks/deploy.rb
class Ops::Tasks::Deploy < TenantTask
  desc "Deploy a tenant"

  def task_options
    super                                        # inherits :tenant and :namespace
    opts.option :dry_run, type: :boolean, default: false
  end

  def call
    # opts.tenant, opts.namespace and opts.dry_run are all available here
  end
end
```

## Interactive tasks

ops-cli doesn't prompt for anything itself, but a task that needs to ask
(a confirmation before something destructive, a password that mustn't echo)
can use [cli-ui](https://github.com/Shopify/cli-ui). Add it to the consuming
repo's Gemfile:

```ruby
gem "cli-ui", "~> 2.7"
```

and in the task:

```ruby
require "cli/ui"

def call
  return unless CLI::UI::Prompt.confirm("Remove tenant #{name}?", default: false)

  password = CLI::UI::Prompt.ask_password("New password:")
  # ...
end
```

Its `Prompt` (`ask`, `ask_password`, `confirm`, `ask` with `options:`) and
`Spinner` primitives fit tasks well. Its framing (`CLI::UI::Frame.open`) and
inline `{{color:...}}` formatting are a bigger visual layer, best left out so
task output stays plain and readable in logs.

## Where tasks are discovered

The `ops/` directory in the consuming repo — containing `lib/` (eager-loaded
on startup so task files can reference shared base classes) and `tasks/`
(lazy-walked when commands are resolved). Resolution order:

1. `ENV["OPS_ROOT"]` (escape hatch, mostly for tests)
2. `Bundler.root / "ops"` (the normal case — consuming app has a Gemfile)
3. `Dir.pwd / "ops"` (fallback if Bundler isn't loaded)

`bin/ops` runs the Ruby under that `ops/` directory, the way `rake` runs a
Rakefile: treat it as running the repo's code.

## Top-level flags

- `bin/ops` / `bin/ops --help` / `bin/ops -T` — list all commands
- `bin/ops help <cmd>` / `bin/ops <cmd> --help` (or `-h`) — per-command help:
  usage, description, arguments and options. `--help` works anywhere on the
  line, up to a bare `--`.

## Development

```
bundle install
bundle exec rspec
bundle exec rubocop
```
