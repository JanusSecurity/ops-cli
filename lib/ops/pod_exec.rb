# frozen_string_literal: true

require "open3"

module Ops
  # Helpers for finding a tenant's running pod and exec'ing into it. Mix into
  # task classes that need shell access to a running pod (console:rails,
  # console:shell, future logs/debug variants, etc.).
  #
  # All methods are private — these are helpers, not task entry points. The
  # task class's #call (the public method) is the one Ops::Task.perform
  # dispatches to.
  #
  # === Interface
  #
  # All methods take named arguments — no duck-typed config object. Callers
  # pass the strings they need directly, which keeps this mixin decoupled from
  # any one repo's config shape. Consuming repos typically wrap the call in a
  # repo-local helper on their TenantTask base class (see README).
  module PodExec
    private

    # Return the name of the most-recently-created Running pod for the named
    # release in the given namespace, or "" if none found.
    #
    # Uses Open3 with array-form args so kubectl receives each argument as a
    # separate argv element — no shell interpolation, no command-injection
    # surface even if values someday come from less-trusted input.
    def find_pod(namespace:, release_name:)
      stdout, _status = Open3.capture2(
        "kubectl", "get", "pods",
        "-n", namespace,
        "-l", "app.kubernetes.io/instance=#{release_name}",
        "--field-selector", "status.phase=Running",
        "--sort-by=.metadata.creationTimestamp",
        "-o", "jsonpath={.items[-1:].metadata.name}"
      )
      stdout.strip
    end

    # Replace the current process with `kubectl exec` against the named pod.
    # The Ruby process is gone after this call returns to its caller (it
    # doesn't return). Used for interactive commands (Rails console, shell).
    def exec_in_pod(namespace:, pod_name:, command:)
      exec "kubectl", "exec", "-i", "-t", "-n", namespace, pod_name, "--",
        "sh", "-c", command
    end

    # Combined helper: find a pod, fail cleanly if there isn't one, otherwise
    # print a connecting message and exec the given command.
    #
    # `target` is a human-readable label for what's being connected to (e.g.
    # the tenant name) — used only in the "No pods found" error and the
    # "Connecting to ..." status line. `label` describes the activity ("Rails
    # console", "shell").
    def open_in_pod(namespace:, release_name:, target:, command:, label:)
      pod_name = find_pod(namespace: namespace, release_name: release_name)
      if pod_name.empty?
        raise "No running pods found for #{target} " \
          "(release: #{release_name}, namespace: #{namespace})"
      end
      puts "Connecting to #{target} #{label} (pod: #{pod_name})..."
      exec_in_pod(namespace: namespace, pod_name: pod_name, command: command)
    end
  end
end
