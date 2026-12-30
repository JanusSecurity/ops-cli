# frozen_string_literal: true

RSpec.describe Ops::Arguments do
  let(:argv) { [] }
  let(:arguments) { described_class.new(argv) }

  describe "#list_tasks?" do
    subject { arguments.list_tasks? }

    context "with no arguments" do
      it { is_expected.to be true }
    end

    context "with --help" do
      let(:argv) { ["--help"] }
      it { is_expected.to be true }
    end

    context "with -h" do
      let(:argv) { ["-h"] }
      it { is_expected.to be true }
    end

    context "with help" do
      let(:argv) { ["help"] }
      it { is_expected.to be true }
    end

    context "with -T" do
      let(:argv) { ["-T"] }
      it { is_expected.to be true }
    end

    context "with --tasks" do
      let(:argv) { ["--tasks"] }
      it { is_expected.to be true }
    end

    context "with a command name" do
      let(:argv) { ["deploy"] }
      it { is_expected.to be false }
    end

    context "with a command name and --help" do
      let(:argv) { ["deploy", "--help"] }
      it { is_expected.to be false }
    end
  end

  describe "#command_name" do
    subject { arguments.command_name }

    context "with no arguments" do
      it { is_expected.to be_nil }
    end

    context "with a list flag" do
      let(:argv) { ["--help"] }
      it { is_expected.to be_nil }
    end

    context "with -T" do
      let(:argv) { ["-T"] }
      it { is_expected.to be_nil }
    end

    context "with a command name" do
      let(:argv) { ["deploy"] }
      it { is_expected.to eq("deploy") }
    end

    context "with a command name and trailing args" do
      let(:argv) { ["deploy", "demo", "--dry-run"] }
      it { is_expected.to eq("deploy") }
    end

    context "with a colon-namespaced command name" do
      let(:argv) { ["console:rails", "demo"] }
      it { is_expected.to eq("console:rails") }
    end
  end

  describe "#help_for_command?" do
    subject { arguments.help_for_command? }

    context "with no command" do
      it { is_expected.to be false }
    end

    context "with a command and --help" do
      let(:argv) { ["deploy", "--help"] }
      it { is_expected.to be true }
    end

    context "with a command and -h" do
      let(:argv) { ["deploy", "-h"] }
      it { is_expected.to be true }
    end

    context "with a command and help" do
      let(:argv) { ["deploy", "help"] }
      it { is_expected.to be true }
    end

    context "with a command and unrelated args" do
      let(:argv) { ["deploy", "demo", "--dry-run"] }
      it { is_expected.to be false }
    end
  end

  describe "help COMMAND" do
    let(:argv) { ["help", "deploy"] }

    it "is help for that command, not the task list" do
      expect(arguments.list_tasks?).to be false
      expect(arguments.command_name).to eq("deploy")
      expect(arguments.help_for_command?).to be true
      expect(arguments.task_argv).to eq([])
    end
  end

  it "takes --help anywhere before a bare --, and not after it" do
    expect(described_class.new(["deploy", "demo", "--help"]).help_for_command?).to be true
    expect(described_class.new(["deploy", "demo", "--", "--help"]).help_for_command?).to be false
  end

  describe "#task_argv" do
    subject { arguments.task_argv }

    context "with no command" do
      it { is_expected.to eq([]) }
    end

    context "with a command and trailing args" do
      let(:argv) { ["deploy", "demo", "--dry-run"] }
      it { is_expected.to eq(["demo", "--dry-run"]) }
    end

    context "with a bare command" do
      let(:argv) { ["deploy"] }
      it { is_expected.to eq([]) }
    end
  end

  describe "argv handling" do
    it "does not mutate the input argv" do
      argv = ["deploy", "demo", "--dry-run"]
      described_class.new(argv)
      expect(argv).to eq(["deploy", "demo", "--dry-run"])
    end
  end
end
