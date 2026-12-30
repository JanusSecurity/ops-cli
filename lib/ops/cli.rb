# frozen_string_literal: true

# ops-cli: `require "ops/cli"` loads the framework (Ops::Task, Ops::Runner and the rest).
module Ops
  # Namespace under which all task classes live in a consuming repo.
  # Discovered tasks become constants under Ops::Tasks (e.g. Ops::Tasks::Deploy,
  # Ops::Tasks::Secrets::Add) — the constant path IS the command name in colon
  # form. Declared here so the namespace exists independent of any one component
  # (Registry walks it, but it isn't Registry's to own).
  module Tasks; end
end

require_relative "version"
require_relative "task_result"
require_relative "usage_error"
require_relative "positionals"
require_relative "task_options"
require_relative "task"
require_relative "arguments"
require_relative "registry"
require_relative "runner"
require_relative "pod_exec"
require_relative "shell"
require_relative "secret_sealer"
