# frozen_string_literal: true

require_relative "lib/ops/version"

Gem::Specification.new do |spec|
  spec.name = "ops-cli"
  spec.version = Ops::VERSION
  spec.authors = ["Janus Security"]

  spec.summary = "A small framework for repo-local operational CLIs"
  spec.description = "Write task classes under ops/tasks/ and bin/ops becomes the one entry point for a " \
    "repo's operational work: discovery and dispatch (Ops::Task, Ops::Runner), standard-library option " \
    "parsing, and helpers for running commands safely (Ops::Shell), sealing Kubernetes secrets " \
    "(Ops::SecretSealer) and reaching pods (Ops::PodExec)."
  spec.homepage = "https://github.com/JanusSecurity/ops-cli"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.3.0"

  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["bug_tracker_uri"] = "#{spec.homepage}/issues"

  # What ships: the library, the executable, the licence and the README. Not the specs, the
  # repo's own tooling (bin/, .github/) or its lint configuration.
  spec.files = Dir["lib/**/*.rb", "exe/*", "LICENSE", "README.md"]
  spec.bindir = "exe"
  spec.executables = ["ops"]
  spec.require_paths = ["lib"]

  # Interactive layer for tasks (masked input, selections, spinners).
  # Restrict use to Prompt/Spinner primitives — avoid CLI::UI::Frame.open and
  # "{{green:foo}}" inline format strings (DSL-flavored layers we don't want
  # leaking through the codebase).
  spec.add_dependency "cli-ui", "~> 2.7"

  spec.add_development_dependency "rake", "~> 13.0" # the Rakefile: `rake release` in publish.yml
  spec.add_development_dependency "rspec", "~> 3.13"
  spec.add_development_dependency "rubocop", "~> 1.0"
end
