# frozen_string_literal: true

require "stringio"
require "tempfile"
require "timeout"
require "tmpdir"

RSpec.describe Ops::Shell do
  describe ".capture" do
    it "returns stdout for a successful command" do
      expect(described_class.capture("echo", "hi")).to eq("hi\n")
    end

    it "feeds stdin into the command when given" do
      expect(described_class.capture("cat", stdin: "hello")).to eq("hello")
    end

    it "streams stdin from an IO, whatever its size" do
      Tempfile.create do |file|
        file.binmode
        file.write("\xFF\x00\n".b * 500_000)
        file.rewind
        expect(described_class.capture("wc", "-c", stdin: file).strip).to eq("1500000")
      end
    end

    it "gives the command empty input when there's no stdin" do
      expect(described_class.capture("cat")).to eq("")
    end

    it "doesn't wait for input the command never reads" do
      reader, writer = IO.pipe # never written to nor closed
      Timeout.timeout(5) { expect(described_class.capture("echo", "done", stdin: reader)).to eq("done\n") }
      expect(described_class.capture("true", stdin: "x" * 1_000_000)).to eq("")
    ensure
      [reader, writer].each(&:close)
    end

    it "raises when the input can't be read to its end, even if the command succeeds" do
      broken = Object.new
      def broken.read(*) = raise(IOError, "disk gone")
      def broken.readpartial(*) = raise(IOError, "disk gone")
      expect { described_class.capture("cat", stdin: broken) }.to raise_error(IOError, "disk gone")
    end

    it "runs in chdir: when given" do
      Dir.mktmpdir do |dir|
        expect(described_class.capture("pwd", "-P", chdir: dir).chomp).to eq(File.realpath(dir))
        expect(described_class.capture("pwd", "-P", chdir: Pathname.new(dir)).chomp).to eq(File.realpath(dir))
      end
    end

    it "runs a lone string as a program name, never as a shell command line" do
      # Through a shell this would run and exit 1; run directly there's no such program.
      expect { described_class.capture("true; false") }.to raise_error(Errno::ENOENT)
      expect(described_class.capture("echo", "$HOME; false")).to eq("$HOME; false\n")
    end

    it "refuses an empty command" do
      expect { described_class.capture }.to raise_error(ArgumentError, /no command/)
    end

    it "raises Shell::Error on non-zero exit" do
      expect { described_class.capture("false") }.to raise_error(Ops::Shell::Error)
      expect { described_class.capture("sh", "-c", "echo part; false") }
        .to raise_error(Ops::Shell::Error) { |e| expect(e.stdout).to eq("part\n") }
    end

    it "returns text, not raw bytes" do
      expect(described_class.capture("echo", "✓ café")).to eq("✓ café\n")
    end

    it "passes a leading Hash to the command as environment, and keeps it out of the error" do
      expect(described_class.capture({ "FOO" => "bar" }, "sh", "-c", "echo $FOO")).to eq("bar\n")

      expect { described_class.capture({ "SECRET" => "hunter2" }, "sh", "-c", "false") }
        .to raise_error(Ops::Shell::Error) do |e|
          expect(e.message).not_to include("hunter2")
          expect(e.command).to eq(["sh", "-c", "false"])
        end
    end

    it "captures stderr into the error" do
      expect { described_class.capture("sh", "-c", "echo oops >&2; false") }
        .to raise_error(Ops::Shell::Error) { |e| expect(e.stderr).to include("oops") }
    end
  end

  describe ".run" do
    it "returns nil on success" do
      expect(described_class.run("true")).to be_nil
    end

    it "raises Shell::Error on non-zero exit" do
      expect { described_class.run("false") }.to raise_error(Ops::Shell::Error)
    end

    it "runs a lone string as a program name in both modes" do
      expect { described_class.run("true; false") }.to raise_error(Errno::ENOENT)
      expect { described_class.run("true; false", display: true) }.to raise_error(Errno::ENOENT)
    end

    it "passes a leading Hash to the command as environment" do
      expect(described_class.run({ "FOO" => "bar" }, "sh", "-c", "test \"$FOO\" = bar")).to be_nil
      expect(described_class.run({ "FOO" => "bar" }, "sh", "-c", "test \"$FOO\" = bar", display: true)).to be_nil
    end

    it "feeds stdin into the command when given" do
      expect(described_class.run("sh", "-c", "grep -q hello", stdin: "hello\n")).to be_nil
    end

    context "with out:" do
      it "streams stdout to a file, byte for byte" do
        Tempfile.create do |file|
          described_class.run("head", "-c", "3000000", "/dev/urandom", out: file)
          expect(File.size(file.path)).to eq(3_000_000)
        end
        Tempfile.create do |file|
          described_class.run("printf", '\\377\\000\\nend', out: file)
          expect(File.binread(file.path)).to eq("\xFF\x00\nend".b)
        end
      end

      it "still raises with stderr when the command fails" do
        expect { described_class.run("sh", "-c", "echo part; echo oops >&2; false", out: StringIO.new) }
          .to raise_error(Ops::Shell::Error, /oops/)
      end

      it "raises when the output can't be written, without waiting on the command" do
        full = File.open("/dev/full", "w")
        Timeout.timeout(5) { expect { described_class.run("yes", out: full) }.to raise_error(Errno::ENOSPC) }
      end

      it "takes a file's path too" do
        Dir.mktmpdir do |dir|
          path = File.join(dir, "out.txt")
          described_class.run("echo", "hi", out: path)
          expect(File.read(path)).to eq("hi\n")
        end
      end
    end

    it "is silent by default" do
      expect { described_class.run("sh", "-c", "echo out; echo err >&2") }
        .to output("").to_stdout_from_any_process.and output("").to_stderr_from_any_process
    end

    context "with display: true" do
      around do |example|
        @captured_stdout = StringIO.new
        @captured_stderr = StringIO.new
        original_stdout = $stdout
        original_stderr = $stderr
        $stdout = @captured_stdout
        $stderr = @captured_stderr
        example.run
      ensure
        $stdout = original_stdout
        $stderr = original_stderr
      end

      it "writes stdout to $stdout in real time" do
        described_class.run("echo", "visible", display: true)
        expect(@captured_stdout.string).to include("visible")
      end

      it "writes stderr to $stderr and captures it for the error" do
        expect { described_class.run("sh", "-c", "echo oops >&2; false", display: true) }
          .to raise_error(Ops::Shell::Error) { |e| expect(e.stderr).to include("oops") }
        expect(@captured_stderr.string).to include("oops")
      end

      it "shows only stderr when stdout goes to out:" do
        out = StringIO.new
        described_class.run("sh", "-c", "echo data; echo progress >&2", display: true, out: out)
        expect([out.string, @captured_stdout.string, @captured_stderr.string]).to eq(["data\n", "", "progress\n"])
      end

      it "feeds stdin, from a String or an IO, while showing the output" do
        described_class.run("cat", display: true, stdin: "from a string\n")
        described_class.run("cat", display: true, stdin: StringIO.new("from an io\n"))
        expect(@captured_stdout.string).to eq("from a string\nfrom an io\n")
      end

      it "runs in chdir: when given" do
        Dir.mktmpdir do |dir|
          described_class.run("pwd", "-P", display: true, chdir: dir)
          expect(@captured_stdout.string.chomp).to eq(File.realpath(dir))
        end
      end
    end
  end

  describe Ops::Shell::Error do
    # The status capture3 returns: $? in this thread is unrelated (capture3 waits on its own
    # thread), and would be whatever an earlier example last ran here, or nil.
    let(:status) { Open3.capture3("false").last }

    it "names the program, not its arguments, and the exit status" do
      err = described_class.new(command: ["foo", "--token=hunter2"], stdout: "", stderr: "", status: status)
      expect(err.message).to eq("`foo` exited #{status.exitstatus}")
      expect(err.command).to eq(["foo", "--token=hunter2"])
    end

    it "takes the program from a [program, argv0] first element" do
      err = described_class.new(command: [["foo", "argv0"], "x"], stdout: "", stderr: "", status: status)
      expect(err.message).to start_with("`foo` exited")
    end

    it "appends stderr to the message when present" do
      err = described_class.new(command: ["foo"], stdout: "", stderr: "  bad thing  ", status: status)
      expect(err.message).to include("bad thing")
    end

    it "omits stderr suffix when stderr is empty or whitespace" do
      err = described_class.new(command: ["foo"], stdout: "", stderr: "   ", status: status)
      expect(err.message).to eq("`foo` exited #{status.exitstatus}")
    end

    it "exposes command/stdout/stderr/status as attributes" do
      err = described_class.new(command: ["cmd"], stdout: "out", stderr: "err", status: status)
      expect(err.command).to eq(["cmd"])
      expect(err.stdout).to eq("out")
      expect(err.stderr).to eq("err")
      expect(err.status).to eq(status)
    end
  end
end
