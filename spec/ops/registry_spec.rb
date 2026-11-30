# frozen_string_literal: true

RSpec.describe Ops::Registry do
  let(:deploy_task) do
    <<~RUBY
      module Ops
        module Tasks
          class Deploy < Ops::Task
            desc "deploy NAME", "deploy a tenant"
            def call(name); end
          end
        end
      end
    RUBY
  end

  let(:nested_task) do
    <<~RUBY
      module Ops
        module Tasks
          module Console
            class Rails < Ops::Task
              desc "console:rails NAME", "rails console"
              def call(name); end
              end
          end
        end
      end
    RUBY
  end

  describe "#[]" do
    it "returns the task class for a top-level task" do
      with_ops_root("deploy.rb" => deploy_task) do |dir|
        expect(described_class.new(dir)["deploy"]).to eq(Ops::Tasks::Deploy)
      end
    end

    it "returns the task class for a colon-namespaced nested task" do
      with_ops_root("console/rails.rb" => nested_task) do |dir|
        expect(described_class.new(dir)["console:rails"]).to eq(Ops::Tasks::Console::Rails)
      end
    end

    it "returns nil for an unknown name" do
      with_ops_root("deploy.rb" => deploy_task) do |dir|
        expect(described_class.new(dir)["nope"]).to be_nil
      end
    end

    it "returns nil when tasks_root does not exist" do
      expect(described_class.new("/nonexistent/path")["deploy"]).to be_nil
    end
  end

  describe "#each" do
    it "yields name/class pairs for every registered task" do
      with_ops_root("deploy.rb" => deploy_task, "console/rails.rb" => nested_task) do |dir|
        entries = described_class.new(dir).to_a
        expect(entries).to contain_exactly(
          ["deploy", Ops::Tasks::Deploy],
          ["console:rails", Ops::Tasks::Console::Rails]
        )
      end
    end

    it "ignores modules under Ops::Tasks that aren't Ops::Task subclasses" do
      bystander = <<~RUBY
        module Ops
          module Tasks
            module Helpers
              SOMETHING = 1
            end
          end
        end
      RUBY
      with_ops_root("helpers.rb" => bystander) do |dir|
        expect(described_class.new(dir).to_a).to be_empty
      end
    end
  end
end
