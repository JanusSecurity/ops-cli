# frozen_string_literal: true

require 'open3'
require 'stringio'

module Ops
  # Thin uniform wrapper around shell execution. Two functions, split by
  # caller intent:
  #
  #   Ops::Shell.run(*cmd, display: false, stdin: nil, out: (see below), chdir: nil)
  #     Side effect. Operator either watches output (display: true) or runs
  #     silent. Returns nil. Raises Ops::Shell::Error on non-zero.
  #
  #   Ops::Shell.capture(*cmd, stdin: nil, chdir: nil)
  #     Data flow. Returns stdout. Raises Ops::Shell::Error on non-zero.
  #
  # stdin: is what the command reads, a String or an IO; an IO is streamed, so
  # a file of any size (or $stdin) can be fed through. Without it the command
  # reads nothing. chdir: is the directory the command runs in.
  #
  # out: is where run streams stdout, byte for byte: an IO or a file's path. It
  # defaults to $stdout with display: true and to nowhere without, so display:
  # needn't be set to write a file, only to watch stderr meanwhile.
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
      def run(*cmd, display: false, stdin: nil, out: display ? $stdout : File::NULL, chdir: nil)
        result = execute(cmd, stdin:, out:, err: display ? $stderr : StringIO.new, chdir:)
        check!(cmd, result)
        nil
      end

      def capture(*cmd, stdin: nil, chdir: nil)
        out = StringIO.new
        result = execute(cmd, stdin:, out:, err: StringIO.new, chdir:)
        check!(cmd, result, stdout: out.string)
        out.string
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

      # Runs the command, streaming its stdout to out and showing its stderr on err line by line.
      # Returns its stderr, its status, and the error that cut its input short, if one did.
      def execute(cmd, stdin:, out:, err:, chdir:)
        env, argv = split_env(cmd)
        options = chdir ? { chdir: chdir.to_s } : {}
        Open3.popen3(env, *direct(argv), **options) do |i, o, e, process|
          feeder = Thread.new { feed(stdin, i) }
          readers = [reader { IO.copy_stream(o, out) }, reader { tee(e, err) }]
          _, stderr = readers.map(&:value)
          [stderr, process.value, feeder[:error]]
        ensure
          feeder&.kill # still waiting for input, if the command finished without reading all of it
        end
      end

      def check!(cmd, result, stdout: '')
        stderr, status, unfed = result
        raise Error.new(command: split_env(cmd).last, stdout:, stderr:, status:) unless status.success?
        raise unfed if unfed
      end

      # Writes the input to the command and closes it. An error reading it is kept for check! to
      # raise: the command sees only that its input ended, and may well succeed on half of it.
      def feed(input, pipe)
        input.respond_to?(:read) ? IO.copy_stream(input, pipe) : pipe.write(input.to_s)
      rescue Errno::EPIPE
        nil # the command stopped reading
      rescue => e
        Thread.current[:error] = e
      ensure
        pipe.close
      end

      # A thread whose error is raised by #value, without Ruby also printing it.
      def reader(&)
        Thread.new(&).tap { |thread| thread.report_on_exception = false }
      end

      def tee(stream, display)
        stream.each_line.with_object(+'') do |line, all|
          display.write(line)
          display.flush
          all << line
        end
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
