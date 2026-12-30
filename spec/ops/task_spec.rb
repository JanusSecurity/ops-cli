# frozen_string_literal: true

RSpec.describe Ops::Task do
  let(:klass) do
    Class.new(described_class) do
      desc "demo", "an example command"

      define_method(:task_options) { opts.option :greeting, type: :string, default: "hi" }

      define_method(:call) do
        puts "ran demo with greeting=#{opts.parsed.options[:greeting]}"
        "demo-return"
      end
    end
  end

  describe ".task_description" do
    it "returns the description set via desc" do
      expect(klass.task_description).to eq("an example command")
    end

    it "falls back when no description is set" do
      empty = Class.new(described_class)
      expect(empty.task_description).to eq("(no description)")
    end
  end

  describe ".usage" do
    it "is the command name when desc gives only a description" do
      stub_const("Ops::Tasks::Secrets::RotateMaster", Class.new(described_class) { desc "Rotate it" })
      expect(Ops::Tasks::Secrets::RotateMaster.usage).to eq("secrets:rotate-master")
      expect(Ops::Tasks::Secrets::RotateMaster.task_description).to eq("Rotate it")
    end

    it "is what desc says when it gives both" do
      expect(klass.usage).to eq("demo")
    end
  end

  describe "#perform" do
    it "parses options and runs call" do
      task = klass.new(["--greeting=hello"])
      expect { task.perform }.to output(/ran demo with greeting=hello/).to_stdout
    end

    it "returns a successful TaskResult wrapping call's return value" do
      task = klass.new([])
      result = nil
      expect { result = task.perform }.to output.to_stdout
      expect(result).to be_successful
      expect(result.value).to eq("demo-return")
    end

    context "when call returns a TaskResult" do
      let(:klass) do
        Class.new(described_class) do
          desc "demo", "explicit result"
          define_method(:call) { Ops::TaskResult.successful("explicit") }
        end
      end

      it "passes the TaskResult through without re-wrapping" do
        expect(klass.new([]).perform.value).to eq("explicit")
      end
    end

    context "when call raises" do
      let(:klass) do
        Class.new(described_class) do
          desc "boom", "raises"
          define_method(:call) { raise StandardError, "kaboom" }
        end
      end

      it "returns a failed TaskResult carrying the error" do
        result = klass.new([]).perform
        expect(result).to be_failed
        expect(result.error.message).to eq("kaboom")
      end
    end

    context "when argv contains an unknown flag" do
      let(:klass) do
        Class.new(described_class) do
          desc "demo", "demo"
          define_method(:task_options) { opts.option :flag, type: :string }
          define_method(:call) { nil } # does not read opts; perform eager-validates
        end
      end

      it "returns a failed TaskResult even if call never reads opts" do
        result = klass.new(["--nonexistent"]).perform
        expect(result).to be_failed
      end
    end

    context "when already_done? returns true" do
      let(:klass) do
        Class.new(described_class) do
          desc "deploy NAME", "idempotent deploy"
          define_method(:already_done?) { true }
          define_method(:call) { raise "should not be called" }
        end
      end

      it "returns a skipped TaskResult and does not invoke call" do
        expect(klass.new(["demo"]).perform).to be_skipped
      end
    end

    context "when already_done? reads opts.parsed to decide" do
      let(:klass) do
        Class.new(described_class) do
          desc "deploy NAME", "arg-aware idempotent deploy"
          define_method(:already_done?) { opts.parsed.positional.first == "skipme" }
          define_method(:call) { "deployed #{opts.parsed.positional.first}" }
        end
      end

      it "skips when argv matches" do
        expect(klass.new(["skipme"]).perform).to be_skipped
      end

      it "runs when argv does not match" do
        result = klass.new(["other"]).perform
        expect(result).to be_successful
        expect(result.value).to eq("deployed other")
      end
    end
  end

  describe "#show_help" do
    it "renders help including the description" do
      expect { klass.new([]).show_help }.to output(/an example command/).to_stdout
    end
  end

  describe "subclass option inheritance" do
    let(:parent) do
      Class.new(described_class) do
        define_method(:task_options) { opts.option :shared, type: :string, default: "from-parent" }
      end
    end

    it "lets the subclass inherit options by calling super" do
      child = Class.new(parent) do
        desc "child", "x"
        define_method(:task_options) do
          super()
          opts.option :only_child, type: :boolean, default: false
        end
        define_method(:call) { nil }
      end
      instance = child.new([])
      expect(instance.opts.declarations.keys).to contain_exactly(:shared, :only_child)
    end

    it "lets the subclass start fresh by skipping super" do
      child = Class.new(parent) do
        desc "child", "x"
        define_method(:task_options) do
          opts.option :only_child, type: :boolean, default: false
          # no super → parent's :shared is not declared
        end
        define_method(:call) { nil }
      end
      instance = child.new([])
      expect(instance.opts.declarations.keys).to contain_exactly(:only_child)
    end
  end
end
