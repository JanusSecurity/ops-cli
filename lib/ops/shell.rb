# frozen_string_literal: true

require 'open3'

module Ops
  # Thin uniform wrapper around shell execution. Two functions, split by
  # caller intent:
  #
  #   Ops::Shell.run(*cmd, display: false, stdin: nil)
  #     Side effect. Operator either watches output (display: true) or runs
  #     silent. Returns nil. Raises Ops::Shell::Error on non-zero.
  #
  #   Ops::Shell.capture(*cmd, stdin: nil)
  #     Data flow. Returns stdout. Raises Ops::Shell::Error on non-zero.
  #
  # Stderr is captured in every mode so Ops::Shell::Error always carries the
  # tool's actual diagnostic — callers don't need to hand-roll stderr capture
  # to surface failure information.
  #
  # `cmd` is argv, the program then its arguments, with an optional leading
  # Hash of environment variables (as Open3 takes). The program is always run
  # directly, never through a shell: Ruby would hand a lone string with shell
  # characters in it to `sh -c`, so the program is spawned as [program, argv0],
  # which rules that out. Arguments and environment may hold secrets, so the
  # error's message names the program only; see Error.
  module Shell
    class << self
      def run(*cmd, display: false, stdin: nil)
        env, argv = split_env(cmd)
        display ? run_display(env, argv, stdin: stdin) : run_quiet(env, argv, stdin: stdin)
      end

      def capture(*cmd, stdin: nil)
        env, argv = split_env(cmd)
        stdout, stderr, status = capture3(env, argv, stdin)
        raise_error!(argv, stdout, stderr, status) unless status.success?
        stdout
      end

      private

      def split_env(cmd)
        cmd.first.is_a?(Hash) ? [cmd.first, cmd.drop(1)] : [{}, cmd]
      end

      # argv with its first element in [program, argv0] form, which Process.spawn
      # never passes through a shell.
      def direct(cmd)
        raise ArgumentError, 'no command given' if cmd.empty?

        program = Array(cmd.first).first
        [[program, program], *cmd.drop(1)]
      end

      def run_quiet(env, cmd, stdin:)
        stdout, stderr, status = capture3(env, cmd, stdin)
        raise_error!(cmd, stdout, stderr, status) unless status.success?
        nil
      end

      # popen3 with stdout tee'd to $stdout and stderr tee'd to $stderr —
      # operator sees both live AND we keep a stderr buffer for the error.
      def run_display(env, cmd, stdin:)
        raise ArgumentError, 'display: true + stdin: not yet supported' if stdin

        err_buf = String.new
        status = Open3.popen3(env, *direct(cmd)) do |stdin_io, stdout_io, stderr_io, wait_thr|
          stdin_io.close
          out_t = Thread.new { stdout_io.each_line { |l| $stdout.write(l); $stdout.flush } }
          err_t = Thread.new do
            stderr_io.each_line { |l| $stderr.write(l); $stderr.flush; err_buf << l }
          end
          out_t.join
          err_t.join
          wait_thr.value
        end

        raise_error!(cmd, '', err_buf, status) unless status.success?
        nil
      end

      def capture3(env, cmd, stdin)
        argv = direct(cmd)
        stdin ? Open3.capture3(env, *argv, stdin_data: stdin) : Open3.capture3(env, *argv)
      end

      def raise_error!(cmd, stdout, stderr, status)
        raise Error.new(command: cmd, stdout: stdout, stderr: stderr, status: status)
      end
    end

    # The message names the program and the exit status, with the tool's
    # stderr: not the arguments, which can carry secrets (a value being
    # sealed, a token), and not the environment, which isn't kept at all.
    # Runner prints the message, so it has to be safe to show. The full argv
    # is in #command for callers that know theirs is safe.
    class Error < StandardError
      attr_reader :command, :stdout, :stderr, :status

      def initialize(command:, stdout:, stderr:, status:)
        @command = command
        @stdout  = stdout
        @stderr  = stderr
        @status  = status
        msg = String.new("`#{program}` exited #{status.exitstatus}")
        trimmed_stderr = stderr.to_s.strip
        msg << ": #{trimmed_stderr}" unless trimmed_stderr.empty?
        super(msg)
      end

      # The program name; the first argv element may be [program, argv0].
      def program
        Array(command.first).first.to_s
      end
    end
  end
end
